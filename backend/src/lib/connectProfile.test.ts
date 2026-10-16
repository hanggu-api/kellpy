import { describe, expect, it } from 'vitest';
import { providerConnectRegistrationSchema } from './connectProfile';

describe('providerConnectRegistrationSchema', () => {
  it('accepts a valid CPF and normalizes CPF, CEP, and state', () => {
    const result = providerConnectRegistrationSchema.safeParse({
      givenName: 'Maria',
      surname: 'Silva',
      cpf: '529.982.247-25',
      address: {
        line1: 'Rua das Flores',
        number: '123',
        city: 'São Paulo',
        state: 'sp',
        postalCode: '01001-000',
      },
      consent: true,
    });

    expect(result.success).toBe(true);
    if (!result.success) return;
    expect(result.data.cpf).toBe('52998224725');
    expect(result.data.address).toEqual({
      line1: 'Rua das Flores',
      number: '123',
      complement: '',
      city: 'São Paulo',
      state: 'SP',
      postalCode: '01001000',
    });
  });

  it.each(['11111111111', '12345678901', '52998224724'])(
    'rejects invalid CPF %s',
    (cpf) => {
      const result = providerConnectRegistrationSchema.safeParse({
        givenName: 'Maria',
        surname: 'Silva',
        cpf,
        address: {
          line1: 'Rua das Flores',
          number: '123',
          city: 'São Paulo',
          state: 'SP',
          postalCode: '01001000',
        },
        consent: true,
      });

      expect(result.success).toBe(false);
    },
  );
});
