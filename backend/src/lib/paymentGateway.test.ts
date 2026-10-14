import { afterEach, describe, expect, it, vi } from "vitest";
import { config } from "./config";

const prismaMock = vi.hoisted(() => ({
  systemSetting: { findUnique: vi.fn() },
  pagBankPlatformApplication: { findUnique: vi.fn() },
}));

vi.mock("./prisma", () => ({ prisma: prismaMock }));
vi.mock("./config", () => ({
  config: {
    mercadoPagoClientId: "mp-client-id",
    mercadoPagoClientSecret: "mp-client-secret",
    mercadoPagoRedirectUri: "https://example.test/mp/callback",
    mercadoPagoEncryptionKey: "a".repeat(64),
    pagbankPaymentsEnabled: true,
    pagbankPlatformAccessToken: "platform-token",
    pagbankConnectRedirectUri: "https://example.test/pagbank/callback",
    pagbankEncryptionKey: "b".repeat(64),
    pagbankWebhookUrl: "https://example.test/pagbank/webhook",
    pagbankWebhookSecret: "pagbank-webhook-secret".padEnd(32, "x"),
  },
}));

import {
  getOnlinePaymentGateway,
  isOnlinePaymentGateway,
  onlinePaymentGatewayAvailability,
  ONLINE_PAYMENT_GATEWAY_KEY,
} from "./paymentGateway";

afterEach(() => vi.clearAllMocks());

describe("online payment gateway configuration", () => {
  it("defaults to Mercado Pago when no administrator selection exists", async () => {
    prismaMock.systemSetting.findUnique.mockResolvedValue(null);

    await expect(getOnlinePaymentGateway()).resolves.toBe("MERCADOPAGO");
    expect(prismaMock.systemSetting.findUnique).toHaveBeenCalledWith({
      where: { key: ONLINE_PAYMENT_GATEWAY_KEY },
      select: { value: true },
    });
  });

  it("returns the saved provider and rejects invalid persisted values", async () => {
    prismaMock.systemSetting.findUnique.mockResolvedValue({ value: "PAGBANK" });
    await expect(getOnlinePaymentGateway()).resolves.toBe("PAGBANK");

    prismaMock.systemSetting.findUnique.mockResolvedValue({ value: "STRIPE" });
    await expect(getOnlinePaymentGateway()).rejects.toThrow(
      "O gateway de pagamento configurado no banco é inválido",
    );
  });

  it("requires a stored app, public key, server configuration, and an enable flag", async () => {
    expect(isOnlinePaymentGateway("PAGBANK")).toBe(true);
    expect(isOnlinePaymentGateway("STRIPE")).toBe(false);
    prismaMock.pagBankPlatformApplication.findUnique.mockResolvedValue({
      clientId: "pagbank-client-id",
      publicKey: "pagbank-public-key",
    });
    await expect(onlinePaymentGatewayAvailability()).resolves.toEqual({
      MERCADOPAGO: true,
      PAGBANK: true,
    });
    prismaMock.pagBankPlatformApplication.findUnique.mockResolvedValue(null);
    await expect(onlinePaymentGatewayAvailability()).resolves.toEqual({
      MERCADOPAGO: true,
      PAGBANK: false,
    });
  });

  it("does not enable PagBank webhooks without a strong shared secret", async () => {
    const originalSecret = config.pagbankWebhookSecret;
    config.pagbankWebhookSecret = "short";
    prismaMock.pagBankPlatformApplication.findUnique.mockResolvedValue({
      clientId: "pagbank-client-id",
      publicKey: "pagbank-public-key",
    });
    await expect(onlinePaymentGatewayAvailability()).resolves.toMatchObject({
      PAGBANK: false,
    });
    config.pagbankWebhookSecret = originalSecret;
  });
});
