export interface PagarmePreAuthorizationInput {
  amountCents: number;
  serviceId: string;
  customerId: string;
  cardId: string;
}

export interface PagarmeRecipientInput {
  providerId: string;
  name: string;
  email: string;
  cpf: string;
  birthdate: string;
  monthlyIncomeCents: number;
  occupation: string;
  phoneDdd: string;
  phoneNumber: string;
  address: {
    street: string;
    number: string;
    neighborhood: string;
    city: string;
    state: string;
    zipCode: string;
    complement: string;
  };
  bankAccount: {
    holderName: string;
    bankCode: string;
    branchNumber: string;
    branchCheckDigit: string;
    accountNumber: string;
    accountCheckDigit: string;
    type: 'checking' | 'savings';
  };
}

export interface PagarmeOrder {
  id?: string;
  status?: string;
  last_transaction?: {
    id?: string;
    status?: string;
  };
  charges?: Array<{
    id?: string;
    status?: string;
    last_transaction?: {
      id?: string;
      status?: string;
    };
  }>;
}

export function buildPagarmeRecipientPayload(input: PagarmeRecipientInput) {
  const [birthYear, birthMonth, birthDay] = input.birthdate.split('-').map(Number);
  const birthdate = new Date(birthYear, birthMonth - 1, birthDay);
  const adultCutoff = new Date();
  adultCutoff.setFullYear(adultCutoff.getFullYear() - 18);
  const requiredText = [
    input.providerId,
    input.name,
    input.email,
    input.cpf,
    input.birthdate,
    input.occupation,
    input.phoneDdd,
    input.phoneNumber,
    input.address.street,
    input.address.number,
    input.address.neighborhood,
    input.address.city,
    input.address.state,
    input.address.zipCode,
    input.bankAccount.holderName,
    input.bankAccount.bankCode,
    input.bankAccount.branchNumber,
    input.bankAccount.accountNumber,
    input.bankAccount.accountCheckDigit,
  ];
  if (
    requiredText.some((value) => !value.trim()) ||
    !/^[^\s@]+@[^\s@]+\.[^\s@]+$/.test(input.email) ||
    !/^\d{11}$/.test(input.cpf) ||
    !/^\d{4}-\d{2}-\d{2}$/.test(input.birthdate) ||
    birthdate.getFullYear() !== birthYear ||
    birthdate.getMonth() !== birthMonth - 1 ||
    birthdate.getDate() !== birthDay ||
    birthdate > adultCutoff ||
    !Number.isInteger(input.monthlyIncomeCents) ||
    input.monthlyIncomeCents <= 0 ||
    !/^\d{2}$/.test(input.phoneDdd) ||
    !/^\d{8,9}$/.test(input.phoneNumber) ||
    !/^\d{8}$/.test(input.address.zipCode) ||
    !/^[A-Z]{2}$/.test(input.address.state) ||
    !/^\d{3}$/.test(input.bankAccount.bankCode) ||
    !/^\d{1,10}$/.test(input.bankAccount.branchNumber) ||
    (input.bankAccount.branchCheckDigit !== '' && !/^\d{1,2}$/.test(input.bankAccount.branchCheckDigit)) ||
    !/^\d{1,20}$/.test(input.bankAccount.accountNumber) ||
    !/^\d{1,2}$/.test(input.bankAccount.accountCheckDigit) ||
    !['checking', 'savings'].includes(input.bankAccount.type)
  ) {
    throw new RangeError('Dados cadastrais ou bancários inválidos para recebedor Pagar.me');
  }

  return {
    code: `provider:${input.providerId}`,
    register_information: {
      type: 'individual',
      document: input.cpf,
      name: input.name.trim(),
      email: input.email.trim(),
      birthdate: input.birthdate,
      monthly_income: input.monthlyIncomeCents,
      professional_occupation: input.occupation.trim(),
      address: {
        street: input.address.street.trim(),
        street_number: input.address.number.trim(),
        ...(input.address.complement.trim() ? { complementary: input.address.complement.trim() } : {}),
        neighborhood: input.address.neighborhood.trim(),
        city: input.address.city.trim(),
        state: input.address.state,
        zip_code: input.address.zipCode,
      },
      phone_numbers: [
        {
          ddd: input.phoneDdd,
          number: input.phoneNumber,
          type: 'mobile',
        },
      ],
    },
    default_bank_account: {
      holder_name: input.bankAccount.holderName.trim(),
      holder_type: 'individual',
      holder_document: input.cpf,
      bank: input.bankAccount.bankCode,
      branch_number: input.bankAccount.branchNumber,
      ...(input.bankAccount.branchCheckDigit ? { branch_check_digit: input.bankAccount.branchCheckDigit } : {}),
      account_number: input.bankAccount.accountNumber,
      account_check_digit: input.bankAccount.accountCheckDigit,
      type: input.bankAccount.type,
    },
  };
}

export function buildPagarmePreAuthorizationPayload(input: PagarmePreAuthorizationInput) {
  if (
    !Number.isInteger(input.amountCents) ||
    input.amountCents <= 0 ||
    !input.serviceId ||
    !input.customerId ||
    !input.cardId
  ) {
    throw new RangeError('Dados inválidos para pré-autorização Pagar.me');
  }

  return {
    code: input.serviceId,
    closed: true,
    customer_id: input.customerId,
    items: [
      {
        amount: input.amountCents,
        code: input.serviceId,
        description: 'Corrida Velodireto',
        quantity: 1,
      },
    ],
    payments: [
      {
        payment_method: 'credit_card',
        credit_card: {
          card_id: input.cardId,
          installments: 1,
          operation_type: 'pre_auth',
        },
      },
    ],
  };
}

export function buildPagarmeSplit(amountCents: number, driverRecipientId: string, platformRecipientId: string) {
  if (!Number.isInteger(amountCents) || amountCents < 2 || !driverRecipientId || !platformRecipientId) {
    throw new RangeError('Dados inválidos para divisão Pagar.me');
  }
  if (driverRecipientId === platformRecipientId) {
    throw new RangeError('Recebedores do motorista e da plataforma devem ser diferentes');
  }

  const platformFeeCents = Math.max(1, Math.round((amountCents * 2.5) / 100));
  const driverAmountCents = amountCents - platformFeeCents;
  if (driverAmountCents <= 0) throw new RangeError('Valor insuficiente para divisão Pagar.me');

  return [
    {
      amount: driverAmountCents,
      recipient_id: driverRecipientId,
      type: 'flat',
      options: {
        charge_processing_fee: false,
        charge_remainder_fee: false,
        liable: false,
      },
    },
    {
      amount: platformFeeCents,
      recipient_id: platformRecipientId,
      type: 'flat',
      options: {
        charge_processing_fee: true,
        charge_remainder_fee: true,
        liable: true,
      },
    },
  ];
}

export function pagarmePaymentStatus(order: PagarmeOrder): 'AUTHORIZED' | 'PAID' | 'FAILED' | 'PENDING' {
  const charge = order.charges?.[0] ?? order;
  const chargeStatus = charge?.status?.toLowerCase();
  const transactionStatus = charge?.last_transaction?.status?.toLowerCase();

  if (chargeStatus === 'paid' || chargeStatus === 'captured' || transactionStatus === 'captured') return 'PAID';
  if (
    ['failed', 'canceled', 'cancelled', 'refunded'].includes(chargeStatus ?? '') ||
    ['failed', 'not_authorized', 'canceled', 'cancelled'].includes(transactionStatus ?? '')
  ) {
    return 'FAILED';
  }
  if (
    ['authorized_pending_capture', 'waiting_capture', 'authorized'].includes(chargeStatus ?? '') ||
    transactionStatus === 'authorized_pending_capture' ||
    transactionStatus === 'waiting_capture' ||
    transactionStatus === 'authorized'
  ) {
    return 'AUTHORIZED';
  }
  return 'PENDING';
}

export function isPagarmeRecipientTransactable(status: string | null | undefined): boolean {
  return ['registration', 'affiliation', 'active'].includes(status?.toLowerCase() ?? '');
}
