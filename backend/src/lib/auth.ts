import bcrypt from 'bcryptjs';
import jwt from 'jsonwebtoken';
import { Request, Response, NextFunction } from 'express';
import { config } from './config';
import { prisma } from './prisma';

export interface AuthUser {
  userId: string;
  role: 'CLIENT' | 'PROVIDER' | 'ADMIN';
  sessionVersion?: number;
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

export function signToken(userId: string, role: AuthUser['role'], sessionVersion = 0): string {
  return jwt.sign({ sub: userId, role, sv: sessionVersion }, config.jwtSecret, { expiresIn: '7d' });
}

export function verifyToken(token: string): AuthUser {
  const payload = jwt.verify(token, config.jwtSecret) as { sub?: string; role?: AuthUser['role']; sv?: number };
  if (!payload.sub || !payload.role) {
    throw new Error('Token sem identidade ou papel');
  }
  return { userId: payload.sub, role: payload.role, sessionVersion: payload.sv ?? 0 };
}

export async function requireAuth(req: Request, res: Response, next: NextFunction): Promise<void> {
  const header = req.headers.authorization;
  if (!header || !header.startsWith('Bearer ')) {
    res.status(401).json({ error: 'Token não informado' });
    return;
  }
  try {
    const tokenAuth = verifyToken(header.slice(7));
    const user = await prisma.user.findUnique({
      where: { id: tokenAuth.userId },
      select: { active: true, role: true, sessionVersion: true },
    });
    if (!user || !user.active || user.sessionVersion !== tokenAuth.sessionVersion) {
      res.status(401).json({ error: 'Sessão inválida ou expirada' });
      return;
    }
    req.auth = { userId: tokenAuth.userId, role: user.role, sessionVersion: user.sessionVersion };
    next();
  } catch {
    res.status(401).json({ error: 'Token inválido ou expirado' });
  }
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
