import { describe, expect, it } from 'vitest';
import {
  isNewerLiveLocation,
  liveLocationRoomName,
  parseLiveLocationPoint,
  parseLiveLocationSnapshot,
  parseLiveLocationSocketEvent,
  signLiveLocationEffectsCallback,
  verifyLiveLocationEffectsCallback,
} from './liveLocation';

describe('shared live-location contract', () => {
  it('uses a distinct room namespace for store deliveries', () => {
    expect(liveLocationRoomName('RIDE', 'same-id')).toBe('same-id');
    expect(liveLocationRoomName('STORE_DELIVERY', 'same-id')).toBe(
      'store-delivery:same-id',
    );
  });

  it('accepts a fresh, accurate ride point with a sequence', () => {
    const now = Date.parse('2026-12-09T15:00:00.000Z');

    expect(
      parseLiveLocationPoint(
        {
          scopeType: 'RIDE',
          trackingId: 'ride-1',
          role: 'PROVIDER',
          streamId: 'stream-1',
          sequence: 12,
          capturedAt: '2026-12-09T14:59:58.000Z',
          lat: -5.506,
          lng: -47.453,
          accuracyM: 8,
          speedMps: 4.2,
          headingDeg: 90,
        },
        now,
      ),
    ).toMatchObject({
      scopeType: 'RIDE',
      trackingId: 'ride-1',
      role: 'PROVIDER',
      sequence: 12,
      accuracyM: 8,
    });
  });

  it('rejects invalid coordinates, scope roles, and stale live points', () => {
    const now = Date.parse('2026-12-09T15:00:00.000Z');
    const base = {
      scopeType: 'STORE_DELIVERY',
      trackingId: 'order-1',
      role: 'DELIVERY_DRIVER',
      streamId: 'stream-1',
      sequence: 1,
      capturedAt: '2026-12-09T14:59:58.000Z',
      lat: -5.506,
      lng: -47.453,
      accuracyM: 8,
    };

    expect(parseLiveLocationPoint({ ...base, lat: 91 }, now)).toBeNull();
    expect(parseLiveLocationPoint({ ...base, role: 'CLIENT' }, now)).toBeNull();
    expect(
      parseLiveLocationPoint(
        { ...base, capturedAt: '2026-12-09T14:58:00.000Z' },
        now,
      ),
    ).toBeNull();
  });

  it('allows only the arrived ride provider snapshot to outlive the live TTL', () => {
    const arrivedAt = new Date(Date.now() - 9 * 60_000).toISOString();
    const point = {
      scopeType: 'RIDE',
      trackingId: 'ride-1',
      role: 'PROVIDER',
      streamId: 'stream-1',
      sequence: 12,
      capturedAt: new Date(Date.parse(arrivedAt) - 60_000).toISOString(),
      lat: -5.506,
      lng: -47.453,
      accuracyM: 8,
    };

    expect(parseLiveLocationPoint(point)).toBeNull();
    expect(
      parseLiveLocationSnapshot(point, 'RIDE', 'ride-1', arrivedAt),
    ).toMatchObject({
      trackingId: 'ride-1',
      capturedAt: point.capturedAt,
    });
    expect(
      parseLiveLocationSnapshot(
        { ...point, lat: 91 },
        'RIDE',
        'ride-1',
        arrivedAt,
      ),
    ).toBeNull();
    expect(
      parseLiveLocationSnapshot(point, 'RIDE', 'ride-1', null),
    ).toBeNull();
    expect(
      parseLiveLocationSnapshot(
        { ...point, role: 'CLIENT' },
        'RIDE',
        'ride-1',
        arrivedAt,
      ),
    ).toBeNull();
    expect(
      parseLiveLocationSnapshot(
        {
          ...point,
          capturedAt: new Date(Date.now() + 1_000).toISOString(),
        },
        'RIDE',
        'ride-1',
        arrivedAt,
      ),
    ).toBeNull();
  });

  it('uses the authenticated socket identity and scope for location events', () => {
    const now = Date.parse('2026-12-09T15:00:00.000Z');
    const membership = {
      serviceId: 'ride-authenticated',
      scopeType: 'RIDE' as const,
      userId: 'provider-authenticated',
      role: 'PROVIDER',
      channel: 'service' as const,
    };

    expect(
      parseLiveLocationSocketEvent(
        {
          event: 'location:update',
          data: {
            trackingId: 'ride-spoofed',
            scopeType: 'STORE_DELIVERY',
            role: 'CLIENT',
            userId: 'user-spoofed',
            streamId: 'stream-1',
            sequence: 1,
            capturedAt: '2026-12-09T14:59:58.000Z',
            lat: -5.506,
            lng: -47.453,
            accuracyM: 8,
          },
        },
        membership,
        now,
      ),
    ).toEqual({
      point: {
        scopeType: 'RIDE',
        trackingId: 'ride-authenticated',
        role: 'PROVIDER',
        streamId: 'stream-1',
        sequence: 1,
        capturedAt: '2026-12-09T14:59:58.000Z',
        lat: -5.506,
        lng: -47.453,
        accuracyM: 8,
      },
      userId: 'provider-authenticated',
    });

    expect(
      parseLiveLocationSocketEvent(
        {
          event: 'location:update',
          data: {
            streamId: 'stream-1',
            sequence: 1,
            capturedAt: '2026-12-09T14:59:58.000Z',
            lat: -5.506,
            lng: -47.453,
            accuracyM: 8,
          },
        },
        { ...membership, channel: 'dispatch' },
        now,
      ),
    ).toBeNull();
  });

  it('accepts a store-delivery sample from its authenticated courier socket', () => {
    const now = Date.parse('2026-12-09T15:00:00.000Z');

    expect(
      parseLiveLocationSocketEvent(
        {
          event: 'location:update',
          data: {
            role: 'CLIENT',
            trackingId: 'spoofed-order',
            streamId: 'stream-delivery',
            sequence: 4,
            capturedAt: '2026-12-09T14:59:58.000Z',
            lat: -5.506,
            lng: -47.453,
            accuracyM: 8,
          },
        },
        {
          serviceId: 'order-authenticated',
          scopeType: 'STORE_DELIVERY',
          userId: 'courier-authenticated',
          role: 'DELIVERY_DRIVER',
          channel: 'service',
        },
        now,
      ),
    ).toMatchObject({
      point: {
        scopeType: 'STORE_DELIVERY',
        trackingId: 'order-authenticated',
        role: 'DELIVERY_DRIVER',
        sequence: 4,
      },
      userId: 'courier-authenticated',
    });
  });

  it('authenticates internal location-effect callbacks and rejects stale signatures', async () => {
    const secret = 'test-secret';
    const timestamp = '1796828400000';
    const body = '{"scopeType":"RIDE","trackingId":"ride-1","userId":"provider-1"}';
    const signature = await signLiveLocationEffectsCallback(
      secret,
      timestamp,
      body,
    );

    await expect(
      verifyLiveLocationEffectsCallback(
        secret,
        timestamp,
        body,
        signature,
        Number(timestamp),
      ),
    ).resolves.toBe(true);
    await expect(
      verifyLiveLocationEffectsCallback(
        secret,
        timestamp,
        `${body} `,
        signature,
        Number(timestamp),
      ),
    ).resolves.toBe(false);
    await expect(
      verifyLiveLocationEffectsCallback(
        secret,
        timestamp,
        body,
        signature,
        Number(timestamp) + 60_000,
      ),
    ).resolves.toBe(false);
  });

  it('orders points by stream sequence and capture time', () => {
    const previous = {
      streamId: 'stream-1',
      sequence: 12,
      capturedAt: '2026-12-09T14:59:58.000Z',
    };

    expect(
      isNewerLiveLocation({
        ...previous,
        sequence: 13,
        capturedAt: '2026-12-09T14:59:59.000Z',
      }, previous),
    ).toBe(true);
    expect(
      isNewerLiveLocation({
        ...previous,
        sequence: 11,
        capturedAt: '2026-12-09T14:59:59.000Z',
      }, previous),
    ).toBe(false);
    expect(
      isNewerLiveLocation({
        streamId: 'stream-2',
        sequence: 1,
        capturedAt: '2026-12-09T14:59:57.000Z',
      }, previous),
    ).toBe(false);
  });
});
