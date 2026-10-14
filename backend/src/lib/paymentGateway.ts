import { config } from "./config";
import { prisma } from "./prisma";

export const ONLINE_PAYMENT_GATEWAY_KEY = "online_payment_gateway";

export const ONLINE_PAYMENT_GATEWAYS = ["MERCADOPAGO", "PAGBANK"] as const;
export type OnlinePaymentGateway = (typeof ONLINE_PAYMENT_GATEWAYS)[number];

export function isOnlinePaymentGateway(
  value: unknown,
): value is OnlinePaymentGateway {
  return (
    typeof value === "string" &&
    ONLINE_PAYMENT_GATEWAYS.some((gateway) => gateway === value)
  );
}

export async function onlinePaymentGatewayAvailability(): Promise<Record<
  OnlinePaymentGateway,
  boolean
>> {
  const pagBankApplication = await prisma.pagBankPlatformApplication.findUnique({
    where: { id: "platform" },
    select: { clientId: true, publicKey: true },
  });
  return {
    MERCADOPAGO: Boolean(
      config.mercadoPagoClientId &&
        config.mercadoPagoClientSecret &&
        config.mercadoPagoRedirectUri &&
        config.mercadoPagoEncryptionKey,
    ),
    PAGBANK: Boolean(
      config.pagbankPaymentsEnabled &&
        config.pagbankPlatformAccessToken &&
        pagBankApplication?.clientId &&
        pagBankApplication.publicKey &&
        config.pagbankConnectRedirectUri &&
        config.pagbankEncryptionKey &&
        config.pagbankWebhookUrl &&
        config.pagbankWebhookSecret &&
        config.pagbankWebhookSecret.length >= 32,
    ),
  };
}

export async function getOnlinePaymentGateway(): Promise<OnlinePaymentGateway> {
  const setting = await prisma.systemSetting.findUnique({
    where: { key: ONLINE_PAYMENT_GATEWAY_KEY },
    select: { value: true },
  });
  if (!setting) return "MERCADOPAGO";
  if (!isOnlinePaymentGateway(setting.value)) {
    throw new Error("O gateway de pagamento configurado no banco é inválido");
  }
  return setting.value;
}
