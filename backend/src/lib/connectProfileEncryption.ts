import { createCipheriv, createDecipheriv, randomBytes } from 'node:crypto';
import { config } from './config';

const algorithm = 'aes-256-gcm';
const version = 'v1';

function getKey(): Buffer {
  const value = config.stripeConnectDataEncryptionKey;
  if (!value || !/^[a-f\d]{64}$/i.test(value)) {
    throw new Error('STRIPE_CONNECT_DATA_ENCRYPTION_KEY deve conter 64 caracteres hexadecimais');
  }
  return Buffer.from(value, 'hex');
}

export function encryptConnectProfile(profile: unknown): string {
  const iv = randomBytes(12);
  const cipher = createCipheriv(algorithm, getKey(), iv);
  const encrypted = Buffer.concat([
    cipher.update(JSON.stringify(profile), 'utf8'),
    cipher.final(),
  ]);
  const tag = cipher.getAuthTag();
  return [version, iv.toString('base64url'), tag.toString('base64url'), encrypted.toString('base64url')].join('.');
}

export function decryptConnectProfile<T>(value: string): T {
  const [storedVersion, ivValue, tagValue, encryptedValue, ...extra] = value.split('.');
  if (
    storedVersion !== version ||
    !ivValue ||
    !tagValue ||
    !encryptedValue ||
    extra.length > 0
  ) {
    throw new Error('Formato de perfil Connect criptografado inválido');
  }
  const decipher = createDecipheriv(algorithm, getKey(), Buffer.from(ivValue, 'base64url'));
  decipher.setAuthTag(Buffer.from(tagValue, 'base64url'));
  const plaintext = Buffer.concat([
    decipher.update(Buffer.from(encryptedValue, 'base64url')),
    decipher.final(),
  ]).toString('utf8');
  return JSON.parse(plaintext) as T;
}
