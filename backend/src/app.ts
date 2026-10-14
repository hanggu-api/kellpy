import express from 'express';
import cors from 'cors';
import helmet from 'helmet';
import logger from './lib/logger';
import { config } from './lib/config';
import healthRoutes from './routes/health';
import authRoutes from './routes/auth';
import userRoutes from './routes/users';
import serviceRoutes from './routes/services';
import providerRoutes from './routes/providers';
import adminRoutes from './routes/admin';
import geoRoutes from './routes/geo';
import { apiRateLimit, authRateLimit } from './lib/rateLimit';
import { randomUUID } from 'crypto';
import verificationRoutes from './routes/verification';
import aiRoutes from './routes/ai';
import learningRoutes from './routes/learning';
import supportRoutes from './routes/support';
import foodRoutes from './routes/food';
import pharmacyRoutes from './routes/pharmacies';
import importRoutes from './routes/import_places';
import placesRoutes from './routes/places';
import paymentRoutes from './routes/payment';
import mercadoPagoRoutes, { mercadoPagoWebhookRoutes } from './routes/mercadoPago';
import pagBankRoutes, { pagBankAdminRoutes } from './routes/pagbank';
import publicTrackingRoutes from './routes/public_tracking';
import layoutRoutes from './routes/layout';
import notificationRoutes from './routes/notifications';
import vehicleCatalogRoutes from './routes/vehicleCatalog';
import { PagBankApiError } from './lib/pagbank';
import { MercadoPagoApiError } from './lib/mercadoPago';

const app = express();
app.set('trust proxy', 1);

app.use(cors({
  origin: config.isProduction
    ? (origin, callback) => {
        const isLocalFlutterOrigin = origin != null &&
          /^http:\/\/(localhost|127\.0\.0\.1|\[::1\])(:\d+)?$/.test(origin);
        callback(
          null,
          origin == null || config.corsOrigins.includes(origin) || isLocalFlutterOrigin,
        );
      }
    : true,
  credentials: true,
}));
app.use(helmet({ crossOriginResourcePolicy: { policy: 'cross-origin' } }));
app.use(express.json({
  limit: '1mb',
  verify: (req, _res, body) => {
    if (req.url?.startsWith('/api/v1/payments/webhooks/stripe')) {
      (req as typeof req & { rawBody?: Buffer }).rawBody = Buffer.from(body);
    }
  },
}));
app.use((req, res, next) => {
  const requestId = req.header('x-request-id')?.slice(0, 80) || randomUUID();
  res.setHeader('x-request-id', requestId);
  next();
});
app.use('/api/v1', apiRateLimit);

// Morgan → Winston (log HTTP verboso)
app.use((req, res, next) => {
  logger.info(`${req.method} ${req.path}`, {
    method: req.method,
    url: req.path,
    ip: req.ip,
    userAgent: req.get('user-agent'),
  });
  next();
});

app.get('/', (_req, res) => {
  res.json({ service: 'uber-backend', status: 'ok', docs: '/api/v1' });
});

app.use('/api/v1', healthRoutes);
app.use('/api/v1/auth', authRateLimit, authRoutes);
app.use('/api/v1/users', userRoutes);
app.use('/api/v1/services', serviceRoutes);
app.use('/api/v1/providers', providerRoutes);
app.use('/api/v1/admin', adminRoutes);
app.use('/api/v1/geo', geoRoutes);
app.use('/api/v1/ai', aiRoutes);
app.use('/api/v1/learning', learningRoutes);
app.use('/api/v1/support', supportRoutes);
app.use('/api/v1/verification', verificationRoutes);
app.use('/api/v1/food', foodRoutes);
app.use('/api/v1/pharmacies', pharmacyRoutes);
app.use('/api/v1/import', importRoutes);
app.use('/api/v1/places', placesRoutes);
app.use('/api/v1/payments', mercadoPagoWebhookRoutes);
app.use('/api/v1/payments/mercadopago', mercadoPagoRoutes);
app.use('/api/v1/payments/pagbank', pagBankRoutes);
app.use('/api/v1/payments/pagbank', pagBankAdminRoutes);
app.use('/api/v1/payments', paymentRoutes);
app.use('/api/v1/public', publicTrackingRoutes);
app.use('/api/v1/layout', layoutRoutes);
app.use('/api/v1/notifications', notificationRoutes);
app.use('/api/v1/vehicle-catalog', vehicleCatalogRoutes);



// 404
app.use((_req, res) => {
  res.status(404).json({ error: 'Rota não encontrada' });
});

// Error handler centralizado
app.use((err: Error, req: express.Request, res: express.Response, _next: express.NextFunction) => {
  logger.error('Unhandled error', {
    requestId: req.header('x-request-id') ?? res.getHeader('x-request-id'),
    error: err.message,
    stack: err.stack,
  });
  if (err instanceof PagBankApiError) {
    res.status(502).json({
      code: 'PAGBANK_UPSTREAM_ERROR',
      error: err.status === 403
        ? 'PagBank não autorizou a solicitação. Verifique as credenciais e o ambiente configurado.'
        : `Não foi possível concluir a solicitação no PagBank (HTTP ${err.status}).`,
      requestId: req.header('x-request-id') ?? res.getHeader('x-request-id'),
    });
    return;
  }
  if (err instanceof MercadoPagoApiError) {
    const credentialsRejected = err.status === 401 || err.status === 403;
    const operation = err.diagnostic.operation;
    const credentialsError =
      operation === 'oauth_token_exchange'
        ? 'O Mercado Pago recusou a autorização OAuth do motorista. Confira o Client ID, Client Secret, URI de callback registrada e ambiente da aplicação.'
        : operation === 'account_identity'
          ? 'O token da conta Mercado Pago conectada foi recusado. Reconecte a conta do motorista no ambiente configurado.'
          : 'O Mercado Pago recusou as credenciais ou a permissão desta operação. Confira as credenciais e o ambiente configurado.';
    res.status(502).json({
      code: credentialsRejected
        ? 'MERCADOPAGO_CREDENTIALS_REJECTED'
        : 'MERCADOPAGO_UPSTREAM_ERROR',
      error: credentialsRejected
        ? credentialsError
        : `Não foi possível concluir a operação no Mercado Pago (HTTP ${err.status}).`,
      requestId: req.header('x-request-id') ?? res.getHeader('x-request-id'),
    });
    return;
  }
  res.status(500).json({ error: 'Erro interno do servidor' });
});

export default app;
