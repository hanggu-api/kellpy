import { createHmac } from "node:crypto";
import { describe, expect, it } from "vitest";
import { verifyMercadoPagoWebhookSignature } from "./mercadoPagoWebhookSignature";

const secret = "test-webhook-signing-secret";
const dataId = "123456789";
const requestId = "request-123";
const timestamp = "1700000000";
const manifest = `id:${dataId};request-id:${requestId};ts:${timestamp};`;
const digest = createHmac("sha256", secret).update(manifest).digest("hex");
const signature = `ts=${timestamp},v1=${digest}`;

describe("Mercado Pago webhook signature", () => {
  it("accepts a valid signature", () => {
    expect(
      verifyMercadoPagoWebhookSignature({
        secret,
        signature,
        requestId,
        dataId,
      }),
    ).toBe(true);
  });

  it("rejects tampered payload identifiers and request IDs", () => {
    expect(
      verifyMercadoPagoWebhookSignature({
        secret,
        signature,
        requestId,
        dataId: "987654321",
      }),
    ).toBe(false);
    expect(
      verifyMercadoPagoWebhookSignature({
        secret,
        signature,
        requestId: "different-request",
        dataId,
      }),
    ).toBe(false);
  });

  it("rejects missing, malformed, duplicate, or invalid signatures", () => {
    for (const invalidSignature of [
      undefined,
      "ts=abc,v1=invalid",
      `${signature},v1=${digest}`,
    ]) {
      expect(
        verifyMercadoPagoWebhookSignature({
          secret,
          signature: invalidSignature,
          requestId,
          dataId,
        }),
      ).toBe(false);
    }
  });
});
