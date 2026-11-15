export type StoreDeliveryFeeMode = 'FIXED' | 'ABSORB_UP_TO_DISTANCE';

type StoreDeliveryFeeInput =
  | {
      mode: 'FIXED';
      fixedFeeCents: number;
    }
  | {
      mode: 'ABSORB_UP_TO_DISTANCE';
      fixedFeeCents: number;
      freeDistanceMeters: number;
      routeDistanceMeters: number;
      platformPricePerKmCents: number | null;
      platformMaxFeeCents: number | null;
    };

type StoreDeliveryFee = {
  feeCents: number;
  billableDistanceMeters: number | null;
};

function validMoney(value: number): boolean {
  return Number.isSafeInteger(value) && value >= 0;
}

export function calculateStoreDeliveryFee(
  input: StoreDeliveryFeeInput,
): StoreDeliveryFee {
  if (!validMoney(input.fixedFeeCents)) {
    throw new Error('A taxa fixa da loja é inválida.');
  }
  if (input.mode === 'FIXED') {
    return { feeCents: input.fixedFeeCents, billableDistanceMeters: null };
  }

  if (
    !Number.isSafeInteger(input.freeDistanceMeters) ||
    input.freeDistanceMeters < 0 ||
    !Number.isSafeInteger(input.routeDistanceMeters) ||
    input.routeDistanceMeters < 0
  ) {
    throw new Error('A distância da entrega é inválida.');
  }
  if (
    input.platformPricePerKmCents === null ||
    input.platformMaxFeeCents === null ||
    !Number.isSafeInteger(input.platformPricePerKmCents) ||
    input.platformPricePerKmCents <= 0 ||
    !Number.isSafeInteger(input.platformMaxFeeCents) ||
    input.platformMaxFeeCents <= 0
  ) {
    throw new Error('A tarifa por distância ainda não está configurada.');
  }

  const billableDistanceMeters = Math.max(
    0,
    input.routeDistanceMeters - input.freeDistanceMeters,
  );
  const uncappedFeeCents = Math.ceil(
    billableDistanceMeters * input.platformPricePerKmCents / 1000,
  );
  if (!Number.isSafeInteger(uncappedFeeCents)) {
    throw new Error('A taxa de entrega excede o limite suportado.');
  }

  return {
    feeCents: Math.min(uncappedFeeCents, input.platformMaxFeeCents),
    billableDistanceMeters,
  };
}
