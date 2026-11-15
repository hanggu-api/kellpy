import type { AddressInfo } from 'node:net';
import { afterAll, beforeAll, describe, expect, it } from 'vitest';
import app from './app';
import { config } from './lib/config';

describe('payment route registration', () => {
  let server: ReturnType<typeof app.listen>;
  let baseUrl: string;
  const originalRidePointOnly = config.ridePointOnly;

  beforeAll(async () => {
    config.ridePointOnly = true;
    server = app.listen(0, '127.0.0.1');
    await new Promise<void>((resolve) => server.once('listening', resolve));
    baseUrl = `http://127.0.0.1:${(server.address() as AddressInfo).port}`;
  });

  afterAll(async () => {
    config.ridePointOnly = originalRidePointOnly;
    server.closeAllConnections();
    await new Promise<void>((resolve, reject) => {
      server.close((error) => (error ? reject(error) : resolve()));
    });
  });

  it('does not let the retired payment guard intercept Mercado Pago card routes', async () => {
    const response = await fetch(
      `${baseUrl}/api/v1/payments/mercadopago-card/availability`,
    );

    expect(response.status).toBe(401);
    expect(await response.json()).toMatchObject({
      error: 'Token não informado',
    });
  });
});
