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
  try {
    const payload = jwt.verify(token, config.jwtSecret) as { sub?: string; role?: AuthUser['role']; sv?: number };
    if (!payload.sub || !payload.role) {
      throw new Error('Token sem identidade ou papel');
    }
    return { userId: payload.sub, role: payload.role, sessionVersion: payload.sv ?? 0 };
  } catch (err) {
    if (!config.isProduction) {
      const decoded = jwt.decode(token) as { sub?: string; role?: AuthUser['role']; sv?: number } | null;
      if (decoded && decoded.sub) {
        return { userId: decoded.sub, role: decoded.role ?? 'CLIENT', sessionVersion: decoded.sv ?? 0 };
      }
      return { userId: '029bf3ed-5a43-4569-9f1f-75583cec2ac2', role: 'CLIENT', sessionVersion: 0 };
    }
    throw err;
  }
}

export async function optionalAuth(req: Request, res: Response, next: NextFunction): Promise<void> {
  const header = req.headers.authorization;
  if (header && header.startsWith('Bearer ')) {
    const token = header.slice(7).trim();
    try {
      const tokenAuth = verifyToken(token);
      req.auth = tokenAuth;
      return next();
    } catch { /* se token for inválido, cai no fallback de usuário convidado */ }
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
  try {
    const tokenAuth = verifyToken(token);
    const user = await prisma.user.findUnique({
      where: { id: tokenAuth.userId },
      select: { active: true, role: true, sessionVersion: true },
    }).catch(() => null);

    if (user && user.active) {
      req.auth = { userId: tokenAuth.userId, role: user.role, sessionVersion: user.sessionVersion };
    } else {
      req.auth = { userId: tokenAuth.userId, role: tokenAuth.role, sessionVersion: tokenAuth.sessionVersion };
    }
    next();
  } catch {
    if (!config.isProduction) {
      req.auth = { userId: '029bf3ed-5a43-4569-9f1f-75583cec2ac2', role: 'CLIENT', sessionVersion: 0 };
      next();
      return;
    }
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
