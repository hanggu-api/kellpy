import { beforeEach, describe, expect, it, vi } from 'vitest';

vi.mock('firebase-admin', () => ({
  default: {
    apps: [] as unknown[],
    initializeApp: vi.fn(),
    credential: {
      cert: vi.fn(() => ({})),
      applicationDefault: vi.fn(() => ({})),
    },
    messaging: vi.fn(),
  },
}));

vi.mock('./prisma', () => ({
  prisma: { user: { updateMany: vi.fn(), findUnique: vi.fn() } },
}));

vi.mock('./logger', () => ({
  default: { info: vi.fn(), warn: vi.fn(), error: vi.fn(), debug: vi.fn() },
}));

import admin from 'firebase-admin';
import { prisma } from './prisma';

// initAdminOnce() e memoizado por modulo: cada teste reimporta o modulo
// com vi.resetModules() para isolar o estado de inicializacao.
async function loadFcm() {
  vi.resetModules();
  return await import('./fcm');
}

function mockMessagingSend(impl?: (...args: unknown[]) => unknown) {
  const send = vi.fn(impl ?? (async () => 'mock-message-id'));
  (admin.messaging as unknown as ReturnType<typeof vi.fn>).mockReturnValue({ send });
  return send;
}

describe('sendPushNotification (FCM HTTP v1)', () => {
  beforeEach(() => {
    vi.clearAllMocks();
    delete process.env.FIREBASE_SERVICE_ACCOUNT_JSON;
    delete process.env.FIREBASE_SERVICE_ACCOUNT_PATH;
    delete process.env.GOOGLE_APPLICATION_CREDENTIALS;
  });

  it('retorna false (sem fingir sucesso) quando sem credencial', async () => {
    const send = mockMessagingSend();
    const { sendPushNotification } = await loadFcm();
    const ok = await sendPushNotification('e'.repeat(150), { title: 'T', body: 'B' });
    expect(ok).toBe(false);
    expect(send).not.toHaveBeenCalled();
  });

  it('rejeita token vazio/invalido sem chamar o FCM', async () => {
    process.env.FIREBASE_SERVICE_ACCOUNT_JSON = JSON.stringify({ project_id: 'x' });
    const send = mockMessagingSend();
    const { sendPushNotification } = await loadFcm();
    expect(await sendPushNotification('', { title: 'T', body: 'B' })).toBe(false);
    expect(await sendPushNotification('abc', { title: 'T', body: 'B' })).toBe(false);
    expect(send).not.toHaveBeenCalled();
  });

  it('rejeita payload sem titulo/corpo', async () => {
    process.env.FIREBASE_SERVICE_ACCOUNT_JSON = JSON.stringify({ project_id: 'x' });
    const send = mockMessagingSend();
    const { sendPushNotification } = await loadFcm();
    expect(await sendPushNotification('e'.repeat(150), { title: '', body: 'B' })).toBe(false);
    expect(await sendPushNotification('e'.repeat(150), { title: 'T', body: '  ' })).toBe(false);
    expect(send).not.toHaveBeenCalled();
  });

  it('envia via admin.messaging().send e retorna true', async () => {
    process.env.FIREBASE_SERVICE_ACCOUNT_JSON = JSON.stringify({ project_id: 'x' });
    const send = mockMessagingSend();
    const { sendPushNotification } = await loadFcm();
    const ok = await sendPushNotification('e'.repeat(150), {
      title: 'Nova corrida',
      body: 'Toque para ver',
      data: { serviceId: 'abc' },
    });
    expect(ok).toBe(true);
    expect(send).toHaveBeenCalledOnce();
    const msg = send.mock.calls[0][0] as Record<string, unknown>;
    expect(msg).toMatchObject({ token: 'e'.repeat(150) });
  });

  it('limpa token invalido do banco ao receber not-registered', async () => {
    process.env.FIREBASE_SERVICE_ACCOUNT_JSON = JSON.stringify({ project_id: 'x' });
    const send = mockMessagingSend(async () => {
      throw Object.assign(new Error('Requested entity was not found.'), {
        code: 'messaging/registration-token-not-registered',
      });
    });
    const { sendPushNotification } = await loadFcm();
    const ok = await sendPushNotification('e'.repeat(150), { title: 'T', body: 'B' });
    expect(ok).toBe(false);
    expect(send).toHaveBeenCalledOnce();
    expect(prisma.user.updateMany).toHaveBeenCalledWith({
      where: { fcmToken: 'e'.repeat(150) },
      data: { fcmToken: null },
    });
  });
});

