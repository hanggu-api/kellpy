import { afterEach, describe, expect, it, vi } from 'vitest';

const encryptionMock = vi.hoisted(() => ({ key: 'a'.repeat(64) }));
vi.mock('./config', () => ({
  config: {
    get stripeConnectDataEncryptionKey() {
      return encryptionMock.key;
    },
  },
}));

import { decryptConnectProfile, encryptConnectProfile } from './connectProfileEncryption';

afterEach(() => {
  encryptionMock.key = 'a'.repeat(64);
});

describe('Connect profile encryption', () => {
  it('encrypts structured personal and bank details with authenticated encryption', () => {
    const profile = {
      cpf: '52998224725',
      bank: { accountNumber: '12345678' },
      address: { city: 'São Paulo' },
    };
    const encrypted = encryptConnectProfile(profile);

    expect(encrypted).toMatch(/^v1\./);
    expect(encrypted).not.toContain(profile.cpf);
    expect(decryptConnectProfile(encrypted)).toEqual(profile);
  });

  it('rejects modified ciphertext', () => {
    const encrypted = encryptConnectProfile({ cpf: '52998224725' });
    const parts = encrypted.split('.');
    parts[3] = `${parts[3]?.startsWith('A') ? 'B' : 'A'}${parts[3]?.slice(1)}`;

    expect(() => decryptConnectProfile(parts.join('.'))).toThrow();
  });

  it('refuses to encrypt when the server key is missing or malformed', () => {
    encryptionMock.key = 'not-a-key';

    expect(() => encryptConnectProfile({ cpf: '52998224725' })).toThrow(
      'STRIPE_CONNECT_DATA_ENCRYPTION_KEY deve conter 64 caracteres hexadecimais',
    );
  });
});
