type PointCause = {
  code?: string | number;
  description?: string;
};

export type MercadoPagoPointRejectionDetails = {
  error?: string;
  message?: string;
  status?: string | number;
  cause?: PointCause[];
};

function safeText(value: string, maxLength: number): string {
  return value
    .slice(0, maxLength)
    .replace(/Bearer\s+\S+/gi, "Bearer [REDACTED]")
    .replace(/\b(?:APP_USR|TEST)-[A-Za-z0-9._-]+/g, "[REDACTED]")
    .replace(/\b[A-Z0-9._%+-]+@[A-Z0-9.-]+\.[A-Z]{2,}\b/gi, "[REDACTED_EMAIL]");
}

function safeCode(value: unknown): string | number | undefined {
  if (typeof value === "number" && Number.isFinite(value)) return value;
  if (typeof value === "string") return safeText(value, 120);
  return undefined;
}

export function mercadoPagoPointRejectionDetails(
  value: unknown,
): MercadoPagoPointRejectionDetails {
  if (typeof value !== "object" || value === null || Array.isArray(value)) {
    return {};
  }

  const body = value as Record<string, unknown>;
  const details: MercadoPagoPointRejectionDetails = {};
  if (typeof body.error === "string") details.error = safeText(body.error, 120);
  if (typeof body.message === "string") {
    details.message = safeText(body.message, 500);
  }
  const status = safeCode(body.status);
  if (status !== undefined) details.status = status;
  if (Array.isArray(body.cause)) {
    details.cause = body.cause.slice(0, 5).flatMap((item) => {
      if (typeof item !== "object" || item === null || Array.isArray(item)) {
        return [];
      }
      const cause = item as Record<string, unknown>;
      const code = safeCode(cause.code);
      const description =
        typeof cause.description === "string"
          ? safeText(cause.description, 500)
          : undefined;
      if (code === undefined && description === undefined) return [];
      return [{ code, description }];
    });
  }
  return details;
}
