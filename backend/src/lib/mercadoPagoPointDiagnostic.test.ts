import { describe, expect, it } from "vitest";
import { mercadoPagoPointRejectionDetails } from "./mercadoPagoPointDiagnostic";

describe("Mercado Pago Point rejection diagnostics", () => {
  it("keeps safe provider error fields and redacts credentials and contact data", () => {
    expect(
      mercadoPagoPointRejectionDetails({
        error: "bad_request",
        message: "Invalid order",
        status: 400,
        cause: [
          {
            code: "invalid_marketplace_fee",
            description:
              "Token APP_USR-private sent for owner@example.com was rejected",
          },
        ],
        access_token: "do-not-store",
        unrelated: "do-not-store",
      }),
    ).toEqual({
      error: "bad_request",
      message: "Invalid order",
      status: 400,
      cause: [
        {
          code: "invalid_marketplace_fee",
          description:
            "Token [REDACTED] sent for [REDACTED_EMAIL] was rejected",
        },
      ],
    });
  });

  it("ignores malformed causes and non-object response bodies", () => {
    expect(
      mercadoPagoPointRejectionDetails({
        cause: [null, "invalid", { description: "bad input" }],
      }),
    ).toEqual({ cause: [{ code: undefined, description: "bad input" }] });
    expect(mercadoPagoPointRejectionDetails("not-json")).toEqual({});
  });
});
