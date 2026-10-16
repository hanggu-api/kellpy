import { describe, expect, it, vi } from 'vitest';
import { publishRideEvent, RideRoomNamespace } from './rideEvents';

describe('ride event publisher', () => {
  it('publishes the event payload to the named room', async () => {
    let publishedRequest: Request | undefined;
    const roomFetch = vi.fn(async (request: Request) => {
      publishedRequest = request;
      return new Response(null, { status: 200 });
    });
    const rooms = {
      idFromName: vi.fn((name: string) => name),
      get: vi.fn(() => ({ fetch: roomFetch })),
    } as unknown as RideRoomNamespace;

    await publishRideEvent(rooms, 'ride-1', 'service:status', {
      serviceId: 'ride-1',
      status: 'ARRIVED',
    });

    expect(rooms.idFromName).toHaveBeenCalledWith('ride-1');
    expect(roomFetch).toHaveBeenCalledOnce();
    expect(publishedRequest?.url).toBe('https://ride-room/publish');
    expect(await publishedRequest?.json()).toEqual({
      event: 'service:status',
      data: { serviceId: 'ride-1', status: 'ARRIVED' },
    });
  });

  it('keeps database-backed flows available when realtime delivery fails', async () => {
    const rooms = {
      idFromName: vi.fn((name: string) => name),
      get: vi.fn(() => ({ fetch: vi.fn().mockRejectedValue(new Error('offline')) })),
    } as unknown as RideRoomNamespace;

    await expect(publishRideEvent(rooms, 'ride-1', 'service:dispatch', {})).resolves.toBeUndefined();
  });
});