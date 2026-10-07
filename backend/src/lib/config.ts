import dotenv from 'dotenv';

dotenv.config();

const isProduction = process.env.NODE_ENV === 'production';
const databaseUrl = process.env.DATABASE_URL?.trim();
const jwtSecret = process.env.JWT_SECRET?.trim();
const mercadoPagoAccessToken = process.env.MERCADO_PAGO_ACCESS_TOKEN?.trim();
const mercadoPagoPublicKey = process.env.MERCADO_PAGO_PUBLIC_KEY?.trim();
const mercadoPagoWebhookSecret = process.env.MERCADO_PAGO_WEBHOOK_SECRET?.trim();
const rawMarketplaceFeeCents =
  process.env.MERCADOPAGO_MARKETPLACE_FEE_CENTS ?? '50';
const mercadoPagoMarketplaceFeeCents = Number(rawMarketplaceFeeCents);

if (
  !Number.isSafeInteger(mercadoPagoMarketplaceFeeCents) ||
  mercadoPagoMarketplaceFeeCents < 0
) {
  throw new Error(
    'MERCADOPAGO_MARKETPLACE_FEE_CENTS deve ser um inteiro não negativo',
  );
}

if (isProduction) {
  if (!jwtSecret || jwtSecret.length < 32) {
    throw new Error('JWT_SECRET deve ter pelo menos 32 caracteres em produção');
  }
  if (!databaseUrl) {
    throw new Error('DATABASE_URL deve estar configurada em produção');
  }
}

// Em desenvolvimento, permite todas as origens — o Flutter Web dev server
// (Chrome) roda em uma porta dinâmica (ex: localhost:54342) e não pode ser
// listada estática no CORS_ORIGIN. Em produção, usa a lista restrita.
const configuredOrigins = (process.env.CORS_ORIGIN ?? (isProduction ? '' : 'http://localhost:3000'))
    .split(',')
    .map((origin) => origin.trim())
    .filter(Boolean);

if (isProduction && configuredOrigins.length === 0) {
  throw new Error('CORS_ORIGIN deve conter pelo menos uma origem em produção');
}

export const config = {
  isProduction,
  databaseUrl,
  jwtSecret: jwtSecret || 'uber_dev_secret_change_me',
  corsOrigins: isProduction ? configuredOrigins : '*',
  mercadoPagoAccessToken,
  mercadoPagoPublicKey,
  mercadoPagoWebhookUrl: process.env.MERCADO_PAGO_WEBHOOK_URL?.trim(),
  mercadoPagoWebhookSecret,
  mercadoPagoClientId: process.env.MERCADOPAGO_CLIENT_ID?.trim(),
  mercadoPagoClientSecret: process.env.MERCADOPAGO_CLIENT_SECRET?.trim(),
  mercadoPagoRedirectUri: process.env.MERCADOPAGO_REDIRECT_URI?.trim(),
  mercadoPagoEncryptionKey: process.env.MERCADOPAGO_ENCRYPTION_KEY?.trim(),
  mercadoPagoSandboxMode:
    process.env.MERCADOPAGO_ENVIRONMENT?.trim().toLowerCase() === 'sandbox',
  mercadoPagoMarketplaceFeeCents,
  mercadoPagoMarketplaceWebhookSecret:
    process.env.MERCADOPAGO_WEBHOOK_SECRET?.trim(),
  mercadoPagoMarketplaceWebhookUrl:
    process.env.MERCADOPAGO_WEBHOOK_URL?.trim(),
};
