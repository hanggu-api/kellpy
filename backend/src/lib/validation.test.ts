import { describe, expect, it } from 'vitest';
import {
  loginSchema,
  parseBody,
  registerProviderSchema,
  registerSchema,
  serviceRequestSchema,
  updateMeSchema,
} from './validation';

describe('request validation', () => {
  it('applies the client role by default during registration', () => {
    const result = parseBody(registerSchema, {
      name: 'Maria Silva',
      email: 'maria@example.com',
      password: 'secret123',
    });

    expect(result.error).toBeUndefined();
    expect(result.data).toMatchObject({ name: 'Maria Silva', role: 'CLIENT' });
  });

  it('rejects incomplete login data', () => {
    const result = parseBody(loginSchema, { identifier: 'x', password: '' });

    expect(result.data).toBeUndefined();
    expect(result.error).toBeTruthy();
  });

  it('rejects privilege escalation in public registration payloads', () => {
    const result = parseBody(registerSchema, {
      name: 'Motorista sem aprovacao',
      email: 'motorista@example.com',
      password: 'secret123',
      role: 'PROVIDER',
    });

    expect(result.data).toBeUndefined();
    expect(result.error).toBeTruthy();
  });

  it('requires complete vehicle details and a valid real plate when vehicle data is provided', () => {
    const vehicle = {
      name: 'Maria Silva',
      email: 'maria@example.com',
      phone: '+5598912345678',
      password: 'secret123',
      vehicleType: 'moto',
      vehicleBrand: 'Honda',
      vehicleModel: 'CG 160 Fan',
      vehicleColor: 'Preto',
      vehicleYear: '2022',
      vehiclePlate: 'abc-1d23',
    };

    const result = parseBody(registerProviderSchema, vehicle);

    expect(result.error).toBeUndefined();
    expect(result.data).toMatchObject({ vehiclePlate: 'ABC1D23' });
    expect(
      parseBody(registerProviderSchema, {
        ...vehicle,
        vehiclePlate: 'ABC12D3',
      }).data,
    ).toBeUndefined();
    expect(
      parseBody(registerProviderSchema, {
        ...vehicle,
        vehiclePlate: undefined,
      }).data,
    ).toBeUndefined();
  });

  it('accepts a valid FCM token on profile update', () => {
    const result = parseBody(updateMeSchema, { fcmToken: 'e'.repeat(150) });
    expect(result.error).toBeUndefined();
    expect(result.data).toMatchObject({ fcmToken: 'e'.repeat(150) });
  });

  it('accepts null FCM token to unlink the device (logout)', () => {
    const result = parseBody(updateMeSchema, { fcmToken: null });
    expect(result.error).toBeUndefined();
    expect(result.data).toMatchObject({ fcmToken: null });
  });

  it('rejects empty or malformed FCM tokens', () => {
    expect(parseBody(updateMeSchema, { fcmToken: '' }).data).toBeUndefined();
    expect(parseBody(updateMeSchema, { fcmToken: 'abc' }).data).toBeUndefined();
    expect(parseBody(updateMeSchema, { fcmToken: 'tok en com espaco ok 1234567890' }).data).toBeUndefined();
  });

  it('accepts only transport categories for ride requests', () => {
    const base = {
      title: 'Viagem',
      fareQuoteToken: 'signed-token',
      originAddress: 'Origem', originLat: -7.1, originLng: -48.2,
      destAddress: 'Destino', destLat: -7.2, destLng: -48.3,
      paymentMethod: 'CASH',
    };
    expect(parseBody(serviceRequestSchema, { ...base, category: 'moto' }).error).toBeUndefined();
    expect(parseBody(serviceRequestSchema, { ...base, category: 'bicicleta' }).data).toBeUndefined();
  });

  it('accepts cash rides and ignores legacy card data', () => {
    const cashRequest = {
      title: 'Viagem',
      fareQuoteToken: 'signed-token',
      category: 'carro',
      originAddress: 'Origem',
      originLat: -7.1,
      originLng: -48.2,
      destAddress: 'Destino',
      destLat: -7.2,
      destLng: -48.3,
      paymentMethod: 'CASH',
    };

    const result = parseBody(serviceRequestSchema, {
      ...cashRequest,
      cardToken: 'legacy-token',
      paymentMethodId: 'legacy-method',
    });

    expect(result.error).toBeUndefined();
    expect(result.data).toMatchObject({ paymentMethod: 'CASH' });
    expect(result.data).not.toHaveProperty('cardToken');
    expect(result.data).not.toHaveProperty('paymentMethodId');
  });

  it('accepts Stripe card rides and rejects unsupported payment methods', () => {
    const base = {
      title: 'Viagem',
      fareQuoteToken: 'signed-token',
      category: 'carro',
      originAddress: 'Origem',
      originLat: -7.1,
      originLng: -48.2,
      destAddress: 'Destino',
      destLat: -7.2,
      destLng: -48.3,
    };

    expect(
      parseBody(serviceRequestSchema, { ...base, paymentMethod: 'CARD' }).data,
    ).toMatchObject({ paymentMethod: 'CARD' });
    expect(
      parseBody(serviceRequestSchema, { ...base, paymentMethod: 'PIX' }).data,
    ).toBeUndefined();
    expect(
      parseBody(serviceRequestSchema, {
        ...base,
        paymentMethod: 'MERCADOPAGO_POINT',
      }).data,
    ).toMatchObject({ paymentMethod: 'MERCADOPAGO_POINT' });
  });

  it('rejects legacy direct payments for new rides', () => {
    const result = parseBody(serviceRequestSchema, {
      title: 'Viagem',
      fareQuoteToken: 'signed-token',
      category: 'carro',
      originAddress: 'Origem',
      originLat: -7.1,
      originLng: -48.2,
      destAddress: 'Destino',
      destLat: -7.2,
      destLng: -48.3,
      paymentMethod: 'DIRECT',
    });

    expect(result.data).toBeUndefined();
    expect(result.error).toBeTruthy();
  });
});
