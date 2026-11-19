import { describe, expect, it } from "vitest";
import { parseStandalonePointChargeAmountToCents } from "./storePointChargeInput";

describe("store standalone Point charge amount input", () => {
  it.each([
    ["25", 2500],
    ["25,90", 2590],
    ["25.9", 2590],
    ["0,01", 1],
    ["100000,00", 10_000_000],
  ])("converts %s reais to cents", (input, expected) => {
    expect(parseStandalonePointChargeAmountToCents(input)).toBe(expected);
  });

  it.each(["", "0", "0,00", "-1,00", "1,234", "100000,01", "R$ 10,00"])(
    "rejects invalid amount %s",
    (input) => {
      expect(parseStandalonePointChargeAmountToCents(input)).toBeNull();
    },
  );
});
