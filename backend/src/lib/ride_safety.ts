import { createHash, randomBytes } from "node:crypto";
import { config } from "./config";

const SHARE_LINK_EXPIRES_AT = new Date("9999-12-31T23:59:59.999Z");

export function createRideShareToken(): {
  token: string;
  tokenHash: string;
  expiresAt: Date;
} {
  const token = randomBytes(32).toString("hex");
  return {
    token,
    tokenHash: createHash("sha256").update(token).digest("hex"),
    expiresAt: SHARE_LINK_EXPIRES_AT,
  };
}

export function hashRideShareToken(token: string): string {
  return createHash("sha256").update(token).digest("hex");
}

export function rideShareUrl(token: string): string {
  return `${config.publicRideTrackingBaseUrl}/ride-share/${encodeURIComponent(token)}`;
}

export async function sendRideSafetySms(
  phone: string,
  message: string,
): Promise<void> {
  const { twilioAccountSid, twilioAuthToken, twilioFromNumber } = config;
  if (!twilioAccountSid || !twilioAuthToken || !twilioFromNumber) {
    const error = new Error("O envio de SMS não está configurado.");
    Object.assign(error, { code: "SMS_NOT_CONFIGURED" });
    throw error;
  }

  const authorization = Buffer.from(
    `${twilioAccountSid}:${twilioAuthToken}`,
  ).toString("base64");
  const body = new URLSearchParams({
    To: phone,
    From: twilioFromNumber,
    Body: message,
  });
  const response = await fetch(
    `https://api.twilio.com/2010-04-01/Accounts/${encodeURIComponent(twilioAccountSid)}/Messages.json`,
    {
      method: "POST",
      headers: {
        Authorization: `Basic ${authorization}`,
        "Content-Type": "application/x-www-form-urlencoded",
      },
      body,
      signal: AbortSignal.timeout(10_000),
    },
  );

  if (!response.ok) {
    throw new Error(`Twilio recusou o envio do SMS (HTTP ${response.status}).`);
  }
}
