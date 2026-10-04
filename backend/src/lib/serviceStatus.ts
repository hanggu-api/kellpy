import { ServiceStatus } from '@prisma/client';

const allowedTransitions: Record<ServiceStatus, readonly ServiceStatus[]> = {
  PAYMENT_AUTHORIZING: ['PENDING', 'CANCELLED'],
  PENDING: ['CANCELLED'],
  OFFERED: ['ACCEPTED', 'CANCELLED'],
  ACCEPTED: ['MISSED_PICKUP', 'ARRIVED', 'CANCELLED'],
  MISSED_PICKUP: ['ACCEPTED', 'ARRIVED', 'CANCELLED'],
  ARRIVED: ['IN_PROGRESS', 'CANCELLED'],
  IN_PROGRESS: ['COMPLETED', 'CANCELLED'],
  COMPLETED: [],
  CANCELLED: [],
};

export function canTransitionServiceStatus(
  current: ServiceStatus,
  next: ServiceStatus,
): boolean {
  return allowedTransitions[current].includes(next);
}

export function serviceStatusError(current: ServiceStatus, next: ServiceStatus): string {
  return `Não é possível ir de ${current} para ${next}`;
}
