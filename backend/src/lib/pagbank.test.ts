import { afterEach, describe, expect, it, vi } from "vitest";

const prismaMock = vi.hoisted(() => ({
  pagBankConnection: { findUnique: vi.fn(), updateMany: vi.fn() },
  pagBankPlatformApplication: { findUnique: vi.fn() },
}));

vi.mock("./prisma", () => ({ prisma: prismaMock }));
vi.mock("./config", () => ({
  config: {
    pagbankSandboxMode: true,
    pagbankPlatformAccessToken: "sandbox-token",
  },
}));

import {
  PagBankApiError,
  pagBankIdempotencyKey,
  pagBankRequest,
  pagBankSplitReceivers,
} from "./pagbank";

afterEach(() => {
  vi.restoreAllMocks();
  vi.unstubAllGlobals();
});

describe("PagBank API helper", () => {
  it("sends authenticated JSON requests to the sandbox API", async () => {
    const fetchMock = vi.fn().mockResolvedValue(
      new Response(JSON.stringify({ id: "order-1" }), { status: 201 }),
    );
    vi.stubGlobal("fetch", fetchMock);

    await expect(
      pagBankRequest<{ id: string }>("/orders", {
        method: "POST",
        body: { reference_id: "ride-1" },
      }),
    ).resolves.toEqual({ id: "order-1" });
    expect(fetchMock).toHaveBeenCalledWith(
      "https://sandbox.api.pagseguro.com/orders",
      expect.objectContaining({
        method: "POST",
        headers: expect.objectContaining({
          Authorization: "Bearer sandbox-token",
          "Content-Type": "application/json",
        }),
        body: JSON.stringify({ reference_id: "ride-1" }),
      }),
    );
  });

  it("surfaces PagBank HTTP errors without exposing request credentials", async () => {
    vi.stubGlobal(
      "fetch",
      vi.fn().mockResolvedValue(
        new Response(JSON.stringify({ error_messages: ["denied"] }), {
          status: 403,
        }),
      ),
    );

    await expect(pagBankRequest("/orders")).rejects.toMatchObject({
      name: "PagBankApiError",
      status: 403,
      message: "PagBank respondeu com HTTP 403",
    } satisfies Partial<PagBankApiError>);
  });
});

describe("PagBank split helpers", () => {
  it("returns a stable idempotency key", () => {
    expect(pagBankIdempotencyKey("ride:123:pix")).toBe(
      pagBankIdempotencyKey("ride:123:pix"),
    );
    expect(pagBankIdempotencyKey("ride:123:pix")).not.toBe(
      pagBankIdempotencyKey("ride:124:pix"),
    );
  });

  it("allocates the full amount between platform and driver", () => {
    const split = pagBankSplitReceivers({
      platformAccountId: "platform",
      driverAccountId: "driver",
      totalCents: 10_001,
      platformFeeCents: 500,
    });
    expect(split.receivers.map((receiver) => receiver.amount.value)).toEqual([
      500,
      9_501,
    ]);
    expect(
      split.receivers.reduce((sum, receiver) => sum + receiver.amount.value, 0),
    ).toBe(10_001);
  });

  it("rejects split receivers or amounts that could lose funds", () => {
    expect(() =>
      pagBankSplitReceivers({
        platformAccountId: "same",
        driverAccountId: "same",
        totalCents: 1000,
        platformFeeCents: 100,
      }),
    ).toThrow("Valores ou recebedores do split inválidos");
    expect(() =>
      pagBankSplitReceivers({
        platformAccountId: "platform",
        driverAccountId: "driver",
        totalCents: 1000,
        platformFeeCents: 1000,
      }),
    ).toThrow("Valores ou recebedores do split inválidos");
  });
});
