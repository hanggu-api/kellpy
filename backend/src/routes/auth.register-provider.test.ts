import { afterAll, beforeAll, beforeEach, describe, expect, it, vi } from 'vitest';
import express from 'express';
import type { AddressInfo } from 'node:net';

const registerProviderMock = vi.hoisted(() => ({
  findUser: vi.fn(),
  createProviderUser: vi.fn(),
  writeAuditLog: vi.fn(),
  revokeSessions: vi.fn(async () => ({ count: 0 })),
  createSession: vi.fn(async () => ({ id: 'session-1' })),
}));

vi.mock('../lib/prisma', () => ({
  prisma: {
    user: { findFirst: registerProviderMock.findUser },
    $transaction: (callback: (tx: unknown) => Promise<unknown>) =>
      callback({
        userSession: {
          updateMany: registerProviderMock.revokeSessions,
          create: registerProviderMock.createSession,
        },
      }),
  },
}));
vi.mock('../lib/validation', () => ({
  registerProviderSchema: {
    safeParse: (value: unknown) => {
      if (
        typeof value !== 'object' ||
        value == null ||
        !('name' in value) ||
        !('email' in value) ||
        !('phone' in value) ||
        !('password' in value)
      ) {
        return { success: false };
      }
      return { success: true, data: value };
    },
  },
  registerSchema: {},
  loginSchema: {},
  parseBody: (schema: { safeParse(value: unknown): { success: boolean; data?: unknown } }, value: unknown) => {
    const result = schema.safeParse(value);
    return result.success
      ? { data: result.data }
      : { error: 'Dados obrigatórios ausentes' };
  },
}));
vi.mock('../lib/auth', () => ({
  hashPassword: vi.fn(async () => 'hashed-password'),
  comparePassword: vi.fn(),
  signToken: vi.fn(() => 'provider-token'),
  requireAuth: (_req: unknown, _res: unknown, next: () => void) => next(),
}));
vi.mock('../lib/audit', () => ({
  writeAuditLog: registerProviderMock.writeAuditLog,
}));
vi.mock('../lib/providerOnboarding', () => ({
  createProviderUser: registerProviderMock.createProviderUser,
}));

import authRoutes from './auth';

const app = express();
app.use(express.json());
app.use('/auth', authRoutes);

let server: ReturnType<typeof app.listen>;
let baseUrl: string;

beforeAll(async () => {
  server = app.listen(0, '127.0.0.1');
  await new Promise<void>((resolve) => server.once('listening', resolve));
  baseUrl = `http://127.0.0.1:${(server.address() as AddressInfo).port}/auth`;
});

afterAll(async () => {
  server.closeAllConnections();
  await new Promise<void>((resolve, reject) =>
    server.close((error) => error ? reject(error) : resolve()),
  );
});

beforeEach(() => {
  vi.clearAllMocks();
  registerProviderMock.findUser.mockResolvedValue(null);
  registerProviderMock.createProviderUser.mockResolvedValue({
    user: {
      id: 'driver-1',
      name: 'Maria Silva',
      email: 'maria@example.test',
      phone: '+5598912345678',
      avatarUrl: null,
      role: 'PROVIDER',
      active: true,
      createdAt: new Date('2026-10-16T12:00:00.000Z'),
      sessionVersion: 0,
    },
    provider: { id: 'provider-1', serviceAreaRadiusKm: 20 },
  });
});

describe('POST /auth/register/provider', () => {
  it('creates a provider account without starting Stripe onboarding', async () => {
    const response = await fetch(`${baseUrl}/register/provider`, {
      method: 'POST',
      headers: { 'content-type': 'application/json' },
      body: JSON.stringify({
        name: 'Maria Silva',
        email: 'maria@example.test',
        phone: '+5598912345678',
        password: 'secure-password',
      }),
    });

    const body = await response.json();
    expect(response.status).toBe(201);
    expect(body).toMatchObject({
      token: 'provider-token',
      user: { id: 'driver-1', role: 'PROVIDER' },
      provider: { id: 'provider-1', serviceAreaRadiusKm: 20 },
    });
    expect(registerProviderMock.createProviderUser).toHaveBeenCalledWith(
      expect.objectContaining({
        name: 'Maria Silva',
        email: 'maria@example.test',
        passwordHash: 'hashed-password',
        serviceAreaRadiusKm: 20,
      }),
    );
  });

  it('passes the real vehicle plate and vehicle details into registration', async () => {
    const response = await fetch(`${baseUrl}/register/provider`, {
      method: 'POST',
      headers: { 'content-type': 'application/json' },
      body: JSON.stringify({
        name: 'Maria Silva',
        email: 'maria@example.test',
        phone: '+5598912345678',
        password: 'secure-password',
        vehicleType: 'moto',
        vehicleBrand: 'Honda',
        vehicleModel: 'CG 160 Fan',
        vehicleColor: 'Preto',
        vehicleYear: '2022',
        vehiclePlate: 'ABC1D23',
      }),
    });

    expect(response.status).toBe(201);
    expect(registerProviderMock.createProviderUser).toHaveBeenCalledWith(
      expect.objectContaining({
        vehicleType: 'moto',
        vehicleBrand: 'Honda',
        vehicleModel: 'CG 160 Fan',
        vehicleColor: 'Preto',
        vehicleYear: '2022',
        vehiclePlate: 'ABC1D23',
      }),
    );
  });

  it('rejects registration missing required fields without creating an account', async () => {
    const response = await fetch(`${baseUrl}/register/provider`, {
      method: 'POST',
      headers: { 'content-type': 'application/json' },
      body: JSON.stringify({
        name: 'Maria Silva',
        email: 'maria@example.test',
        password: 'secure-password',
      }),
    });

    expect(response.status).toBe(400);
    expect(registerProviderMock.createProviderUser).not.toHaveBeenCalled();
  });
});
