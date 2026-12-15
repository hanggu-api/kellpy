export type RideDebtEntryBalance = {
  id: string;
  amountCents: number;
  paidCents: number;
};

export type RideDebtAllocation = {
  ledgerEntryId: string;
  amountCents: number;
};

export function allocateRideDebtPayment(
  amountCents: number,
  entries: readonly RideDebtEntryBalance[],
  allowCredit = false,
): { allocations: RideDebtAllocation[]; creditCents: number } {
  if (!Number.isSafeInteger(amountCents) || amountCents <= 0) {
    throw new RangeError('O valor do pagamento deve ser positivo em centavos.');
  }

  const balances = entries.map((entry) => {
    if (
      !entry.id ||
      !Number.isSafeInteger(entry.amountCents) ||
      !Number.isSafeInteger(entry.paidCents) ||
      entry.amountCents <= 0 ||
      entry.paidCents < 0 ||
      entry.paidCents > entry.amountCents
    ) {
      throw new RangeError('Saldo de dívida inválido.');
    }
    return { id: entry.id, remainingCents: entry.amountCents - entry.paidCents };
  });
  const outstandingCents = balances.reduce(
    (total, entry) => total + entry.remainingCents,
    0,
  );
  if (!allowCredit && amountCents > outstandingCents) {
    throw new RangeError('O pagamento excede a dívida pendente.');
  }

  let remainingPaymentCents = amountCents;
  const allocations: RideDebtAllocation[] = [];
  for (const entry of balances) {
    if (remainingPaymentCents === 0) break;
    const allocatedCents = Math.min(
      remainingPaymentCents,
      entry.remainingCents,
    );
    if (allocatedCents === 0) continue;
    allocations.push({
      ledgerEntryId: entry.id,
      amountCents: allocatedCents,
    });
    remainingPaymentCents -= allocatedCents;
  }

  return {
    allocations,
    creditCents: remainingPaymentCents,
  };
}
