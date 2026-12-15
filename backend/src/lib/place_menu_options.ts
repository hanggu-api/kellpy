export function parsePriceCents(raw: string): number | null {
  const cents = parsePriceValue(raw);
  return cents !== null && cents > 0 ? cents : null;
}

export function parseOptionPriceCents(raw: string): number | null {
  return parsePriceValue(raw);
}

function parsePriceValue(raw: string): number | null {
  const normalized = raw.trim().replace(/^R\$\s*/i, '').replace(/\s/g, '');
  if (!/^\d+(?:\.\d{3})*(?:,\d{1,2})?$/.test(normalized)) return null;
  const cents = Number(normalized.replace(/\./g, '').replace(',', '.')) * 100;
  return Number.isSafeInteger(Math.round(cents)) && cents >= 0
    ? Math.round(cents)
    : null;
}
