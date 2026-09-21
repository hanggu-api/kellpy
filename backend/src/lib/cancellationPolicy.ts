import { ServiceStatus } from '@prisma/client';
import { AuthUser } from './auth';

export type CancellationContext = {
  current: ServiceStatus;
  actor: AuthUser['role'];
  driverMovedAt?: Date | null;
  driverAcceptedAt?: Date | null;
  distanceKm?: number;
  fare?: number | null;
  now?: Date;
};

/**
 * Cliente só deve pagar se o motorista comprovadamente se deslocou após aceitar.
 * A taxa é limitada para não superar uma parte razoável do valor da corrida.
 */
export function cancellationFee(context: CancellationContext): number {
  if (context.actor !== 'CLIENT' || !context.driverMovedAt) return 0;
  if (context.current !== 'ACCEPTED' && context.current !== 'ARRIVED') return 0;

  const elapsedMinutes = context.driverAcceptedAt
    ? Math.max(0, ((context.now ?? new Date()).getTime() - context.driverAcceptedAt.getTime()) / 60_000)
    : 0;
  const distanceKm = Math.max(0, context.distanceKm ?? 0);
  const fare = Math.max(0, context.fare ?? 0);
  // R$ 1,50 de partida + R$ 0,60/km + R$ 0,10/min, limitado a 30% da corrida.
  const calculated = 1.5 + distanceKm * 0.6 + elapsedMinutes * 0.1;
  const cap = fare > 0 ? fare * 0.3 : 5;
  return Math.round(Math.min(calculated, cap, 12) * 100) / 100;
}

/**
 * Quando o cliente cancela uma viagem já atribuída a um motorista,
 * o motorista recebe o valor total da viagem sugerida como compensação.
 *
 * Devolve 0 se não houver motorista atribuído ou se não for o cliente a cancelar.
 */
export function driverCompensation(
  context: CancellationContext & { suggestedPrice?: number | null },
): number {
  if (context.actor !== 'CLIENT') return 0;
  const fare = Math.max(0, context.suggestedPrice ?? context.fare ?? 0);
  return fare;
}
