import { describe, expect, it, vi } from 'vitest';
import type { D1Database, R2Bucket } from '@cloudflare/workers-types';
import { handleDriverSocialRequest } from './driverSocialWorker';

const providerId = '11111111-1111-4111-8111-111111111111';

function createDatabase(
  responses: unknown[] = [],
  prohibitedTerms: string[] = [],
  allResponses: unknown[] = [],
) {
  const statements: Array<{ sql: string; values: unknown[] }> = [];
  let responseIndex = 0;
  let allResponseIndex = 0;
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
          return responses[responseIndex++] ?? null;
        },
        async all() {
          statements.push({ sql, values: statement.values });
          if (sql.includes('"ProhibitedChatTerm"')) {
            return { results: prohibitedTerms.map((normalizedTerm) => ({ normalizedTerm })) };
          }
          return allResponses[allResponseIndex++] ?? { results: [] };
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

const createEnv = (
  responses: unknown[] = [],
  prohibitedTerms: string[] = [],
  allResponses: unknown[] = [],
) => {
  const env = createDatabase(responses, prohibitedTerms, allResponses);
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

  it('creates a location-only post after validating both coordinates', async () => {
    const env = createEnv([approvedProvider]);
    const response = await handleDriverSocialRequest(
      '/driver-network/feed',
      new Request('https://worker.test/driver-network/feed', {
        method: 'POST',
        headers: { 'Content-Type': 'application/json' },
        body: JSON.stringify({
          text: '',
          photoIds: [],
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
      sql.includes('INSERT INTO "DriverPost"')
      && sql.includes('"locationLat"')
      && values.includes(-5.526)
      && values.includes(-47.479),
    )).toBe(true);
  });

  it('rejects invalid post coordinates without writing to D1', async () => {
    const env = createEnv([approvedProvider]);
    const response = await handleDriverSocialRequest(
      '/driver-network/feed',
      new Request('https://worker.test/driver-network/feed', {
        method: 'POST',
        headers: { 'Content-Type': 'application/json' },
        body: JSON.stringify({
          text: 'Publicação',
          locationLat: 91,
          locationLng: -47.479,
        }),
      }),
      env,
      { id: 'driver-user', role: 'PROVIDER' },
      json,
    );

    expect(response?.status).toBe(400);
    expect(env.statements.some(({ sql }) => sql.includes('INSERT INTO "DriverPost"'))).toBe(false);
  });

  it('rejects an incomplete location pair', async () => {
    const env = createEnv([approvedProvider]);
    const response = await handleDriverSocialRequest(
      '/driver-network/feed',
      new Request('https://worker.test/driver-network/feed', {
        method: 'POST',
        headers: { 'Content-Type': 'application/json' },
        body: JSON.stringify({
          text: 'Publicação',
          locationLat: -5.526,
        }),
      }),
      env,
      { id: 'driver-user', role: 'PROVIDER' },
      json,
    );

    expect(response?.status).toBe(400);
    expect(env.statements.some(({ sql }) => sql.includes('INSERT INTO "DriverPost"'))).toBe(false);
  });

  it('creates a post with audio and up to ten photos', async () => {
    const photoIds = Array.from(
      { length: 10 },
      (_, index) =>
        `00000000-0000-4000-8000-${String(index + 1).padStart(12, '0')}`,
    );
    const audioId = 'aaaaaaaa-aaaa-4aaa-8aaa-aaaaaaaaaaaa';
    const uploadedMedia = [...photoIds, audioId].map((id, index) => ({
      id,
      objectKey: `driver-network/${id}`,
      contentType: index === photoIds.length ? 'audio/mp4' : 'image/jpeg',
      mediaType: index === photoIds.length ? 'AUDIO' : 'IMAGE',
      sizeBytes: 1024,
    }));
    const env = createEnv([approvedProvider, ...uploadedMedia]);

    const response = await handleDriverSocialRequest(
      '/driver-network/feed',
      new Request('https://worker.test/driver-network/feed', {
        method: 'POST',
        headers: { 'Content-Type': 'application/json' },
        body: JSON.stringify({
          text: 'Publicação com áudio e carrossel',
          photoIds,
          audioId,
        }),
      }),
      env,
      { id: 'driver-user', role: 'PROVIDER' },
      json,
    );

    expect(response?.status).toBe(201);
    expect(
      env.statements.some(
        ({ sql, values }) =>
          sql.includes('INSERT INTO "DriverPost"')
          && sql.includes('"audioMediaId"')
          && values.includes(audioId),
      ),
    ).toBe(true);
    expect(
      env.statements.filter(({ sql }) =>
        sql.includes('INSERT INTO "DriverPostPhoto"'),
      ),
    ).toHaveLength(10);
  });

  it('returns the audio attachment in feed posts', async () => {
    const audioId = 'aaaaaaaa-aaaa-4aaa-8aaa-aaaaaaaaaaaa';
    const env = createEnv([approvedProvider], [], [{
      results: [{
        id: 'post-id',
        audioMediaId: audioId,
        locationLat: -5.526,
        locationLng: -47.479,
        providerId,
        createdAt: '2026-12-06T09:00:00.000Z',
      }],
    }]);

    const response = await handleDriverSocialRequest(
      '/driver-network/feed',
      new Request('https://worker.test/driver-network/feed'),
      env,
      { id: 'driver-user', role: 'PROVIDER' },
      json,
    );
    const body = await response?.json() as {
      posts: Array<{ audio: { id: string; url: string } | null }>;
    };

    expect(body.posts[0].audio).toEqual({
      id: audioId,
      url: `/driver-network/media/${audioId}`,
    });
    expect(body.posts[0]).toMatchObject({
      location: { latitude: -5.526, longitude: -47.479 },
    });
  });

  it('removes post audio when its owner deletes the post', async () => {
    const audioId = 'aaaaaaaa-aaaa-4aaa-8aaa-aaaaaaaaaaaa';
    const postId = crypto.randomUUID();
    const env = createEnv([
      approvedProvider,
      {
        id: 'post-id',
        audioMediaId: audioId,
        audioObjectKey: 'driver-network/audio-object',
      },
    ]);

    const response = await handleDriverSocialRequest(
      `/driver-network/feed/${postId}`,
      new Request(`https://worker.test/driver-network/feed/${postId}`, {
        method: 'DELETE',
      }),
      env,
      { id: 'driver-user', role: 'PROVIDER' },
      json,
    );

    expect(response?.status).toBe(204);
    expect(env.remove).toHaveBeenCalledWith('driver-network/audio-object');
    expect(env.statements.some(({ sql, values }) =>
      sql.includes('DELETE FROM "DriverNetworkMedia"')
      && values.includes(audioId),
    )).toBe(true);
  });

  it('rejects posts with more than ten photos', async () => {
    const photoIds = Array.from(
      { length: 11 },
      (_, index) =>
        `00000000-0000-4000-8000-${String(index + 1).padStart(12, '0')}`,
    );
    const env = createEnv([approvedProvider]);

    const response = await handleDriverSocialRequest(
      '/driver-network/feed',
      new Request('https://worker.test/driver-network/feed', {
        method: 'POST',
        headers: { 'Content-Type': 'application/json' },
        body: JSON.stringify({ text: 'Carrossel grande', photoIds }),
      }),
      env,
      { id: 'driver-user', role: 'PROVIDER' },
      json,
    );

    expect(response?.status).toBe(400);
    expect(
      env.statements.some(({ sql }) => sql.includes('INSERT INTO "DriverPost"')),
    ).toBe(false);
  });

  it('creates a text story that expires after 24 hours', async () => {
    const env = createEnv([approvedProvider]);
    const response = await handleDriverSocialRequest(
      '/driver-network/stories',
      new Request('https://worker.test/driver-network/stories', {
        method: 'POST',
        headers: { 'Content-Type': 'application/json' },
        body: JSON.stringify({ type: 'text', content: 'Bom dia, motoristas!' }),
      }),
      env,
      { id: 'driver-user', role: 'PROVIDER' },
      json,
    );

    expect(response?.status).toBe(201);
    const story = await response?.json() as { expiresAt: string; createdAt: string; type: string };
    expect(story.type).toBe('text');
    expect(Date.parse(story.expiresAt) - Date.parse(story.createdAt)).toBe(24 * 60 * 60 * 1000);
    expect(env.statements.some(({ sql, values }) =>
      sql.includes('INSERT INTO "DriverStory"')
      && values.includes(providerId)
      && values.includes('TEXT'),
    )).toBe(true);
  });

  it('rejects invalid text stories without writing to D1', async () => {
    const env = createEnv([approvedProvider]);
    const response = await handleDriverSocialRequest(
      '/driver-network/stories',
      new Request('https://worker.test/driver-network/stories', {
        method: 'POST',
        headers: { 'Content-Type': 'application/json' },
        body: JSON.stringify({ type: 'text', content: '   ' }),
      }),
      env,
      { id: 'driver-user', role: 'PROVIDER' },
      json,
    );

    expect(response?.status).toBe(400);
    expect(env.statements.some(({ sql }) => sql.includes('INSERT INTO "DriverStory"'))).toBe(false);
  });

  it('returns only unexpired stories belonging to approved drivers', async () => {
    const env = createEnv(
      [approvedProvider],
      [],
      [{
        results: [],
      }, {
        results: [{
          id: 'story-id',
          providerId,
          type: 'IMAGE',
          content: '',
          bgColor: '0xFF4B67CA',
          createdAt: '2026-12-05T12:00:00.000Z',
          expiresAt: '2026-12-06T12:00:00.000Z',
          name: 'Motorista',
          avatarUrl: null,
          mediaId: 'media-id',
        }],
      }],
    );
    const response = await handleDriverSocialRequest(
      '/driver-network/stories',
      new Request('https://worker.test/driver-network/stories'),
      env,
      { id: 'driver-user', role: 'PROVIDER' },
      json,
    );

    expect(response?.status).toBe(200);
    expect(await response?.json()).toMatchObject({
      stories: [{
        id: 'story-id',
        authorId: providerId,
        type: 'image',
        mediaUrl: '/driver-network/media/media-id',
        author: { id: providerId, name: 'Motorista' },
      }],
    });
    const listedStories = env.statements.find(({ sql }) =>
      sql.includes('JOIN "Provider" author'),
    )?.sql;
    expect(listedStories)
      .toContain(`"expiresAt">?`);
    expect(listedStories)
      .toContain(`"vehicleVerificationStatus"='APPROVED'`);
  });

  it('removes expired stories and their uploaded image from storage', async () => {
    const env = createEnv(
      [approvedProvider],
      [],
      [
        {
          results: [{
            id: 'expired-story',
            mediaId: 'expired-media',
            objectKey: 'driver-network/expired',
          }],
        },
        { results: [] },
      ],
    );
    const response = await handleDriverSocialRequest(
      '/driver-network/stories',
      new Request('https://worker.test/driver-network/stories'),
      env,
      { id: 'driver-user', role: 'PROVIDER' },
      json,
    );

    expect(response?.status).toBe(200);
    expect(env.remove).toHaveBeenCalledWith('driver-network/expired');
    expect(env.statements.some(({ sql, values }) =>
      sql.includes('DELETE FROM "DriverStory"') && values.includes('expired-story'),
    )).toBe(true);
    expect(env.statements.some(({ sql, values }) =>
      sql.includes('DELETE FROM "DriverNetworkMedia"') && values.includes('expired-media'),
    )).toBe(true);
  });

  it('does not let a driver delete another driver’s story', async () => {
    const env = createEnv([approvedProvider, null]);
    const response = await handleDriverSocialRequest(
      `/driver-network/stories/${providerId}`,
      new Request(`https://worker.test/driver-network/stories/${providerId}`, { method: 'DELETE' }),
      env,
      { id: 'driver-user', role: 'PROVIDER' },
      json,
    );

    expect(response?.status).toBe(404);
    expect(env.statements.some(({ sql }) => sql.includes('DELETE FROM "DriverStory"'))).toBe(false);
  });

  it('deletes an owned story and its uploaded image', async () => {
    const storyId = '22222222-2222-4222-8222-222222222222';
    const env = createEnv([
      approvedProvider,
      {
        id: storyId,
        mediaId: 'media-id',
        objectKey: 'driver-network/story-image',
      },
    ]);
    const response = await handleDriverSocialRequest(
      `/driver-network/stories/${storyId}`,
      new Request(`https://worker.test/driver-network/stories/${storyId}`, {
        method: 'DELETE',
      }),
      env,
      { id: 'driver-user', role: 'PROVIDER' },
      json,
    );

    expect(response?.status).toBe(204);
    expect(env.remove).toHaveBeenCalledWith('driver-network/story-image');
    expect(env.statements.some(({ sql, values }) =>
      sql.includes('DELETE FROM "DriverStory"') && values.includes(storyId),
    )).toBe(true);
    expect(env.statements.some(({ sql, values }) =>
      sql.includes('DELETE FROM "DriverNetworkMedia"') && values.includes('media-id'),
    )).toBe(true);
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

  it('lets a private-group member invite an approved driver', async () => {
    const invitedProviderId = '22222222-2222-4222-8222-222222222222';
    const env = createEnv([
      approvedProvider,
      { isPrivate: 1 },
      { role: 'OWNER' },
      { id: invitedProviderId },
      null,
    ]);
    const response = await handleDriverSocialRequest(
      `/driver-network/groups/${providerId}/invites`,
      new Request(`https://worker.test/driver-network/groups/${providerId}/invites`, {
        method: 'POST',
        headers: { 'Content-Type': 'application/json' },
        body: JSON.stringify({ providerId: invitedProviderId }),
      }),
      env,
      { id: 'driver-user', role: 'PROVIDER' },
      json,
    );

    expect(response?.status).toBe(201);
    expect(await response?.json()).toEqual({ invited: true });
    expect(env.statements.some(({ sql, values }) =>
      sql.includes('INSERT INTO "DriverGroupInvite"')
      && values.includes(invitedProviderId),
    )).toBe(true);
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
