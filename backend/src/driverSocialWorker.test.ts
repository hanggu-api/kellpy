import { describe, expect, it, vi } from 'vitest';
import type { D1Database, R2Bucket } from '@cloudflare/workers-types';
import { handleDriverSocialRequest } from './driverSocialWorker';

const providerId = '11111111-1111-4111-8111-111111111111';

function createDatabase(responses: unknown[] = [], prohibitedTerms: string[] = []) {
  const statements: Array<{ sql: string; values: unknown[] }> = [];
  let responseIndex = 0;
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
          return responses[responseIndex++] ?? null;
        },
        async all() {
          statements.push({ sql, values: statement.values });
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
    async batch(items: Array<{ sql: string; values: unknown[] }>) {
      statements.push(...items);
      return items.map(() => ({ success: true, meta: { changes: 1 } }));
    },
  };
  return { DB: database as unknown as D1Database, statements };
}

const createEnv = (responses: unknown[] = [], prohibitedTerms: string[] = []) => {
  const env = createDatabase(responses, prohibitedTerms);
  const get = vi.fn(async () => null);
  const put = vi.fn(async () => undefined);
  const head = vi.fn(async () => null);
  const remove = vi.fn(async () => undefined);
  return {
    ...env,
    ASSETS_BUCKET: { get, put, head, delete: remove } as unknown as R2Bucket,
    get,
    put,
    head,
    remove,
  };
};

const json = (body: unknown, status = 200) =>
  new Response(JSON.stringify(body), { status, headers: { 'Content-Type': 'application/json' } });

const approvedProvider = { id: providerId, userId: 'driver-user' };

describe('driver social Worker routes', () => {
  it('rejects clients before querying social data', async () => {
    const env = createEnv();
    const response = await handleDriverSocialRequest(
      '/driver-network/feed',
      new Request('https://worker.test/driver-network/feed'),
      env,
      { id: 'client-user', role: 'CLIENT' },
      json,
    );

    expect(response?.status).toBe(403);
    expect(env.statements).toHaveLength(0);
  });

  it('rejects an empty post before writing to D1', async () => {
    const env = createEnv([approvedProvider]);
    const response = await handleDriverSocialRequest(
      '/driver-network/feed',
      new Request('https://worker.test/driver-network/feed', {
        method: 'POST',
        headers: { 'Content-Type': 'application/json' },
        body: JSON.stringify({ text: '  ', photoIds: [] }),
      }),
      env,
      { id: 'driver-user', role: 'PROVIDER' },
      json,
    );

    expect(response?.status).toBe(400);
    expect(env.statements.some(({ sql }) => sql.includes('INSERT INTO "DriverPost"'))).toBe(false);
  });

  it('rejects a private-group invitation response that belongs to another driver', async () => {
    const env = createEnv([approvedProvider, null]);
    const response = await handleDriverSocialRequest(
      `/driver-network/groups/${providerId}/invites/${providerId}/respond`,
      new Request(`https://worker.test/driver-network/groups/${providerId}/invites/${providerId}/respond`, {
        method: 'POST',
        headers: { 'Content-Type': 'application/json' },
        body: JSON.stringify({ accept: true }),
      }),
      env,
      { id: 'driver-user', role: 'PROVIDER' },
      json,
    );

    expect(response?.status).toBe(404);
    expect(env.statements.some(({ sql }) => sql.includes('INSERT INTO "DriverGroupMember"'))).toBe(false);
  });

  it('does not expose media that is not attached to an authorized post or chat', async () => {
    const env = createEnv([approvedProvider, null]);
    const response = await handleDriverSocialRequest(
      `/driver-network/media/${providerId}`,
      new Request(`https://worker.test/driver-network/media/${providerId}`),
      env,
      { id: 'driver-user', role: 'PROVIDER' },
      json,
    );

    expect(response?.status).toBe(404);
    expect(env.get).not.toHaveBeenCalled();
  });

  it('lets the uploader discard an uploaded file that was not attached', async () => {
    const env = createEnv([approvedProvider, { objectKey: 'driver-network/orphan', status: 'READY' }]);
    const response = await handleDriverSocialRequest(
      `/driver-network/media/${providerId}`,
      new Request(`https://worker.test/driver-network/media/${providerId}`, { method: 'DELETE' }),
      env,
      { id: 'driver-user', role: 'PROVIDER' },
      json,
    );

    expect(response?.status).toBe(204);
    expect(env.remove).toHaveBeenCalledWith('driver-network/orphan');
    expect(env.statements.some(({ sql }) => sql.includes('DELETE FROM "DriverNetworkMedia"'))).toBe(true);
  });

  it('rejects group message reads for drivers who are not members', async () => {
    const env = createEnv([approvedProvider, null]);
    const response = await handleDriverSocialRequest(
      `/driver-network/groups/${providerId}/messages`,
      new Request(`https://worker.test/driver-network/groups/${providerId}/messages`),
      env,
      { id: 'driver-user', role: 'PROVIDER' },
      json,
    );

    expect(response?.status).toBe(403);
    expect(env.statements.some(({ sql }) => sql.includes('FROM "DriverGroupMessage"'))).toBe(false);
  });

  it('lets an approved driver join an open group', async () => {
    const env = createEnv([approvedProvider, { id: providerId, isPrivate: 0 }]);
    const response = await handleDriverSocialRequest(
      `/driver-network/groups/${providerId}/join`,
      new Request(`https://worker.test/driver-network/groups/${providerId}/join`, {
        method: 'POST',
      }),
      env,
      { id: 'driver-user', role: 'PROVIDER' },
      json,
    );

    expect(response?.status).toBe(200);
    expect(await response?.json()).toMatchObject({ groupId: providerId, joined: true });
    expect(env.statements.some(({ sql }) => sql.includes('INSERT INTO "DriverGroupMember"'))).toBe(true);
  });

  it('accepts a bounded video upload reservation for iPhone camera media', async () => {
    const env = createEnv([approvedProvider]);
    const response = await handleDriverSocialRequest(
      '/driver-network/media',
      new Request('https://worker.test/driver-network/media', {
        method: 'POST',
        headers: { 'Content-Type': 'application/json' },
        body: JSON.stringify({
          mediaType: 'VIDEO',
          contentType: 'video/quicktime',
          sizeBytes: 1024,
        }),
      }),
      env,
      { id: 'driver-user', role: 'PROVIDER' },
      json,
    );

    expect(response?.status).toBe(201);
    expect(env.statements.some(({ sql, values }) =>
      sql.includes('INSERT INTO "DriverNetworkMedia"')
      && values.includes('video/quicktime'),
    )).toBe(true);
  });

  it('stores a requested location only as a group message for its members', async () => {
    const env = createEnv([approvedProvider, { role: 'MEMBER' }]);
    const response = await handleDriverSocialRequest(
      `/driver-network/groups/${providerId}/messages`,
      new Request(`https://worker.test/driver-network/groups/${providerId}/messages`, {
        method: 'POST',
        headers: { 'Content-Type': 'application/json' },
        body: JSON.stringify({
          kind: 'LOCATION',
          locationLat: -5.526,
          locationLng: -47.479,
        }),
      }),
      env,
      { id: 'driver-user', role: 'PROVIDER' },
      json,
    );

    expect(response?.status).toBe(201);
    expect(env.statements.some(({ sql, values }) =>
      sql.includes('INSERT INTO "DriverGroupMessage"')
      && values.includes(-5.526)
      && values.includes(-47.479),
    )).toBe(true);
  });

  it('blocks prohibited group text before storing it', async () => {
    const env = createEnv([approvedProvider, { role: 'MEMBER' }], ['badword']);
    const response = await handleDriverSocialRequest(
      `/driver-network/groups/${providerId}/messages`,
      new Request(`https://worker.test/driver-network/groups/${providerId}/messages`, {
        method: 'POST',
        headers: { 'Content-Type': 'application/json' },
        body: JSON.stringify({ kind: 'TEXT', body: 'Você é B.A.D-W0RD!' }),
      }),
      env,
      { id: 'driver-user', role: 'PROVIDER' },
      json,
    );

    expect(response?.status).toBe(422);
    expect(await response?.json()).toMatchObject({
      code: 'CHAT_CONTENT_BLOCKED',
    });
    expect(env.statements.some(({ sql }) => sql.includes('INSERT INTO "DriverGroupMessage"'))).toBe(false);
  });
});
