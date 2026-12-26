import { describe, expect, it, vi } from "vitest";
import type { D1Database } from "@cloudflare/workers-types";
import {
  handleStoreDiningClientRequest,
  handleStoreDiningManagementRequest,
} from "./storeDiningWorker";

type Prepared = { sql: string; values: unknown[] };

function createDatabase(handlers: {
  first?: (query: Prepared) => Promise<unknown>;
  all?: (query: Prepared) => Promise<unknown>;
  run?: (query: Prepared) => Promise<unknown>;
  batch?: (queries: Prepared[]) => Promise<unknown[]>;
}) {
  const queries: Prepared[] = [];
  const database = {
    prepare(sql: string) {
      const query: Prepared = { sql, values: [] };
      queries.push(query);
      const statement = {
        bind(...values: unknown[]) {
          query.values = values;
          return statement;
        },
        first: async () => (await handlers.first?.(query)) ?? null,
        all: async () =>
          (await handlers.all?.(query)) ?? { results: [] },
        run: async () =>
          (await handlers.run?.(query)) ?? { meta: { changes: 0 } },
      };
      return statement;
    },
    batch: async (statements: Array<{ sql: string; values: unknown[] }>) =>
      (await handlers.batch?.(statements)) ?? [],
  } as unknown as D1Database;
  return { database, queries };
}

function jsonResponse(body: unknown, status = 200): Response {
  return new Response(JSON.stringify(body), {
    status,
    headers: { "Content-Type": "application/json" },
  });
}

async function responseBody(response: Response): Promise<Record<string, unknown>> {
  return (await response.json()) as Record<string, unknown>;
}

describe("store dining and waiter access", () => {
  it("creates tables only for the assigned store manager", async () => {
    const { database, queries } = createDatabase({
      first: async ({ sql }) => {
        if (sql.includes('JOIN "StoreAdmin"')) {
          return { id: "store-1", slug: "cafe", name: "Café" };
        }
        return { count: 0 };
      },
      run: async () => ({ meta: { changes: 1 } }),
    });

    const response = await handleStoreDiningManagementRequest(
      new Request("https://api.example/provider/stores/store-1/dining-tables", {
        method: "POST",
        headers: { "Content-Type": "application/json" },
        body: JSON.stringify({ label: "Mesa 1" }),
      }),
      { DB: database },
      "/provider/stores/store-1/dining-tables",
      { id: "manager-1", role: "PROVIDER" },
      jsonResponse,
    );

    expect(response?.status).toBe(201);
    const body = await responseBody(response!);
    expect(body).toMatchObject({
      label: "Mesa 1",
      active: true,
      sessionOpen: false,
    });
    expect(body.publicId).toEqual(expect.any(String));
    expect(queries.at(-1)?.sql).toContain('INSERT INTO "StoreDiningTable"');

    const denied = await handleStoreDiningManagementRequest(
      new Request("https://api.example/provider/stores/store-1/dining-tables", {
        method: "POST",
        headers: { "Content-Type": "application/json" },
        body: JSON.stringify({ label: "Mesa 2" }),
      }),
      { DB: database },
      "/provider/stores/store-1/dining-tables",
      { id: "client-1", role: "CLIENT" },
      jsonResponse,
    );
    expect(denied?.status).toBe(403);
  });

  it("allows an assigned store owner to manage dining tables", async () => {
    const { database } = createDatabase({
      first: async ({ sql }) => {
        if (sql.includes('JOIN "StoreAdmin"')) {
          return { id: "store-1", slug: "cafe", name: "Café" };
        }
        return { count: 0 };
      },
      run: async () => ({ meta: { changes: 1 } }),
    });

    const response = await handleStoreDiningManagementRequest(
      new Request("https://api.example/provider/stores/store-1/dining-tables", {
        method: "POST",
        headers: { "Content-Type": "application/json" },
        body: JSON.stringify({ label: "Mesa 1" }),
      }),
      { DB: database },
      "/provider/stores/store-1/dining-tables",
      { id: "owner-1", role: "STORE_OWNER" },
      jsonResponse,
    );

    expect(response?.status).toBe(201);
  });

  it("opens an exclusive session that expires exactly six hours later", async () => {
    vi.useFakeTimers();
    vi.setSystemTime(new Date("2026-12-16T14:00:00.000Z"));
    try {
      const { database, queries } = createDatabase({
        first: async ({ sql }) =>
          sql.includes('JOIN "StoreAdmin"')
            ? { id: "store-1", slug: "cafe", name: "Café" }
            : null,
        batch: async (statements) => {
          queries.push(...statements);
          return [
            { meta: { changes: 0 } },
            { meta: { changes: 1 } },
          ];
        },
      });
      const response = await handleStoreDiningManagementRequest(
        new Request(
          "https://api.example/provider/stores/store-1/dining-tables/table-1/sessions",
          { method: "POST" },
        ),
        { DB: database },
        "/provider/stores/store-1/dining-tables/table-1/sessions",
        { id: "manager-1", role: "PROVIDER" },
        jsonResponse,
      );

      expect(response?.status).toBe(201);
      expect(await responseBody(response!)).toMatchObject({
        openedAt: "2026-12-16T14:00:00.000Z",
        expiresAt: "2026-12-16T20:00:00.000Z",
      });
      expect(queries.some((query) => query.sql.includes('"expiresAt"<=?'))).toBe(
        true,
      );
    } finally {
      vi.useRealTimers();
    }
  });

  it("hashes invitation codes before persistence and consumes them once", async () => {
    vi.useFakeTimers();
    vi.setSystemTime(new Date("2026-12-16T14:00:00.000Z"));
    try {
      let inviteInsert: Prepared | undefined;
      const { database } = createDatabase({
        first: async ({ sql }) => {
          if (sql.includes('JOIN "StoreAdmin"')) {
            return { id: "store-1", slug: "cafe", name: "Café" };
          }
          return { count: 0 };
        },
        run: async (query) => {
          inviteInsert = query;
          return { meta: { changes: 1 } };
        },
      });
      const created = await handleStoreDiningManagementRequest(
        new Request(
          "https://api.example/provider/stores/store-1/staff-invitations",
          { method: "POST" },
        ),
        { DB: database },
        "/provider/stores/store-1/staff-invitations",
        { id: "manager-1", role: "PROVIDER" },
        jsonResponse,
      );
      const invite = await responseBody(created!);
      expect(created?.status).toBe(201);
      expect(invite.code).toMatch(/^[a-f0-9]{32}$/);
      expect(invite.expiresAt).toBe("2026-12-17T14:00:00.000Z");
      expect(inviteInsert?.values[2]).toMatch(/^[a-f0-9]{64}$/);
      expect(inviteInsert?.values[2]).not.toBe(invite.code);

      let inviteConsumed = false;
      const { database: acceptanceDb, queries } = createDatabase({
        first: async ({ sql }) =>
          sql.includes('FROM "StoreStaffInvite"') && !inviteConsumed
            ? { id: "invite-1", storeId: "store-1" }
            : null,
        batch: async (statements) => {
          inviteConsumed = true;
          return [
            { meta: { changes: 1 } },
            { meta: { changes: 1 } },
          ];
        },
      });
      const accepted = await handleStoreDiningClientRequest(
        new Request(
          "https://api.example/client/store-staff-invitations/accept",
          {
            method: "POST",
            headers: { "Content-Type": "application/json" },
            body: JSON.stringify({ code: invite.code }),
          },
        ),
        { DB: acceptanceDb },
        "/client/store-staff-invitations/accept",
        { id: "client-1", role: "CLIENT" },
        jsonResponse,
      );
      expect(accepted?.status).toBe(201);
      expect(queries.some((query) => query.sql.includes('INSERT INTO "StoreStaff"'))).toBe(
        true,
      );
      const replay = await handleStoreDiningClientRequest(
        new Request(
          "https://api.example/client/store-staff-invitations/accept",
          {
            method: "POST",
            headers: { "Content-Type": "application/json" },
            body: JSON.stringify({ code: invite.code }),
          },
        ),
        { DB: acceptanceDb },
        "/client/store-staff-invitations/accept",
        { id: "client-2", role: "CLIENT" },
        jsonResponse,
      );
      expect(replay?.status).toBe(404);
    } finally {
      vi.useRealTimers();
    }
  });

  it("does not resolve QR identifiers without an active table session", async () => {
    const { database, queries } = createDatabase({
      first: async () => null,
    });
    const response = await handleStoreDiningClientRequest(
      new Request("https://api.example/client/dining-tables/public-table-id"),
      { DB: database },
      "/client/dining-tables/public-table-id",
      { id: "client-1", role: "CLIENT" },
      jsonResponse,
    );

    expect(response?.status).toBe(404);
    expect(await responseBody(response!)).toMatchObject({
      error: "QR inválido ou sem sessão ativa. Peça ajuda à equipe.",
    });
    expect(queries[0]?.sql).toContain('session."expiresAt">?');
    expect(queries[0]?.sql).toContain('session."closedAt" IS NULL');
  });

  it("resolves active table QR codes for visitors without an account", async () => {
    const { database, queries } = createDatabase({
      first: async ({ sql }) =>
        sql.includes('FROM "StoreDiningTable" t')
          ? {
              tableId: "table-1",
              label: "Mesa 1",
              publicId: "public-table-id",
              storeId: "store-1",
              storeSlug: "cafe",
              storeName: "Café",
              sessionId: "session-1",
              expiresAt: new Date(Date.now() + 60_000).toISOString(),
            }
          : null,
    });
    const response = await handleStoreDiningClientRequest(
      new Request("https://api.example/client/dining-tables/public-table-id"),
      { DB: database },
      "/client/dining-tables/public-table-id",
      { id: "", role: "PUBLIC" },
      jsonResponse,
    );

    expect(response?.status).toBe(200);
    expect(await responseBody(response!)).toMatchObject({
      tableId: "table-1",
      sessionId: "session-1",
    });
    expect(queries[0]?.sql).toContain('session."expiresAt">?');
  });
});
