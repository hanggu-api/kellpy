import { Request, Response, NextFunction } from 'express';

type Bucket = { count: number; resetAt: number };

// Chave de limitacao por padrao usa o IP; pode ser trocada para identificar
// um usuario autenticado e proteger endpoints sensiveis contra abuso de conta.
type KeyFn = (req: Request) => string;

function createLimiter(windowMs: number, max: number, name: string, keyFn?: KeyFn) {
  const buckets = new Map<string, Bucket>();
  return (req: Request, res: Response, next: NextFunction): void => {
    const key = `${name}:${keyFn ? keyFn(req) : req.ip}`;
    const now = Date.now();
    const current = buckets.get(key);
    const bucket = !current || current.resetAt <= now
      ? { count: 0, resetAt: now + windowMs }
      : current;
    bucket.count++;
    buckets.set(key, bucket);
    if (buckets.size > 10_000) {
      for (const [bucketKey, value] of buckets) {
        if (value.resetAt <= now) buckets.delete(bucketKey);
      }
    }
    res.setHeader('RateLimit-Limit', max);
    res.setHeader('RateLimit-Remaining', Math.max(0, max - bucket.count));
    if (bucket.count > max) {
      res.setHeader('Retry-After', Math.ceil((bucket.resetAt - now) / 1000));
      res.status(429).json({ error: 'Muitas tentativas. Tente novamente em instantes.' });
      return;
    }
    next();
  };
}

export const apiRateLimit = createLimiter(60_000, 300, 'api');
export const authRateLimit = createLimiter(15 * 60_000, 100, 'auth');

// Limite por usuario autenticado: evita que um unico cliente/motorista abuse
// de endpoints sensiveis (despacho, localizacao, ofertas). Sem sessao valida,
// recai no IP como identidade.
export const userRateLimit = createLimiter(
  60_000,
  600,
  'user',
  (req: Request) => (req.auth ? req.auth.userId : (req.ip ?? 'unknown')),
);
