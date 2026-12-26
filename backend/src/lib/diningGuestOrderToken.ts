export const DINING_GUEST_USER_ID = "flowai-dining-guest";

export type DiningGuestOrderClaims = {
  orderId: string;
  sessionId: string;
  expiresAt: string;
};

const encoder = new TextEncoder();

function encodeBase64Url(bytes: Uint8Array): string {
  let binary = "";
  for (const byte of bytes) binary += String.fromCharCode(byte);
  return btoa(binary).replace(/\+/g, "-").replace(/\//g, "_").replace(/=+$/g, "");
}

function decodeBase64Url(value: string): Uint8Array<ArrayBuffer> | null {
  if (!/^[A-Za-z0-9_-]+$/.test(value)) return null;
  try {
    const normalized = value.replace(/-/g, "+").replace(/_/g, "/");
    const binary = atob(normalized + "=".repeat((4 - (normalized.length % 4)) % 4));
    return Uint8Array.from(binary, (character) => character.charCodeAt(0));
  } catch {
    return null;
  }
}

async function importSigningKey(secret: string): Promise<CryptoKey> {
  return crypto.subtle.importKey(
    "raw",
    encoder.encode(secret),
    { name: "HMAC", hash: "SHA-256" },
    false,
    ["sign", "verify"],
  );
}

export async function createDiningGuestOrderToken(
  secret: string,
  claims: DiningGuestOrderClaims,
): Promise<string> {
  const payload = encodeBase64Url(encoder.encode(JSON.stringify(claims)));
  const key = await importSigningKey(secret);
  const signature = new Uint8Array(
    await crypto.subtle.sign("HMAC", key, encoder.encode(payload)),
  );
  return `${payload}.${encodeBase64Url(signature)}`;
}

export async function verifyDiningGuestOrderToken(
  secret: string,
  token: string,
): Promise<DiningGuestOrderClaims | null> {
  if (token.length > 2048) return null;
  const [payload, signature, extra] = token.split(".");
  if (!payload || !signature || extra !== undefined) return null;
  const signatureBytes = decodeBase64Url(signature);
  const payloadBytes = decodeBase64Url(payload);
  if (!signatureBytes || !payloadBytes) return null;

  const key = await importSigningKey(secret);
  const valid = await crypto.subtle.verify(
    "HMAC",
    key,
    signatureBytes,
    encoder.encode(payload),
  );
  if (!valid) return null;

  let value: unknown;
  try {
    value = JSON.parse(new TextDecoder().decode(payloadBytes));
  } catch {
    return null;
  }
  if (!value || typeof value !== "object" || Array.isArray(value)) return null;

  const claims = value as Record<string, unknown>;
  if (
    typeof claims.orderId !== "string" ||
    claims.orderId.length < 1 ||
    claims.orderId.length > 200 ||
    typeof claims.sessionId !== "string" ||
    claims.sessionId.length < 1 ||
    claims.sessionId.length > 200 ||
    typeof claims.expiresAt !== "string"
  ) {
    return null;
  }
  const expiresAt = Date.parse(claims.expiresAt);
  if (!Number.isFinite(expiresAt) || expiresAt <= Date.now()) return null;

  return {
    orderId: claims.orderId,
    sessionId: claims.sessionId,
    expiresAt: claims.expiresAt,
  };
}

export async function createDiningGuestIdempotencyKey(
  tablePublicId: string,
  sessionId: string,
  idempotencyKey: string,
): Promise<string> {
  const digest = new Uint8Array(
    await crypto.subtle.digest(
      "SHA-256",
      encoder.encode(`${tablePublicId}:${sessionId}:${idempotencyKey}`),
    ),
  );
  return `qr-guest-${Array.from(digest, (byte) =>
    byte.toString(16).padStart(2, "0"),
  ).join("")}`;
}
