import { createHash } from "node:crypto";
import { z } from "zod";

export const PAGBANK_SANDBOX_SMS_TEST_BANK = {
  bank_branch: "0001",
  account_number: "00000000-1",
} as const;

export const pagBankSmsAuthorizationSchema = z
  .object({ email: z.string().trim().email().max(254) })
  .strict();

export const pagBankSmsTokenSchema = z
  .object({
    email: z.string().trim().email().max(254),
    authorizationId: z.string().min(1).max(128),
    smsCode: z.string().regex(/^\d{6}$/),
  })
  .strict();

export function pagBankSmsStateHash(
  providerId: string,
  email: string,
  authorizationId: string,
): string {
  return createHash("sha256")
    .update(`${providerId}:${email.trim().toLowerCase()}:${authorizationId}`)
    .digest("hex");
}
