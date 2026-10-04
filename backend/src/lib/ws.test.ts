import { beforeEach, describe, expect, it, vi } from 'vitest';
import type { Server } from 'http';

const mocks = vi.hoisted(() => ({
  connection: undefined as any,
  user: vi.fn(), service: vi.fn(), verifyToken: vi.fn(),
}));
vi.mock('ws', () => ({
  WebSocket: { OPEN: 1 },
  WebSocketServer: class {
    on(event: string, callback: any) { if (event === 'connection') mocks.connection = callback; }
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
  liveHub.attach({} as Server);
  mocks.verifyToken.mockReturnValue({ userId: 'viewer', sessionVersion: 0 });
  mocks.user.mockResolvedValue({ active: true, role: 'CLIENT', sessionVersion: 0 });
});

async function connect() {
  const ws = { readyState: 1, on: vi.fn(), close: vi.fn(), send: vi.fn() };
  await mocks.connection(ws, { url: '/ws?token=test&serviceId=ride', headers: {} });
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
});
