import { createCipheriv, createDecipheriv, randomBytes } from "node:crypto";
import { config } from "./config";

const algorithm = "aes-256-gcm";
const version = "v1";

function getKey(): Buffer {
  const value = config.mercadoPagoEncryptionKey;
  if (!value || !/^[a-f\d]{64}$/i.test(value)) {
    throw new Error(
      "MERCADOPAGO_ENCRYPTION_KEY deve conter 64 caracteres hexadecimais",
    );
  }
  return Buffer.from(value, "hex");
}

export function encryptMercadoPagoSecret(value: string): string {
  const iv = randomBytes(12);
  const cipher = createCipheriv(algorithm, getKey(), iv);
  const encrypted = Buffer.concat([
    cipher.update(value, "utf8"),
    cipher.final(),
  ]);
  return [
    version,
    iv.toString("base64url"),
    cipher.getAuthTag().toString("base64url"),
    encrypted.toString("base64url"),
  ].join(".");
}

export function decryptMercadoPagoSecret(value: string): string {
  const [storedVersion, ivValue, tagValue, encryptedValue, ...extra] =
    value.split(".");
  if (
    storedVersion !== version ||
    !ivValue ||
    !tagValue ||
    !encryptedValue ||
    extra.length > 0
  ) {
    throw new Error("Formato de segredo Mercado Pago criptografado inválido");
  }
  const decipher = createDecipheriv(
    algorithm,
    getKey(),
    Buffer.from(ivValue, "base64url"),
  );
  decipher.setAuthTag(Buffer.from(tagValue, "base64url"));
  return Buffer.concat([
    decipher.update(Buffer.from(encryptedValue, "base64url")),
    decipher.final(),
  ]).toString("utf8");
}
