import { ServiceStatus } from '@prisma/client';
import { AuthUser } from './auth';

export type CancellationContext = {
  current: ServiceStatus;
  actor: AuthUser['role'];
  driverMovedAt?: Date | null;
  driverAcceptedAt?: Date | null;
  waitingStartedAt?: Date | null;
  distanceKm?: number;
  fare?: number | null;
  /** Valor total corrente da viagem (finalAmount com adicionais). */
  total?: number | null;
  now?: Date;
};

/**
 * Cliente só deve pagar se o motorista comprovadamente se deslocou após aceitar.
 * A taxa é limitada para não superar uma parte razoável do valor da corrida.
 *
 * Exceção: se o passageiro já embarcou (IN_PROGRESS), a taxa de cancelamento
 * é igual ao valor total da viagem, sem teto.
 */
export function cancellationFee(context: CancellationContext): number {
  if (context.actor !== 'CLIENT') return 0;

  if (context.current === 'IN_PROGRESS') {
    const total = Math.max(0, context.total ?? context.fare ?? 0);
    return Math.round(total * 100) / 100;
  }

  if (context.current !== 'ACCEPTED' && context.current !== 'ARRIVED') return 0;
  if (context.current === 'ACCEPTED' && !context.driverMovedAt) return 0;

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

/** Compensa o motorista apenas quando o passageiro cancela após cinco minutos no embarque. */
export function driverCompensation(
  context: CancellationContext & { suggestedPrice?: number | null },
): number {
  if (context.actor !== 'CLIENT' || context.current !== 'ARRIVED' || !context.waitingStartedAt) return 0;
  const waitingSeconds = Math.max(
    0,
    ((context.now ?? new Date()).getTime() - context.waitingStartedAt.getTime()) / 1000,
  );
  if (waitingSeconds < 5 * 60) return 0;
  const fare = Math.max(0, context.suggestedPrice ?? context.fare ?? 0);
  return fare;
}
