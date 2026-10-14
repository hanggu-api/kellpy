import { describe, expect, it } from "vitest";
import {
  PAGBANK_SANDBOX_SMS_TEST_BANK,
  pagBankSmsAuthorizationSchema,
  pagBankSmsStateHash,
  pagBankSmsTokenSchema,
} from "./pagbankConnectSms";

describe("PagBank Sandbox SMS Connect", () => {
  it("uses the documented successful sandbox bank details", () => {
    expect(PAGBANK_SANDBOX_SMS_TEST_BANK).toEqual({
      bank_branch: "0001",
      account_number: "00000000-1",
    });
  });

  it("validates seller email and SMS confirmation inputs", () => {
    expect(
      pagBankSmsAuthorizationSchema.safeParse({
        email: "seller@sandbox.pagseguro.com.br",
      }).success,
    ).toBe(true);
    expect(
      pagBankSmsTokenSchema.safeParse({
        email: "seller@sandbox.pagseguro.com.br",
        authorizationId: "ASMS_test",
        smsCode: "123456",
      }).success,
    ).toBe(true);
    expect(
      pagBankSmsTokenSchema.safeParse({
        email: "seller@sandbox.pagseguro.com.br",
        authorizationId: "ASMS_test",
        smsCode: "12345",
      }).success,
    ).toBe(false);
  });

  it("binds pending authorization to its provider, email and authorization id", () => {
    const first = pagBankSmsStateHash("provider-1", "Seller@Example.com", "ASMS_1");
    expect(first).toBe(
      pagBankSmsStateHash("provider-1", "seller@example.com", "ASMS_1"),
    );
    expect(first).not.toBe(
      pagBankSmsStateHash("provider-2", "seller@example.com", "ASMS_1"),
    );
    expect(first).not.toBe(
      pagBankSmsStateHash("provider-1", "other@example.com", "ASMS_1"),
    );
  });
});
