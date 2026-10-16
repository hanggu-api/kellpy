import { z } from 'zod';

export function isValidCpf(value: string): boolean {
  if (!/^\d{11}$/.test(value) || /^(\d)\1{10}$/.test(value)) return false;
  const digits = value.split('').map(Number);
  const checkDigit = (length: number): number => {
    const sum = digits
      .slice(0, length)
      .reduce((total, digit, index) => total + digit * (length + 1 - index), 0);
    const remainder = (sum * 10) % 11;
    return remainder === 10 ? 0 : remainder;
  };
  return checkDigit(9) === digits[9] && checkDigit(10) === digits[10];
}

export const providerConnectRegistrationSchema = z.object({
  givenName: z.string().trim().min(1).max(80),
  surname: z.string().trim().min(1).max(120),
  cpf: z
    .string()
    .max(20)
    .transform((value) => value.replace(/\D/g, ''))
    .refine(isValidCpf, 'CPF inválido'),
  address: z.object({
    line1: z.string().trim().min(2).max(120),
    number: z.string().trim().min(1).max(20),
    complement: z.string().trim().max(80).optional().default(''),
    city: z.string().trim().min(2).max(80),
    state: z.string().trim().length(2).transform((value) => value.toUpperCase()),
    postalCode: z
      .string()
      .max(16)
      .transform((value) => value.replace(/\D/g, ''))
      .refine((value) => /^\d{8}$/.test(value), 'CEP inválido'),
  }),
  consent: z.literal(true),
}).strict();

export type ProviderConnectRegistration = z.infer<typeof providerConnectRegistrationSchema>;

export type StoredConnectProfile = {
  givenName: string;
  surname: string;
  dateOfBirth?: string;
  politicalExposure?: 'none' | 'existing';
  cpf: string;
  address: ProviderConnectRegistration['address'];
  bank?: {
    bankCode: string;
    branchNumber: string;
    accountNumber: string;
    accountDigit: string;
  };
  consent: true;
  bankIdempotencyKey?: string;
  stripeDocumentConsentVersion?: string;
};
