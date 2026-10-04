import { describe, expect, it } from 'vitest';
import { ServiceStatus } from '@prisma/client';
import { canTransitionServiceStatus } from './serviceStatus';

describe('service status transitions', () => {
  it('allows the normal request lifecycle', () => {
    expect(canTransitionServiceStatus(ServiceStatus.PAYMENT_AUTHORIZING, ServiceStatus.PENDING)).toBe(true);
    expect(canTransitionServiceStatus(ServiceStatus.PAYMENT_AUTHORIZING, ServiceStatus.CANCELLED)).toBe(true);
    expect(canTransitionServiceStatus(ServiceStatus.PENDING, ServiceStatus.CANCELLED)).toBe(true);
  expect(canTransitionServiceStatus(ServiceStatus.OFFERED, ServiceStatus.ACCEPTED)).toBe(true);
  expect(canTransitionServiceStatus(ServiceStatus.ACCEPTED, ServiceStatus.ARRIVED)).toBe(true);
  expect(canTransitionServiceStatus(ServiceStatus.ACCEPTED, ServiceStatus.MISSED_PICKUP)).toBe(true);
  expect(canTransitionServiceStatus(ServiceStatus.MISSED_PICKUP, ServiceStatus.ACCEPTED)).toBe(true);
  expect(canTransitionServiceStatus(ServiceStatus.MISSED_PICKUP, ServiceStatus.ARRIVED)).toBe(true);
  expect(canTransitionServiceStatus(ServiceStatus.ARRIVED, ServiceStatus.IN_PROGRESS)).toBe(true);
    expect(canTransitionServiceStatus(ServiceStatus.ACCEPTED, ServiceStatus.IN_PROGRESS)).toBe(false);
    expect(canTransitionServiceStatus(ServiceStatus.IN_PROGRESS, ServiceStatus.COMPLETED)).toBe(true);
    expect(canTransitionServiceStatus(ServiceStatus.ACCEPTED, ServiceStatus.COMPLETED)).toBe(false);
  });

  it('rejects transitions from terminal states and invalid jumps', () => {
    expect(canTransitionServiceStatus(ServiceStatus.PENDING, ServiceStatus.COMPLETED)).toBe(false);
    expect(canTransitionServiceStatus(ServiceStatus.COMPLETED, ServiceStatus.CANCELLED)).toBe(false);
    expect(canTransitionServiceStatus(ServiceStatus.CANCELLED, ServiceStatus.ACCEPTED)).toBe(false);
  });
});
