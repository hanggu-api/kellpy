import dotenv from 'dotenv';

dotenv.config();

const isProduction = process.env.NODE_ENV === 'production';
const jwtSecret = process.env.JWT_SECRET?.trim();

if (isProduction && (!jwtSecret || jwtSecret.length < 32)) {
  throw new Error('JWT_SECRET deve ter pelo menos 32 caracteres em produção');
}

// Em desenvolvimento, permite todas as origens — o Flutter Web dev server
// (Chrome) roda em uma porta dinâmica (ex: localhost:54342) e não pode ser
// listada estática no CORS_ORIGIN. Em produção, usa a lista restrita.
const configuredOrigins = (process.env.CORS_ORIGIN ?? 'http://localhost:3000')
    .split(',')
    .map((origin) => origin.trim())
    .filter(Boolean);

export const config = {
  isProduction,
  jwtSecret: jwtSecret || 'uber_dev_secret_change_me',
  corsOrigins: isProduction ? configuredOrigins : '*',
};