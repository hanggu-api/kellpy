import { describe, expect, it, vi } from 'vitest';
import type { D1Database } from '@cloudflare/workers-types';
import { handleDriverNetworkRequest } from './driverNetworkWorker';

const providerId = '11111111-1111-4111-8111-111111111111';
const recipientId = '22222222-2222-4222-8222-222222222222';
const publicDriverRow = {
  id: recipientId,
  name: 'Motorista',
  avatarUrl: null,
  bio: null,
  vehicleType: 'carro',
  vehicleBrand: 'Volkswagen',
  vehicleModel: 'Polo',
  vehicleYear: '2022',
  ratingAvg: 4.8,
  ratingCount: 12,
  completedTrips: 23,
  passengerCount: 8,
  registeredAt: '2024-01-02T03:04:05.000Z',
  operatingCity: 'Imperatriz',
};

function createDatabase(
  profile: Record<string, unknown> | null = null,
  conversationId: string | null = null,
  prohibitedTerms: string[] = [],
  conversationMessages: Record<string, unknown>[] = [],
) {
  const statements: Array<{ sql: string; values: unknown[] }> = [];
  const database = {
    prepare(sql: string) {
      const statement = {
        sql,
        values: [] as unknown[],
        bind(...values: unknown[]) {
          statement.values = values;
          return statement;
        },
        async first() {
          statements.push({ sql, values: statement.values });
          if (sql.includes('SELECT p."id",p."bio"')) return profile;
          if (sql.includes('u."createdAt" AS "registeredAt"')) {
            return publicDriverRow;
          }
          if (sql.includes('FROM "DriverNetworkMedia"')) {
            return {id: '44444444-4444-4444-8444-444444444444'};
          }
          if (conversationId && sql.includes('FROM "DriverConversation" c')) {
            return { id: conversationId };
          }
          if (sql.includes('FROM "Provider" WHERE "userId"')) {
            return { id: providerId, userId: 'requester-user' };
          }
          if (sql.includes('FROM "Provider" p') && sql.includes('vehicleVerificationStatus')) {
            return { id: recipientId, userId: 'recipient-user' };
          }
          return null;
        },
        async all() {
          statements.push({ sql, values: statement.values });
          if (sql.includes('FROM "DriverMessage" message')) {
            return { results: conversationMessages };
          }
          if (sql.includes('u."createdAt" AS "registeredAt"')) {
            return { results: [publicDriverRow] };
          }
          if (sql.includes('FROM "DriverNetworkConnection" c')) {
            return {
              results: [{
                id: 'connection-1',
                status: 'PENDING',
                createdAt: '2024-02-01T00:00:00.000Z',
                requestedByProviderId: 'another-provider',
                counterpartId: recipientId,
              }],
            };
          }
          if (sql.includes('"ProhibitedChatTerm"')) {
            return { results: prohibitedTerms.map((normalizedTerm) => ({ normalizedTerm })) };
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
    async batch(items: Array<{sql: string; values: unknown[]}>) {
      statements.push(
        ...items.map((item) => ({
          sql: item.sql ?? '',
          values: item.values ?? [],
        })),
      );
      return items.map((item) => ({
        success: true,
        meta: {changes: 1},
        results: item.sql.includes('FROM "DriverMessage" message')
          ? conversationMessages
          : [],
      }));
    },
  };
  return { DB: database as unknown as D1Database, statements };
}

const respondJson = (body: unknown, status = 200) =>
  new Response(JSON.stringify(body), {
    status,
    headers: { 'Content-Type': 'application/json' },
  });

describe('driver network Worker routes', () => {
  it('does not expose a social-profile endpoint', async () => {
    const env = createDatabase({
      id: providerId,
      name: 'Motorista',
      passengerFavoriteCount: 7,
    });
    const response = await handleDriverNetworkRequest(
      '/driver-network/profile',
      new Request('https://worker.test/driver-network/profile'),
      env,
      { id: 'requester-user', role: 'PROVIDER' },
      respondJson,
      vi.fn(),
    );

    expect(response).toBeNull();
    expect(env.statements).toHaveLength(0);
  });

  it('rejects a search query that is too short before querying D1', async () => {
    const env = createDatabase();
    const response = await handleDriverNetworkRequest(
      '/driver-network/drivers/search',
      new Request('https://worker.test/driver-network/drivers/search?q=a'),
      env,
      { id: 'client-user', role: 'CLIENT' },
      respondJson,
      vi.fn(),
    );

    expect(response?.status).toBe(400);
    expect(env.statements).toHaveLength(0);
  });

  it('returns activity metrics with driver search results', async () => {
    const env = createDatabase();
    const response = await handleDriverNetworkRequest(
      '/driver-network/drivers/search',
      new Request('https://worker.test/driver-network/drivers/search?q=Motorista'),
      env,
      { id: 'client-user', role: 'CLIENT' },
      respondJson,
      vi.fn(),
    );

    expect(response?.status).toBe(200);
    expect(await response?.json()).toMatchObject([{
      completedTrips: 23,
      passengerCount: 8,
      registeredAt: publicDriverRow.registeredAt,
      operatingCity: 'Imperatriz',
      vehicleBrand: 'Volkswagen',
      vehicleModel: 'Polo',
      vehicleYear: '2022',
    }]);
    expect(env.statements[0]?.sql).toContain('COUNT(DISTINCT trip."clientId")');
    expect(env.statements[0]?.sql).toContain('AS "operatingCity"');
    expect(env.statements[0]?.sql).toContain('p."vehicleBrand"');
    expect(env.statements[0]?.sql).toContain('p."vehicleYear"');
  });

  it('returns activity metrics for incoming driver invitations', async () => {
    const env = createDatabase();
    const response = await handleDriverNetworkRequest(
      '/driver-network/connections',
      new Request('https://worker.test/driver-network/connections'),
      env,
      { id: 'requester-user', role: 'PROVIDER' },
      respondJson,
      vi.fn(),
    );

    expect(response?.status).toBe(200);
    expect(await response?.json()).toMatchObject({
      incoming: [{
        counterpart: {
          completedTrips: 23,
          passengerCount: 8,
          registeredAt: publicDriverRow.registeredAt,
          operatingCity: 'Imperatriz',
        },
      }],
    });
  });

  it('creates a pending connection and notifies the invited provider', async () => {
    const env = createDatabase();
    const notify = vi.fn(async () => undefined);
    const response = await handleDriverNetworkRequest(
      '/driver-network/connections',
      new Request('https://worker.test/driver-network/connections', {
        method: 'POST',
        headers: { 'Content-Type': 'application/json' },
        body: JSON.stringify({ providerId: recipientId }),
      }),
      env,
      { id: 'requester-user', role: 'PROVIDER' },
      respondJson,
      notify,
    );

    expect(response?.status).toBe(201);
    expect(await response?.json()).toMatchObject({ status: 'PENDING' });
    expect(env.statements.some(({ sql, values }) =>
      sql.includes('INSERT INTO "DriverNetworkConnection"')
      && values[1] === providerId
      && values[2] === recipientId,
    )).toBe(true);
    expect(notify).toHaveBeenCalledWith('recipient-user', expect.objectContaining({
      type: 'DRIVER_NETWORK_INVITATION',
    }));
  });

  it('keeps community conversations exclusive to provider accounts', async () => {
    const env = createDatabase();
    const response = await handleDriverNetworkRequest(
      '/driver-network/conversations',
      new Request('https://worker.test/driver-network/conversations'),
      env,
      { id: 'client-user', role: 'CLIENT' },
      respondJson,
      vi.fn(),
    );

    expect(response?.status).toBe(403);
    expect(env.statements).toHaveLength(0);
  });

  it('updates network presence only for the authenticated driver', async () => {
    const env = createDatabase();
    const response = await handleDriverNetworkRequest(
      '/driver-network/presence',
      new Request('https://worker.test/driver-network/presence', {
        method: 'POST',
        headers: { 'Content-Type': 'application/json' },
        body: JSON.stringify({ online: true }),
      }),
      env,
      { id: 'requester-user', role: 'PROVIDER' },
      respondJson,
      vi.fn(),
    );

    expect(response?.status).toBe(200);
    expect(await response?.json()).toMatchObject({ online: true });
    expect(env.statements.some(({ sql, values }) =>
      sql.includes('INSERT INTO "DriverNetworkPresence"')
      && values[0] === providerId
      && values[2] === 1,
    )).toBe(true);
  });

  it('accepts a typing heartbeat only for a conversation the driver belongs to', async () => {
    const conversationId = '33333333-3333-4333-8333-333333333333';
    const env = createDatabase(null, conversationId);
    const response = await handleDriverNetworkRequest(
      '/driver-network/presence',
      new Request('https://worker.test/driver-network/presence', {
        method: 'POST',
        headers: { 'Content-Type': 'application/json' },
        body: JSON.stringify({
          online: true,
          isTyping: true,
          typingTargetId: conversationId,
        }),
      }),
      env,
      { id: 'requester-user', role: 'PROVIDER' },
      respondJson,
      vi.fn(),
    );

    expect(response?.status).toBe(200);
    expect(await response?.json()).toMatchObject({
      online: true,
      typingUntil: expect.any(String),
    });
    expect(env.statements.some(({ sql, values }) =>
      sql.includes('INSERT INTO "DriverNetworkPresence"')
      && values[3] === conversationId
      && typeof values[4] === 'string',
    )).toBe(true);
  });

  it('accepts a prepared document in a direct conversation', async () => {
    const conversationId = '33333333-3333-4333-8333-333333333333';
    const env = createDatabase(null, conversationId);
    const response = await handleDriverNetworkRequest(
      `/driver-network/conversations/${conversationId}/messages`,
      new Request(
        `https://worker.test/driver-network/conversations/${conversationId}/messages`,
        {
          method: 'POST',
          headers: {'Content-Type': 'application/json'},
          body: JSON.stringify({
            kind: 'DOCUMENT',
            mediaId: '44444444-4444-4444-8444-444444444444',
          }),
        },
      ),
      env,
      {id: 'requester-user', role: 'PROVIDER'},
      respondJson,
      vi.fn(),
    );

    expect(response?.status).toBe(201);
    expect(env.statements.some(({sql, values}) =>
      sql.includes('INSERT INTO "DriverMessage"') && values.includes('DOCUMENT'),
    )).toBe(true);
  });

  it('binds presence and unread metadata in the direct conversation list', async () => {
    const env = createDatabase();
    const response = await handleDriverNetworkRequest(
      '/driver-network/conversations',
      new Request('https://worker.test/driver-network/conversations'),
      env,
      { id: 'requester-user', role: 'PROVIDER' },
      respondJson,
      vi.fn(),
    );

    expect(response?.status).toBe(200);
    expect(await response?.json()).toEqual({ conversations: [] });
    const listQuery = env.statements.find(({ sql }) =>
      sql.includes('AS "unreadCount"'),
    );
    expect(listQuery?.sql.match(/\?/g)).toHaveLength(7);
    expect(listQuery?.values).toHaveLength(7);
  });

  it('returns unread direct messages before marking them read', async () => {
    const conversationId = '33333333-3333-4333-8333-333333333333';
    const env = createDatabase(null, conversationId, [], [{
      id: 'unread-message',
      body: 'Nova mensagem',
      kind: 'TEXT',
      senderProviderId: 'other-provider',
      createdAt: '2026-12-07T10:00:00.000Z',
      readAt: null,
    }]);
    const response = await handleDriverNetworkRequest(
      `/driver-network/conversations/${conversationId}/messages`,
      new Request(
        `https://worker.test/driver-network/conversations/${conversationId}/messages`,
      ),
      env,
      {id: 'requester-user', role: 'PROVIDER'},
      respondJson,
      vi.fn(),
    );

    expect(response?.status).toBe(200);
    expect(await response?.json()).toMatchObject({
      messages: [
        {
          id: 'unread-message',
          body: 'Nova mensagem',
          readAt: null,
          mine: false,
        },
      ],
    });
    const messageQueryIndex = env.statements.findIndex(({sql}) =>
      sql.includes('FROM "DriverMessage" message'),
    );
    const markReadIndex = env.statements.findIndex(({sql}) =>
      sql.includes('UPDATE "DriverMessage" SET "readAt"'),
    );
    expect(messageQueryIndex).toBeLessThan(markReadIndex);
  });

  it('rejects invalid presence payloads before database access', async () => {
    const env = createDatabase();
    const response = await handleDriverNetworkRequest(
      '/driver-network/presence',
      new Request('https://worker.test/driver-network/presence', {
        method: 'POST',
        headers: { 'Content-Type': 'application/json' },
        body: JSON.stringify({ online: 'yes' }),
      }),
      env,
      { id: 'requester-user', role: 'PROVIDER' },
      respondJson,
      vi.fn(),
    );

    expect(response?.status).toBe(400);
    expect(env.statements).toHaveLength(0);
  });

  it('rejects messages over the supported length before accessing conversation data', async () => {
    const env = createDatabase();
    const response = await handleDriverNetworkRequest(
      '/driver-network/conversations/33333333-3333-4333-8333-333333333333/messages',
      new Request('https://worker.test/driver-network/conversations/message-id/messages', {
        method: 'POST',
        headers: { 'Content-Type': 'application/json' },
        body: JSON.stringify({ body: 'x'.repeat(2001) }),
      }),
      env,
      { id: 'requester-user', role: 'PROVIDER' },
      respondJson,
      vi.fn(),
    );

    expect(response?.status).toBe(400);
    expect(env.statements).toHaveLength(0);
  });

  it('blocks prohibited text before storing or notifying a conversation message', async () => {
    const conversationId = '33333333-3333-4333-8333-333333333333';
    const env = createDatabase(null, conversationId, ['badword']);
    const notify = vi.fn(async () => undefined);
    const response = await handleDriverNetworkRequest(
      `/driver-network/conversations/${conversationId}/messages`,
      new Request(`https://worker.test/driver-network/conversations/${conversationId}/messages`, {
        method: 'POST',
        headers: { 'Content-Type': 'application/json' },
        body: JSON.stringify({ body: 'Você é B.A.D-W0RD!' }),
      }),
      env,
      { id: 'requester-user', role: 'PROVIDER' },
      respondJson,
      notify,
    );

    expect(response?.status).toBe(422);
    expect(await response?.json()).toMatchObject({
      code: 'CHAT_CONTENT_BLOCKED',
    });
    expect(env.statements.some(({ sql }) => sql.includes('INSERT INTO "DriverMessage"'))).toBe(false);
    expect(notify).not.toHaveBeenCalled();
  });
});
