import { ServiceStatus } from '@prisma/client';
import { AuthUser } from './auth';

export function cancellationFee(current: ServiceStatus, actor: AuthUser['role']): number {
  if (actor !== 'CLIENT') return 0;
  if (current === 'IN_PROGRESS') return 5;
  if (current === 'ACCEPTED' || current === 'ARRIVED') return 2;
  return 0;
}
