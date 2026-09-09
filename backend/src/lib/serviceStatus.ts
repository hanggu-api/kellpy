import { ServiceStatus } from '@prisma/client';

const allowedTransitions: Record<ServiceStatus, readonly ServiceStatus[]> = {
  PENDING: ['CANCELLED'],
  OFFERED: ['ACCEPTED', 'CANCELLED'],
  ACCEPTED: ['ARRIVED', 'IN_PROGRESS', 'CANCELLED'],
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
