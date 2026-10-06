import dotenv from 'dotenv';

dotenv.config();

const isProduction = process.env.NODE_ENV === 'production';
const databaseUrl = process.env.DATABASE_URL?.trim();
const jwtSecret = process.env.JWT_SECRET?.trim();
const stripeSecretKey = process.env.STRIPE_SECRET_KEY?.trim();
const stripePublishableKey = process.env.STRIPE_PUBLISHABLE_KEY?.trim();
const stripeWebhookSecret = process.env.STRIPE_WEBHOOK_SECRET?.trim();
const stripePixEnabled = process.env.STRIPE_PIX_ENABLED?.trim().toLowerCase() === 'true';
const configuredStripeFeeCents = Number(process.env.STRIPE_APPLICATION_FEE_CENTS ?? 50);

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
  stripeSecretKey,
  stripePublishableKey,
  stripeWebhookSecret,
  stripePixEnabled,
  stripeApplicationFeeCents: Number.isSafeInteger(configuredStripeFeeCents) && configuredStripeFeeCents >= 0
    ? configuredStripeFeeCents
    : 50,
  stripeConnectReturnUrl: process.env.STRIPE_CONNECT_RETURN_URL?.trim(),
  stripeConnectRefreshUrl: process.env.STRIPE_CONNECT_REFRESH_URL?.trim(),
};
