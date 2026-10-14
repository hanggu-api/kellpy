import { createServer } from 'http';
import app from './app';
import { liveHub } from './lib/ws';
import { seedSearchIndex } from './lib/nlp';
import logger from './lib/logger';
import { startPixRefundWorker } from './routes/mercadoPago';

const PORT = Number(process.env.PORT) || 3001;

const server = createServer(app);
liveHub.attach(server);
let stopPixRefundWorker: (() => void) | undefined;

server.listen(PORT, () => {
  logger.info('Uber Backend starting', { port: PORT, env: process.env.NODE_ENV, logLevel: process.env.LOG_LEVEL });
  stopPixRefundWorker = startPixRefundWorker();

  // Popula o índice de busca NLP (idempotente) em segundo plano.
  // Não bloqueia o start do servidor: falha aqui não derruba a API.
  void seedSearchIndex()
    .then((entries) => logger.info('Índice NLP pronto', { entries }))
    .catch((error: Error) => logger.warn('Falha ao popular índice NLP', { error: error.message }));
});

// Graceful shutdown
process.on('SIGTERM', () => {
  logger.info('SIGTERM received, closing server...');
  stopPixRefundWorker?.();
  server.close(() => {
    logger.info('Server closed');
    process.exit(0);
  });
});

process.on('uncaughtException', (err) => {
  logger.error('Uncaught exception', { error: err.message, stack: err.stack });
  process.exit(1);
});

process.on('unhandledRejection', (reason: Error) => {
  logger.error('Unhandled rejection', { error: reason.message, stack: (reason as Error).stack });
});
