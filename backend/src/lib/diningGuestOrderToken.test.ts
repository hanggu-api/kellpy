import { describe, expect, it } from "vitest";
import {
  createDiningGuestOrderToken,
  verifyDiningGuestOrderToken,
} from "./diningGuestOrderToken";

describe("dining guest order tokens", () => {
  it("verifies tokens and rejects tampering or expired access", async () => {
    const secret = "test-secret-with-enough-entropy-for-hmac";
    const claims = {
      orderId: "order-1",
      sessionId: "session-1",
      expiresAt: new Date(Date.now() + 60_000).toISOString(),
    };
    const token = await createDiningGuestOrderToken(secret, claims);

    await expect(verifyDiningGuestOrderToken(secret, token)).resolves.toEqual(
      claims,
    );
    await expect(
      verifyDiningGuestOrderToken(secret, `${token}tampered`),
    ).resolves.toBeNull();
    await expect(
      verifyDiningGuestOrderToken(secret, await createDiningGuestOrderToken(
        secret,
        { ...claims, expiresAt: new Date(Date.now() - 1000).toISOString() },
      )),
    ).resolves.toBeNull();
  });
});
