import { describe, expect, it } from "vitest";
import { pagBankAccountInputSchema } from "./pagbankAccount";

const buyerInput = {
  type: "BUYER",
  email: "teste@sandboxpagseguro.com.br",
  person: {
    birth_date: "1994-07-03",
    name: "Joao da Silva",
    tax_id: "11111111111",
    mother_name: "Maria da Silva",
  },
  tos_acceptance: {
    user_ip: "127.0.0.1",
    date: "2026-04-13T12:00:00.000Z",
  },
};

describe("PagBank account input", () => {
  it("accepts a complete buyer account without a password field", () => {
    expect(pagBankAccountInputSchema.parse(buyerInput)).toMatchObject({
      type: "BUYER",
      email: buyerInput.email,
      person: buyerInput.person,
    });
  });

  it("requires a business category for seller accounts", () => {
    expect(
      pagBankAccountInputSchema.safeParse({
        ...buyerInput,
        type: "SELLER",
      }).success,
    ).toBe(false);
  });

  it("rejects passwords because the PagBank create-account API does not support them", () => {
    expect(
      pagBankAccountInputSchema.safeParse({
        ...buyerInput,
        password: "not-supported",
      }).success,
    ).toBe(false);
  });
});
