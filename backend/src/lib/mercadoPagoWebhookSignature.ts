import { createHmac, timingSafeEqual } from "node:crypto";

export function verifyMercadoPagoWebhookSignature(input: {
  secret: string;
  signature: string | undefined;
  requestId: string | undefined;
  dataId: string;
}): boolean {
  if (!input.signature || !input.requestId || !input.secret) return false;

  const parts = new Map<string, string>();
  for (const part of input.signature.split(",")) {
    const [key, value] = part.trim().split("=", 2);
    if (!key || !value || parts.has(key)) return false;
    parts.set(key, value);
  }

  const timestamp = parts.get("ts");
  const suppliedSignature = parts.get("v1");
  if (
    !timestamp ||
    !/^\d+$/.test(timestamp) ||
    !suppliedSignature ||
    !/^[a-f\d]{64}$/i.test(suppliedSignature)
  ) {
    return false;
  }

  const manifest =
    `id:${input.dataId.toLowerCase()};` +
    `request-id:${input.requestId};` +
    `ts:${timestamp};`;
  const expected = createHmac("sha256", input.secret)
    .update(manifest)
    .digest();
  const supplied = Buffer.from(suppliedSignature, "hex");

  return supplied.length === expected.length && timingSafeEqual(supplied, expected);
}
