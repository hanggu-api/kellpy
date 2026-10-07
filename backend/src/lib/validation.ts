import { z } from 'zod';

export const registerSchema = z.object({
  name: z.string().min(2).max(120),
  email: z.string().email().optional().or(z.literal('')),
  phone: z.string().min(8).max(20).optional(),
  password: z.string().min(6).max(100),
  // A conta sempre nasce como cliente; a habilitacao de prestador exige
  // autenticacao e passa pelo endpoint protegido de conversao.
  role: z.literal('CLIENT').default('CLIENT'),
});

export const loginSchema = z.object({
  identifier: z.string().min(3).max(120),
  password: z.string().min(1),
});

export const updateMeSchema = z.object({
  name: z.string().min(2).max(120).optional(),
  email: z.string().email().optional().or(z.literal('')),
  phone: z.string().min(8).max(20).optional(),
  // Token FCM: null limpa o token (logout/troca de aparelho).
  // Limite 500 chars + sem espacos (tokens reais tem ~150-200 chars).
  fcmToken: z.string().min(10).max(500).regex(/^\S+$/).nullable().optional(),
});

export const becomeProviderSchema = z.object({
  bio: z.string().max(500).optional(),
  serviceAreaRadiusKm: z.number().min(1).max(500).default(20),
});

export const providerProfileSchema = z.object({
  bio: z.string().max(500).optional(),
  serviceAreaRadiusKm: z.number().min(1).max(500).optional(),
  vehicleType: z.enum(['carro', 'moto']).optional(),
  vehicleModel: z.string().min(2).max(80).optional(),
  vehicleColor: z.string().min(2).max(40).optional(),
  vehiclePlate: z.string().regex(/^[A-Za-z0-9-]{4,10}$/).optional(),
});

export const providerServicesSchema = z.object({
  title: z.string().min(2).max(120),
  category: z.string().min(2).max(60).default('geral'),
  priceHint: z.number().positive().optional(),
});

export const serviceRequestSchema = z.object({
  title: z.string().min(3).max(120),
  description: z.string().max(1000).optional(),
  category: z.enum(['carro', 'moto']),
  originAddress: z.string().min(3).max(300),
  originLat: z.number().min(-90).max(90),
  originLng: z.number().min(-180).max(180),
  destAddress: z.string().min(3).max(300),
  destLat: z.number().min(-90).max(90),
  destLng: z.number().min(-180).max(180),
  paymentMethod: z.enum([
    'DIRECT',
    'PIX',
    'CARD',
    'CASH',
    'MERCADOPAGO_SANDBOX',
  ]),
  cardToken: z.string().min(8).max(500).optional(),
  paymentMethodId: z.string().min(2).max(80).optional(),
  paymentMethodType: z.literal('credit_card').optional(),
  installments: z.literal(1).optional(),
  identificationNumber: z.string().regex(/^\d{11}$/).optional(),
}).superRefine((value, context) => {
  const cardFields = [value.cardToken, value.paymentMethodId, value.paymentMethodType]
    .filter((item) => item !== undefined);
  if (value.paymentMethod === 'CARD' && cardFields.length !== 3) {
    context.addIssue({ code: z.ZodIssueCode.custom, message: 'Pré-autorização exige um cartão de crédito válido' });
  }
  if (value.paymentMethod !== 'CARD' && (cardFields.length > 0 || value.identificationNumber !== undefined)) {
    context.addIssue({ code: z.ZodIssueCode.custom, message: 'Dados de cartão só são aceitos para corridas no crédito' });
  }
});

export const rideQuoteSchema = z.object({
  category: z.enum(['carro', 'moto']),
  originLat: z.number().min(-90).max(90),
  originLng: z.number().min(-180).max(180),
  destLat: z.number().min(-90).max(90),
  destLng: z.number().min(-180).max(180),
  paymentMethod: z.enum([
    'DIRECT',
    'PIX',
    'CARD',
    'CASH',
    'MERCADOPAGO_SANDBOX',
  ]),
});

export const offerSchema = z.object({
  price: z.number().positive(),
  message: z.string().max(500).optional(),
});

export const negotiationSchema = z.object({
  price: z.number().positive(),
  message: z.string().max(500).optional(),
});

export const statusSchema = z.object({
  // 'ACCEPTED' aparece para o motorista voltar ao ponto de embarque depois de
  // registrar que passou do ponto; a política de ator limita isso a ele.
  status: z.enum(['ACCEPTED', 'MISSED_PICKUP', 'ARRIVED', 'IN_PROGRESS', 'COMPLETED', 'CANCELLED']),
  pin: z.string().regex(/^\d{4}$/).optional(),
  reason: z.string().min(3).max(300).optional(),
  lat: z.number().min(-90).max(90).optional(),
  lng: z.number().min(-180).max(180).optional(),
});

export const reviewSchema = z.object({
  rating: z.number().int().min(1).max(5),
  comment: z.string().max(1000).optional(),
});

export const paymentSchema = z.object({
  method: z.enum(['CASH', 'DIRECT']),
});

export const paymentMethodChangeSchema = z.object({
  method: z.enum(['PIX', 'DIRECT']),
});

export const checkoutSchema = z.object({
  cardToken: z.string().min(8).max(500).optional(),
  paymentMethodId: z.string().min(2).max(80).optional(),
  paymentMethodType: z.literal('credit_card').optional(),
  installments: z.number().int().min(1).max(12).optional(),
  identificationNumber: z.string().regex(/^\d{11}$/).optional(),
}).superRefine((value, context) => {
  const supplied = [value.cardToken, value.paymentMethodId, value.paymentMethodType]
    .filter((item) => item !== undefined);
  if (supplied.length > 0 && supplied.length < 3) {
    context.addIssue({ code: z.ZodIssueCode.custom, message: 'Dados do cartão incompletos' });
  }
});

export const savedCardSchema = z.object({
  token: z.string().min(8).max(500),
});

export const routeChangeSchema = z.object({
  destAddress: z.string().min(3).max(300),
  destLat: z.number().min(-90).max(90),
  destLng: z.number().min(-180).max(180),
});

export const rideStopSchema = routeChangeSchema;

export const locationSchema = z.object({
  lat: z.number().min(-90).max(90),
  lng: z.number().min(-180).max(180),
  heading: z.number().optional(),
  speedKmh: z.number().optional(),
});

export const availabilitySchema = z.object({
  available: z.boolean(),
});

export function parseBody<T>(schema: z.ZodType<T>, body: unknown): { data?: T; error?: string } {
  const result = schema.safeParse(body);
  if (!result.success) {
    return { error: result.error.issues[0]?.message ?? 'Dados inválidos' };
  }
  return { data: result.data };
}
