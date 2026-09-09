import winston from 'winston';
import path from 'path';
import fs from 'fs';

// Garantir que o diretório de logs exista
const logDir = path.join(process.cwd(), 'logs');
if (!fs.existsSync(logDir)) {
  fs.mkdirSync(logDir, { recursive: true });
}

const isDev = process.env.NODE_ENV === 'development';
const logLevel = process.env.LOG_LEVEL || (isDev ? 'debug' : 'info');

// Formato consistente
const logFormat = winston.format.combine(
  winston.format.timestamp({ format: 'YYYY-MM-DD HH:mm:ss.SSS' }),
  winston.format.errors({ stack: true }),
  winston.format.splat(),
  winston.format.json()
);

// Formato para console (dev: colorido, prod: JSON)
const consoleFormat = isDev
  ? winston.format.combine(
      winston.format.colorize(),
      winston.format.printf(({ timestamp, level, message, ...meta }) => {
        const metaStr = Object.keys(meta).length ? ` ${JSON.stringify(meta)}` : '';
        return `${timestamp} [${level}] ${message}${metaStr}`;
      })
    )
  : winston.format.combine(
      winston.format.printf(({ timestamp, level, message, ...meta }) => {
        const metaStr = Object.keys(meta).length ? ` ${JSON.stringify(meta)}` : '';
        return `${timestamp} [${level}] ${message}${metaStr}`;
      })
    );

export const logger = winston.createLogger({
  level: logLevel,
  format: logFormat,
  defaultMeta: { service: 'uber-backend' },
  transports: [
    // Console (sempre ativo)
    new winston.transports.Console({
      format: consoleFormat,
      level: logLevel,
    }),
    // Arquivo para erros
    new winston.transports.File({
      filename: path.join(logDir, 'error.log'),
      level: 'error',
      format: logFormat,
    }),
    // Arquivo para tudo (debug+)
    new winston.transports.File({
      filename: path.join(logDir, 'combined.log'),
      level: logLevel,
      format: logFormat,
    }),
  ],
});

// Helper para log de request HTTP
export const logRequest = (message: string, meta?: Record<string, unknown>) => {
  logger.info(message, meta);
};

// Helper para log de erro
export const logError = (message: string, error?: Error, meta?: Record<string, unknown>) => {
  if (error) {
    logger.error(message, { error: error.message, stack: error.stack, ...meta });
  } else {
    logger.error(message, meta);
  }
};

export default logger;
