import { isValidStandalonePointChargeAmount } from "./mercadoPagoPointOrder";

export function parseStandalonePointChargeAmountToCents(
  input: string,
): number | null {
  const value = input.trim().replace(",", ".");
  if (!/^\d+(?:\.\d{1,2})?$/.test(value)) return null;
  const [whole, fraction = ""] = value.split(".");
  const amountCents =
    Number(whole) * 100 + Number(fraction.padEnd(2, "0"));
  return isValidStandalonePointChargeAmount(amountCents)
    ? amountCents
    : null;
}
