import { z } from 'zod';
import { isValidColor, isValidModelForBrand, isValidVehicleYear } from './vehicleCatalog';

export const registerSchema = z.object({
  name: z.string().min(2).max(120),
  email: z.string().email().optional().or(z.literal('')),
  phone: z.string().min(8).max(20).optional(),
  password: z.string().min(6).max(100),
  // Este endpoint cadastra somente clientes. Motoristas usam a rota dedicada
  // que cria usuário e perfil de prestador na mesma transação.
  role: z.literal('CLIENT').default('CLIENT'),
  referralCode: z.string().trim().regex(/^[A-Za-z0-9_-]{4,32}$/).optional(),
  deviceId: z.string().uuid().optional(),
  deviceName: z.string().trim().min(1).max(80).optional(),
});

export const registerProviderSchema = z.object({
  name: z.string().min(2).max(120),
  email: z.string().email(),
  phone: z.string().min(8).max(20),
  password: z.string().min(6).max(100),
  referralCode: z.string().trim().regex(/^[A-Za-z0-9_-]{4,32}$/).optional(),
  deviceId: z.string().uuid().optional(),
  deviceName: z.string().trim().min(1).max(80).optional(),
  vehicleType: z.enum(['carro', 'moto']).optional(),
  vehicleBrand: z.string().trim().min(2).max(40).optional(),
  vehicleModel: z.string().trim().min(2).max(80).optional(),
  vehicleColor: z.string().trim().min(2).max(40).refine(isValidColor, 'Cor inválida').optional(),
  vehicleYear: z
    .string()
    .regex(/^(19|20)\d{2}$/)
    .refine(isValidVehicleYear, 'Ano do veículo inválido')
    .optional(),
  vehiclePlate: z
    .string()
    .trim()
    .transform((value) => value.toUpperCase().replace(/[\s-]/g, ''))
    .refine(
      (value) => /^(?:[A-Z]{3}\d[A-Z]\d{2}|[A-Z]{3}\d{4})$/.test(value),
      'Informe uma placa brasileira válida',
    )
    .optional(),
}).superRefine((data, context) => {
  const vehicleFields = [
    'vehicleType',
    'vehicleBrand',
    'vehicleModel',
    'vehicleColor',
    'vehicleYear',
    'vehiclePlate',
  ] as const;
  const hasVehicleData = vehicleFields.some((field) => data[field] !== undefined);
  if (!hasVehicleData) return;

  for (const field of vehicleFields) {
    if (data[field] === undefined || data[field] === '') {
      context.addIssue({
        code: z.ZodIssueCode.custom,
        path: [field],
        message: 'Informe todos os dados do veículo, incluindo a placa real',
      });
    }
  }
  if (
    !isValidModelForBrand(
      data.vehicleBrand,
      data.vehicleModel,
      data.vehicleType,
    )
  ) {
    context.addIssue({
      code: z.ZodIssueCode.custom,
      path: ['vehicleModel'],
      message: 'Modelo não pertence à marca informada',
    });
  }
});

export const loginSchema = z.object({
  identifier: z.string().min(3).max(120),
  password: z.string().min(1),
  deviceId: z.string().uuid().optional(),
  deviceName: z.string().trim().min(1).max(80).optional(),
});

export const updateMeSchema = z.object({
  name: z.string().min(2).max(120).optional(),
  email: z.string().email().optional().or(z.literal('')),
  phone: z.string().min(8).max(20).optional(),
  // Token FCM: null limpa o token (logout/troca de aparelho).
  // Limite 500 chars + sem espacos (tokens reais tem ~150-200 chars).
  fcmToken: z.string().min(10).max(500).regex(/^\S+$/).nullable().optional(),
  pushNotificationsEnabled: z.boolean().optional(),
});

export const becomeProviderSchema = z.object({
  bio: z.string().max(500).optional(),
  serviceAreaRadiusKm: z.number().min(1).max(500).default(20),
});

export const providerProfileSchema = z.object({
  bio: z.string().max(500).optional(),
  serviceAreaRadiusKm: z.number().min(1).max(500).optional(),
  vehicleType: z.enum(['carro', 'moto']).optional(),
  vehicleBrand: z.string().min(2).max(40).optional(),
  vehicleModel: z.string().min(2).max(80).optional(),
  vehicleColor: z.string().min(2).max(40).refine(isValidColor, 'Cor inválida').optional(),
  vehicleYear: z
    .string()
    .regex(/^(19|20)\d{2}$/)
    .refine(isValidVehicleYear, 'Ano do veículo inválido')
    .optional(),
  vehiclePlate: z
    .string()
    .trim()
    .transform((value) => value.toUpperCase().replace(/[\s-]/g, ''))
    .refine(
      (value) => /^(?:[A-Z]{3}\d[A-Z]\d{2}|[A-Z]{3}\d{4})$/.test(value),
      'Informe uma placa brasileira válida',
    )
    .optional(),
}).refine(
  (data) => isValidModelForBrand(data.vehicleBrand, data.vehicleModel, data.vehicleType),
  { message: 'Modelo não pertence à marca informada', path: ['vehicleModel'] },
);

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
  paymentMethod: z.enum(['CASH', 'CARD', 'MERCADOPAGO_POINT', 'MERCADOPAGO_CARD']),
  fareQuoteToken: z.string().min(1).max(32_768),
  scheduledFor: z.string().datetime({ offset: true }).optional(),
  quietRide: z.boolean().default(false),
  extraLuggage: z.boolean().default(false),
});

export const rideQuoteSchema = z.object({
  category: z.enum(['carro', 'moto']),
  originAddress: z.string().min(3).max(300),
  originLat: z.number().min(-90).max(90),
  originLng: z.number().min(-180).max(180),
  destAddress: z.string().min(3).max(300),
  destLat: z.number().min(-90).max(90),
  destLng: z.number().min(-180).max(180),
  paymentMethod: z.enum(['CASH', 'CARD', 'MERCADOPAGO_POINT', 'MERCADOPAGO_CARD']),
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
  cashTendered: z.number().positive().max(100000).optional(),
});

export const paymentMethodChangeSchema = z.object({
  method: z.enum(['CASH']),
});

export const checkoutSchema = z.object({}).strict();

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
