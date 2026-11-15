import bcrypt from 'bcryptjs';
import jwt from 'jsonwebtoken';
import { Request, Response, NextFunction } from 'express';
import type { Role } from '@prisma/client';
import { config } from './config';
import { prisma } from './prisma';
import { logger } from './logger';

export interface AuthUser {
  userId: string;
  role: Role;
  sessionVersion?: number;
  sessionId?: string;
  email?: string;
  name?: string;
}

declare global {
  namespace Express {
    interface Request {
      auth?: AuthUser;
    }
  }
}

export async function hashPassword(password: string): Promise<string> {
  return bcrypt.hash(password, 10);
}

export async function comparePassword(password: string, hash: string): Promise<boolean> {
  return bcrypt.compare(password, hash);
}

export function signToken(
  userId: string,
  role: AuthUser['role'],
  sessionVersion = 0,
  sessionId?: string,
): string {
  return jwt.sign(
    { sub: userId, role, sv: sessionVersion, ...(sessionId ? { sid: sessionId } : {}) },
    config.jwtSecret,
    { expiresIn: '7d' },
  );
}

export function verifyToken(token: string): AuthUser {
  const payload = jwt.verify(token, config.jwtSecret) as {
    sub?: string;
    role?: AuthUser['role'];
    sv?: number;
    sid?: string;
  };
  if (!payload.sub || !payload.role) {
    throw new Error('Token sem identidade ou papel');
  }

  return {
    userId: payload.sub,
    role: payload.role,
    sessionVersion: payload.sv ?? 0,
    sessionId: payload.sid,
  };
}

export async function verifyTokenAsync(token: string): Promise<AuthUser> {
  return verifyToken(token);
}

export async function optionalAuth(req: Request, res: Response, next: NextFunction): Promise<void> {
  const header = req.headers.authorization;
  if (header && header.startsWith('Bearer ')) {
    const token = header.slice(7).trim();
    try {
      const auth = verifyToken(token);
      req.auth = auth;
      return next();
    } catch {
      // Token inválido: cai em usuário anônimo.
    }
  }

  req.auth = { userId: 'anonymous-user', role: 'CLIENT', sessionVersion: 0 };
  next();
}

export async function requireAuth(req: Request, res: Response, next: NextFunction): Promise<void> {
  const header = req.headers.authorization;
  if (!header || !header.startsWith('Bearer ')) {
    res.status(401).json({ error: 'Token não informado' });
    return;
  }

  const token = header.slice(7).trim();

  let auth: AuthUser;
  try {
    auth = verifyToken(token);
  } catch (err) {
    logger.warn('Token rejeitado', {
      path: req.originalUrl,
      error: err instanceof Error ? err.message : String(err),
    });
    res.status(401).json({ error: 'Token inválido ou expirado' });
    return;
  }

  let user: { active: boolean; role: AuthUser['role']; sessionVersion: number } | null;
  try {
    user = await prisma.user.findUnique({
      where: { id: auth.userId },
      select: { active: true, role: true, sessionVersion: true },
    });
  } catch (err) {
    logger.warn('Falha ao validar sessão no banco', {
      path: req.originalUrl,
      error: err instanceof Error ? err.message : String(err),
    });
    res.status(503).json({ error: 'Não foi possível validar a sessão. Tente novamente.' });
    return;
  }

  if (!user || !user.active || user.sessionVersion !== auth.sessionVersion) {
    res.status(401).json({ error: 'Sessão revogada ou conta indisponível' });
    return;
  }

  if (auth.sessionId) {
    const session = await prisma.userSession.findFirst({
      where: {
        id: auth.sessionId,
        userId: auth.userId,
        revokedAt: null,
        expiresAt: { gt: new Date() },
      },
      select: { id: true },
    });
    if (!session) {
      res.status(401).json({ error: 'Esta sessão foi encerrada.' });
      return;
    }
  }

  req.auth = {
    userId: auth.userId,
    role: user.role,
    sessionVersion: user.sessionVersion,
    sessionId: auth.sessionId,
  };
  next();
}

export function requireRole(...roles: AuthUser['role'][]) {
  return (req: Request, res: Response, next: NextFunction): void => {
    if (!req.auth || !roles.includes(req.auth.role)) {
      res.status(403).json({ error: 'Acesso negado' });
      return;
    }
    next();
  };
}
