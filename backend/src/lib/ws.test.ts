import { beforeEach, describe, expect, it, vi } from 'vitest';
import type { Server } from 'http';

const mocks = vi.hoisted(() => ({
  connection: undefined as any,
  upgradeHandler: undefined as any,
  upgradeSocket: undefined as any,
  upgradeHandled: undefined as Promise<void> | undefined,
  user: vi.fn(), service: vi.fn(), verifyToken: vi.fn(),
}));
vi.mock('ws', () => ({
  WebSocket: { OPEN: 1 },
  WebSocketServer: class {
    on(event: string, callback: any) { if (event === 'connection') mocks.connection = callback; }
    handleUpgrade(_request: unknown, _socket: unknown, _head: unknown, callback: (ws: unknown) => void) {
      callback(mocks.upgradeSocket);
    }
    emit(event: string, ...args: unknown[]) {
      if (event === 'connection') mocks.upgradeHandled = mocks.connection(...args);
      return true;
    }
  },
}));
vi.mock('./prisma', () => ({ prisma: {
  user: { findUnique: mocks.user }, serviceRequest: { findUnique: mocks.service },
} }));
vi.mock('./auth', () => ({ verifyTokenAsync: mocks.verifyToken }));
vi.mock('./logger', () => ({ default: { info: vi.fn(), debug: vi.fn(), error: vi.fn() } }));

import { liveHub } from './ws';

beforeEach(() => {
  vi.clearAllMocks();
  const server = {
    on: (event: string, callback: unknown) => {
      if (event === 'upgrade') mocks.upgradeHandler = callback;
    },
  };
  liveHub.attach(server as unknown as Server);
  mocks.verifyToken.mockReturnValue({ userId: 'viewer', sessionVersion: 0 });
  mocks.user.mockResolvedValue({ active: true, role: 'CLIENT', sessionVersion: 0 });
});

async function connect(userId = 'viewer', serviceId = 'ride') {
  mocks.verifyToken.mockReturnValue({ userId, sessionVersion: 0 });
  const ws = { readyState: 1, on: vi.fn(), close: vi.fn(), send: vi.fn() };
  const query = serviceId ? `&serviceId=${serviceId}` : '';
  await mocks.connection(ws, { url: `/ws?token=test${query}`, headers: {} });
  return ws;
}

describe('autorização das salas de corrida', () => {
  it('recusa usuário alheio à corrida sem transmitir eventos', async () => {
    mocks.service.mockResolvedValue({ clientId: 'other', provider: { userId: 'driver' } });
    const ws = await connect();
    expect(ws.close).toHaveBeenCalledWith(1008, 'Acesso negado à corrida');
    liveHub.sendToService('ride', 'status', {});
    expect(ws.send).not.toHaveBeenCalled();
  });

  it.each([
    { clientId: 'viewer', provider: null },
    { clientId: 'other', provider: { userId: 'viewer' } },
  ])('permite participante da corrida', async (service) => {
    mocks.service.mockResolvedValue(service);
    const ws = await connect();
    expect(ws.close).not.toHaveBeenCalled();
    liveHub.sendToService('ride', 'status', {});
    expect(ws.send).toHaveBeenCalledOnce();
    ws.on.mock.calls.find(([event]) => event === 'close')?.[1](1000, Buffer.from(''));
  });

  it('recusa sala inexistente', async () => {
    mocks.service.mockResolvedValue(null);
    expect((await connect()).close).toHaveBeenCalledWith(1008, 'Acesso negado à corrida');
  });

  it('fecha conexão quando a consulta de autorização falha', async () => {
    mocks.service.mockRejectedValue(new Error('db offline'));
    expect((await connect()).close).toHaveBeenCalledWith(1011, 'Servico indisponivel');
  });

  it('sends a batch to each connected user without mixing offer payloads', async () => {
    const first = await connect('driver-1', '');
    const second = await connect('driver-2', '');

    liveHub.sendToUsers([
      { userId: 'driver-1', event: 'service:dispatch', data: { serviceId: 'ride', offerId: 'offer-1' } },
      { userId: 'driver-2', event: 'service:dispatch', data: { serviceId: 'ride', offerId: 'offer-2' } },
    ]);

    expect(first.send).toHaveBeenCalledWith(JSON.stringify({
      event: 'service:dispatch',
      data: { serviceId: 'ride', offerId: 'offer-1' },
    }));
    expect(second.send).toHaveBeenCalledWith(JSON.stringify({
      event: 'service:dispatch',
      data: { serviceId: 'ride', offerId: 'offer-2' },
    }));

    for (const ws of [first, second]) {
      ws.on.mock.calls.find(([event]) => event === 'close')?.[1](1000, Buffer.from(''));
    }
  });

  it('accepts the production dispatch path and delivers the offer to the driver', async () => {
    const ws = { readyState: 1, on: vi.fn(), close: vi.fn(), send: vi.fn() };
    mocks.verifyToken.mockReturnValue({ userId: 'driver-1', sessionVersion: 0 });
    mocks.user.mockResolvedValue({ active: true, role: 'PROVIDER', sessionVersion: 0 });
    mocks.upgradeSocket = ws;

    mocks.upgradeHandler(
      { url: '/ws/dispatch?token=test&channel=dispatch', headers: {} },
      {},
      Buffer.alloc(0),
    );
    await mocks.upgradeHandled;
    liveHub.sendToUsers([
      { userId: 'driver-1', event: 'service:dispatch', data: { serviceId: 'ride', offerId: 'offer-1' } },
    ]);

    expect(ws.close).not.toHaveBeenCalled();
    expect(ws.send).toHaveBeenCalledWith(JSON.stringify({
      event: 'service:dispatch',
      data: { serviceId: 'ride', offerId: 'offer-1' },
    }));
    ws.on.mock.calls.find(([event]) => event === 'close')?.[1](1000, Buffer.from(''));
  });

  it('rejects non-provider users from the dispatch channel', async () => {
    const ws = { readyState: 1, on: vi.fn(), close: vi.fn(), send: vi.fn() };

    await mocks.connection(ws, {
      url: '/ws/dispatch?token=test&channel=dispatch',
      headers: {},
    });

    expect(ws.close).toHaveBeenCalledWith(1008, 'Despacho reservado a motoristas');
  });
});
