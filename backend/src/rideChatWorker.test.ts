import { describe, expect, it, vi } from 'vitest';
import type { Ai, D1Database, R2Bucket } from '@cloudflare/workers-types';
import { handleRideChatRequest } from './rideChatWorker';

const serviceId = '33333333-3333-4333-8333-333333333333';
const clientId = 'client-user';
const driverUserId = 'driver-user';
const otherUserId = 'other-user';
const providerId = '11111111-1111-4111-8111-111111111111';

type TestOptions = {
  status?: string;
  clientId?: string;
  providerUserId?: string | null;
  media?: {
    id?: string;
    objectKey: string;
    contentType?: string;
    status: string;
  } | null;
  transcription?: string;
  transcriptionError?: Error;
  audioObject?: boolean;
  prohibitedTerms?: string[];
};

function createEnv(options: TestOptions = {}) {
  const statements: Array<{ sql: string; values: unknown[] }> = [];
  const database = {
    prepare(sql: string) {
      const statement = {
        values: [] as unknown[],
        bind(...values: unknown[]) {
          statement.values = values;
          return statement;
        },
        async first() {
          statements.push({ sql, values: statement.values });
          if (sql.includes('FROM "RideChatPresence"')) {
            return {
              userId: driverUserId,
              lastSeenAt: new Date().toISOString(),
              isOnline: 1,
              typingUntil: null,
            };
          }
          if (sql.includes('FROM "RideChatMedia"')) {
            return options.media
              ? {
                  id: options.media.id ?? '44444444-4444-4444-8444-444444444444',
                  objectKey: options.media.objectKey,
                  contentType: options.media.contentType ?? 'audio/webm',
                  status: options.media.status,
                }
              : null;
          }
          if (sql.includes('FROM "ServiceRequest" service')) {
            return {
              id: serviceId,
              clientId: options.clientId ?? clientId,
              providerId,
              providerUserId: options.providerUserId ?? driverUserId,
              status: options.status ?? 'IN_PROGRESS',
              clientName: 'Passageira',
              providerName: 'Motorista',
            };
          }
          return null;
        },
        async all() {
          statements.push({ sql, values: statement.values });
          if (sql.includes('"ProhibitedChatTerm"')) {
            return {
              results: (options.prohibitedTerms ?? []).map((normalizedTerm) => ({
                normalizedTerm,
              })),
            };
          }
          if (sql.includes('FROM "RideChatMessage"')) {
            return {
              results: [
                {
                  id: 'message-1',
                  body: 'Estou chegando',
                  kind: 'TEXT',
                  automatedEvent: null,
                  mediaId: null,
                  mediaContentType: null,
                  locationLat: null,
                  locationLng: null,
                  senderUserId: driverUserId,
                  senderName: 'Motorista',
                  createdAt: '2026-10-30T12:00:00.000Z',
                  readAt: '2026-10-30T12:01:00.000Z',
                },
              ],
            };
          }
          return { results: [] };
        },
        async run() {
          statements.push({ sql, values: statement.values });
          return { success: true, meta: { changes: 1 } };
        },
      };
      return statement;
    },
    async batch(items: Array<{ sql: string; values: unknown[] }>) {
      statements.push(...items);
      return items.map(() => ({ success: true, meta: { changes: 1 } }));
    },
  };
  const get = vi.fn(async () => options.audioObject
    ? { arrayBuffer: async () => new Uint8Array([1, 2, 3]).buffer }
    : null);
  const run = vi.fn(async () => {
    if (options.transcriptionError) throw options.transcriptionError;
    return { text: options.transcription ?? 'Estou chegando.' };
  });
  const put = vi.fn(async () => undefined);
  const head = vi.fn(async () => null);
  const remove = vi.fn(async () => undefined);
  return {
    DB: database as unknown as D1Database,
    ASSETS_BUCKET: {
      get,
      put,
      head,
      delete: remove,
    } as unknown as R2Bucket,
    AI: { run } as unknown as Ai,
    statements,
    get,
    run,
    put,
    head,
    remove,
  };
}

const respondJson = (body: unknown, status = 200) =>
  new Response(JSON.stringify(body), {
    status,
    headers: { 'Content-Type': 'application/json' },
  });

function request(
  path: string,
  method = 'GET',
  body?: Record<string, unknown>,
) {
  return new Request(`https://worker.test${path}`, {
    method,
    headers: body ? { 'Content-Type': 'application/json' } : undefined,
    body: body ? JSON.stringify(body) : undefined,
  });
}

describe('ride chat Worker routes', () => {
  it('rejects chat access before the driver accepts the ride', async () => {
    const env = createEnv({ status: 'OFFERED' });
    const response = await handleRideChatRequest(
      `/services/${serviceId}/chat/messages`,
      request(`/services/${serviceId}/chat/messages`),
      env,
      { id: clientId, role: 'CLIENT' },
      respondJson,
    );

    expect(response?.status).toBe(409);
    expect(env.statements).toHaveLength(1);
    expect(env.statements.some(({ sql }) => sql.includes('RideChatMessage'))).toBe(
      false,
    );
  });

  it('does not let another passenger read the ride chat', async () => {
    const env = createEnv();
    const response = await handleRideChatRequest(
      `/services/${serviceId}/chat/messages`,
      request(`/services/${serviceId}/chat/messages`),
      env,
      { id: otherUserId, role: 'CLIENT' },
      respondJson,
    );

    expect(response?.status).toBe(403);
    expect(env.statements.some(({ sql }) => sql.includes('RideChatMessage'))).toBe(
      false,
    );
  });

  it('loads messages and presence only for the passenger or assigned driver', async () => {
    const env = createEnv();
    const response = await handleRideChatRequest(
      `/services/${serviceId}/chat/messages`,
      request(`/services/${serviceId}/chat/messages`),
      env,
      { id: clientId, role: 'CLIENT' },
      respondJson,
    );

    expect(response?.status).toBe(200);
    expect(await response?.json()).toMatchObject({
      presence: { isOnline: true, isTyping: false },
      messages: [
        {
          id: 'message-1',
          body: 'Estou chegando',
          mine: false,
          readAt: '2026-10-30T12:01:00.000Z',
        },
      ],
    });
    expect(
      env.statements.some(({ sql }) =>
        sql.includes('UPDATE "RideChatMessage" SET "readAt"'),
      ),
    ).toBe(true);
  });

  it('lets the assigned driver read the ride chat', async () => {
    const env = createEnv();
    const response = await handleRideChatRequest(
      `/services/${serviceId}/chat/messages`,
      request(`/services/${serviceId}/chat/messages`),
      env,
      { id: driverUserId, role: 'PROVIDER' },
      respondJson,
    );

    expect(response?.status).toBe(200);
  });

  it('does not let a different driver read the ride chat', async () => {
    const env = createEnv({ providerUserId: otherUserId });
    const response = await handleRideChatRequest(
      `/services/${serviceId}/chat/messages`,
      request(`/services/${serviceId}/chat/messages`),
      env,
      { id: driverUserId, role: 'PROVIDER' },
      respondJson,
    );

    expect(response?.status).toBe(403);
    expect(env.statements.some(({ sql }) => sql.includes('RideChatMessage'))).toBe(
      false,
    );
  });

  it('stores accepted ride messages and publishes a ride-scoped event', async () => {
    const env = createEnv();
    const publish = vi.fn(async () => undefined);
    const notify = vi.fn(async () => true);
    const response = await handleRideChatRequest(
      `/services/${serviceId}/chat/messages`,
      request(`/services/${serviceId}/chat/messages`, 'POST', {
        kind: 'TEXT',
        body: 'Estou chegando',
      }),
      env,
      { id: driverUserId, role: 'PROVIDER' },
      respondJson,
      publish,
      notify,
    );

    expect(response?.status).toBe(201);
    expect(env.statements.some(({ sql, values }) =>
      sql.includes('INSERT INTO "RideChatMessage"')
      && values.includes(serviceId)
      && values.includes(driverUserId)
      && values.includes('Estou chegando'),
    )).toBe(true);
    expect(publish).toHaveBeenCalledWith(
      serviceId,
      'ride-chat:message',
      expect.objectContaining({ serviceId }),
    );
    expect(notify).toHaveBeenCalledWith(
      clientId,
      expect.objectContaining({
        type: 'RIDE_CHAT_MESSAGE',
        serviceId,
        extraData: expect.objectContaining({
          audience: 'CLIENT',
          screen: 'ride_chat',
        }),
      }),
    );
  });

  it('transcribes driver audio and keeps its audio attachment', async () => {
    const mediaId = '44444444-4444-4444-8444-444444444444';
    const env = createEnv({
      media: {
        id: mediaId,
        objectKey: `ride-chat/${serviceId}/${driverUserId}/${mediaId}`,
        contentType: 'audio/webm',
        status: 'READY',
      },
      audioObject: true,
      transcription: 'Estou chegando.',
    });
    const response = await handleRideChatRequest(
      `/services/${serviceId}/chat/messages`,
      request(`/services/${serviceId}/chat/messages`, 'POST', {
        kind: 'AUDIO',
        mediaId,
      }),
      env,
      { id: driverUserId, role: 'PROVIDER' },
      respondJson,
    );

    expect(response?.status).toBe(201);
    expect(await response?.json()).toMatchObject({
      body: 'Estou chegando.',
      kind: 'AUDIO',
      mediaId,
    });
    expect(env.get).toHaveBeenCalledWith(
      `ride-chat/${serviceId}/${driverUserId}/${mediaId}`,
    );
    expect(env.run).toHaveBeenCalledWith(
      '@cf/openai/whisper-large-v3-turbo',
      expect.objectContaining({
        task: 'transcribe',
        language: 'portuguese',
      }),
    );
    expect(env.statements.some(({ sql, values }) =>
      sql.includes('INSERT INTO "RideChatMessage"')
      && values.includes('Estou chegando.'),
    )).toBe(true);
  });

  it('keeps driver audio sendable and reports when transcription is unavailable', async () => {
    const mediaId = '44444444-4444-4444-8444-444444444444';
    const env = createEnv({
      media: {
        id: mediaId,
        objectKey: `ride-chat/${serviceId}/${driverUserId}/${mediaId}`,
        contentType: 'audio/webm',
        status: 'READY',
      },
      audioObject: true,
      transcriptionError: new Error('Workers AI unavailable'),
    });
    const response = await handleRideChatRequest(
      `/services/${serviceId}/chat/messages`,
      request(`/services/${serviceId}/chat/messages`, 'POST', {
        kind: 'AUDIO',
        mediaId,
      }),
      env,
      { id: driverUserId, role: 'PROVIDER' },
      respondJson,
    );

    expect(response?.status).toBe(201);
    expect(await response?.json()).toMatchObject({
      body: 'Não foi possível transcrever este áudio.',
      kind: 'AUDIO',
      mediaId,
    });
  });

  it('blocks prohibited ride-chat text before storing or publishing it', async () => {
    const env = createEnv({ prohibitedTerms: ['badword'] });
    const publish = vi.fn(async () => undefined);
    const response = await handleRideChatRequest(
      `/services/${serviceId}/chat/messages`,
      request(`/services/${serviceId}/chat/messages`, 'POST', {
        kind: 'TEXT',
        body: 'Você é B.A.D-W0RD!',
      }),
      env,
      { id: driverUserId, role: 'PROVIDER' },
      respondJson,
      publish,
    );

    expect(response?.status).toBe(422);
    expect(await response?.json()).toMatchObject({
      code: 'CHAT_CONTENT_BLOCKED',
    });
    expect(env.statements.some(({ sql }) => sql.includes('INSERT INTO "RideChatMessage"'))).toBe(false);
    expect(publish).not.toHaveBeenCalled();
  });

  it('accepts a prepared document attachment without weakening media ownership checks', async () => {
    const mediaId = '44444444-4444-4444-8444-444444444444';
    const env = createEnv({
      media: {
        id: mediaId,
        objectKey: `ride-chat/${serviceId}/${clientId}/${mediaId}`,
        contentType: 'application/pdf',
        status: 'READY',
      },
    });
    const response = await handleRideChatRequest(
      `/services/${serviceId}/chat/messages`,
      request(`/services/${serviceId}/chat/messages`, 'POST', {
        kind: 'DOCUMENT',
        mediaId,
      }),
      env,
      { id: clientId, role: 'CLIENT' },
      respondJson,
    );

    expect(response?.status).toBe(201);
    expect(env.statements.some(({ sql, values }) =>
      sql.includes('INSERT INTO "RideChatMessage"')
      && values.includes('DOCUMENT')
      && values.includes(mediaId),
    )).toBe(true);
  });

  it('rejects reads and writes after the ride ends while retaining stored rows', async () => {
    const env = createEnv({ status: 'COMPLETED' });
    const response = await handleRideChatRequest(
      `/services/${serviceId}/chat/messages`,
      request(`/services/${serviceId}/chat/messages`, 'POST', {
        kind: 'TEXT',
        body: 'Oi',
      }),
      env,
      { id: clientId, role: 'CLIENT' },
      respondJson,
    );

    expect(response?.status).toBe(409);
    expect(env.statements.some(({ sql }) => sql.includes('INSERT INTO'))).toBe(
      false,
    );
  });

  it('records ride-scoped online and typing presence', async () => {
    const env = createEnv();
    const publish = vi.fn(async () => undefined);
    const response = await handleRideChatRequest(
      `/services/${serviceId}/chat/presence`,
      request(`/services/${serviceId}/chat/presence`, 'POST', {
        online: true,
        isTyping: true,
      }),
      env,
      { id: clientId, role: 'CLIENT' },
      respondJson,
      publish,
    );

    expect(response?.status).toBe(200);
    expect(env.statements.some(({ sql, values }) =>
      sql.includes('INSERT INTO "RideChatPresence"')
      && values.includes(serviceId)
      && values.includes(clientId),
    )).toBe(true);
    expect(publish).toHaveBeenCalledWith(
      serviceId,
      'ride-chat:presence',
      expect.objectContaining({ userId: clientId, online: true, isTyping: true }),
    );
  });

  it('allows an uploader to clean up an unused file after the ride ends', async () => {
    const mediaId = '44444444-4444-4444-8444-444444444444';
    const env = createEnv({
      status: 'COMPLETED',
      media: { objectKey: `ride-chat/${serviceId}/${clientId}/${mediaId}`, status: 'READY' },
    });
    const response = await handleRideChatRequest(
      `/services/${serviceId}/chat/media/${mediaId}`,
      request(`/services/${serviceId}/chat/media/${mediaId}`, 'DELETE'),
      env,
      { id: clientId, role: 'CLIENT' },
      respondJson,
    );

    expect(response?.status).toBe(204);
    expect(env.remove).toHaveBeenCalledWith(
      `ride-chat/${serviceId}/${clientId}/${mediaId}`,
    );
    expect(
      env.statements.some(({ sql }) => sql.includes('FROM "ServiceRequest" service')),
    ).toBe(false);
  });
});
