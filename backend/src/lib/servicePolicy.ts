import { ServiceStatus } from '@prisma/client';
import { AuthUser } from './auth';

export function canChangeServiceStatus(input: {
  actor: AuthUser;
  isClient: boolean;
  isAssignedProvider: boolean;
  current: ServiceStatus;
  next: ServiceStatus;
}): boolean {
  if (input.actor.role === 'ADMIN') return true;
  if (input.actor.role === 'CLIENT') {
    return input.isClient && input.next === 'CANCELLED';
  }
  if (input.actor.role !== 'PROVIDER' || !input.isAssignedProvider) return false;

  if (input.next === 'ARRIVED') return input.current === 'ACCEPTED';
  if (input.next === 'IN_PROGRESS') return input.current === 'ACCEPTED' || input.current === 'ARRIVED';
  if (input.next === 'COMPLETED') return input.current === 'IN_PROGRESS';
  if (input.next === 'CANCELLED') {
    return input.current === 'ACCEPTED' || input.current === 'ARRIVED' || input.current === 'IN_PROGRESS';
  }
  return false;
}
