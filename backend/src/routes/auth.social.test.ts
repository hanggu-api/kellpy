import { afterAll, beforeAll, describe, expect, it } from 'vitest';
import express from 'express';
import type { AddressInfo } from 'node:net';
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

describe('social authentication', () => {
  it.each([
    { provider: 'google', payload: { googleId: 'unverified-id', email: 'victim@example.com' } },
    { provider: 'apple', payload: { appleId: 'unverified-id', email: 'victim@example.com' } },
  ])('does not issue a token for unverified $provider claims', async ({ provider, payload }) => {
    const response = await fetch(`${baseUrl}/${provider}`, {
      method: 'POST',
      headers: { 'content-type': 'application/json' },
      body: JSON.stringify(payload),
    });

    expect(response.status).toBe(501);
    expect(await response.json()).not.toHaveProperty('token');
  });
});