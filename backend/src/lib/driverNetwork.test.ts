import { afterEach, describe, expect, it, vi } from 'vitest';

const mocks = vi.hoisted(() => ({
  queryRaw: vi.fn(),
}));

vi.mock('./prisma', () => ({
  prisma: { $queryRaw: mocks.queryRaw },
}));

import { connectedDriverUserIds } from './driverNetwork';

afterEach(() => {
  vi.resetAllMocks();
});

describe('connected driver network lookup', () => {
  it('returns user IDs from the transitive active-network query', async () => {
    mocks.queryRaw.mockResolvedValueOnce([
      { userId: 'user-b' },
      { userId: 'user-c' },
    ]);

    await expect(connectedDriverUserIds('provider-a')).resolves.toEqual([
      'user-b',
      'user-c',
    ]);
    expect(mocks.queryRaw).toHaveBeenCalledOnce();
  });
});
