const API_BASE_URL = "https://api.mercadopago.com";

export class MercadoPagoApiError extends Error {
  constructor(
    message: string,
    readonly status: number,
    readonly diagnostic: MercadoPagoUpstreamDiagnostic = {
      operation: "mercado_pago_api",
      status,
    },
  ) {
    super(message);
    this.name = "MercadoPagoApiError";
  }
}

export type MercadoPagoUpstreamDiagnostic = {
  operation: string;
  status: number;
  requestId?: string;
  code?: string;
  message?: string;
  request?: {
    method: string;
    authorizationScheme?: string;
    contentType?: string;
    bodyKeys?: string[];
  };
  responseBody?: string;
};

function safeErrorText(
  value: unknown,
  maxLength = 180,
): string | undefined {
  if (typeof value !== "string") return undefined;
  const sanitized = value
    .replace(/[\u0000-\u001f\u007f]/g, " ")
    .replace(/\b[A-Z0-9._%+-]+@[A-Z0-9.-]+\.[A-Z]{2,}\b/gi, "[email redigido]")
    .replace(/\b(?:\d[\s.-]?){8,}\b/g, "[número redigido]")
    .replace(/\b(?:APP_USR|TEST)-[A-Za-z0-9_-]+\b/g, "[credencial redigida]")
    .replace(/\bBearer\s+\S+/gi, "Bearer [redigido]")
    .replace(
      /\b(card|token|access_token|public_key)\s*[:=]\s*\S+/gi,
      "$1=[redigido]",
    )
    .replace(/\b[A-Za-z0-9_-]{32,}\b/g, "[valor redigido]")
    .trim();
  return sanitized ? sanitized.slice(0, maxLength) : undefined;
}

function sanitizeUpstreamValue(
  value: unknown,
  key?: string,
  depth = 0,
): unknown {
  if (
    key &&
    /(authorization|token|secret|password|card|email|phone|identification|cpf|document|account|address|zip|street|name|security.?code|cvv|expiration|(^|_)(user|customer|payer|external|request)?_?id$)/i.test(
      key,
    )
  ) {
    return "[redigido]";
  }
  if (depth > 8) return "[limite de profundidade]";
  if (typeof value === "string") return safeErrorText(value, 2000) ?? "";
  if (Array.isArray(value)) {
    return value
      .slice(0, 20)
      .map((item) => sanitizeUpstreamValue(item, undefined, depth + 1));
  }
  if (value != null && typeof value === "object") {
    return Object.fromEntries(
      Object.entries(value as Record<string, unknown>)
        .slice(0, 40)
        .map(([childKey, childValue]) => [
          childKey,
          sanitizeUpstreamValue(childValue, childKey, depth + 1),
        ]),
    );
  }
  return value;
}

function safeUpstreamResponseBody(body: unknown): string | undefined {
  if (body == null || typeof body !== "object") return undefined;
  const serialized = JSON.stringify(sanitizeUpstreamValue(body));
  return serialized.length > 6000
    ? `${serialized.slice(0, 6000)}...[truncated]`
    : serialized;
}

function safeDiagnosticCode(value: unknown): string | undefined {
  if (typeof value !== "string" && typeof value !== "number") return undefined;
  const code = String(value);
  return /^[A-Za-z0-9_.-]{1,80}$/.test(code) ? code : undefined;
}

function mercadoPagoErrorDetails(
  body: unknown,
): { code?: string; message?: string } {
  if (body == null || typeof body !== "object" || Array.isArray(body)) {
    return {};
  }

  const response = body as Record<string, unknown>;
  const error = safeErrorText(response.error);
  const errorCode = safeDiagnosticCode(response.error);
  let causeCode: string | undefined;
  let message = safeErrorText(response.message);
  if (Array.isArray(response.cause)) {
    for (const cause of response.cause.slice(0, 2)) {
      if (cause == null || typeof cause !== "object" || Array.isArray(cause)) {
        continue;
      }
      const item = cause as Record<string, unknown>;
      causeCode ??= safeDiagnosticCode(item.code);
      const description = safeErrorText(item.description);
      if (description && !message) message = description;
    }
  }
  if (error && error !== message) {
    message = [error, message].filter(Boolean).join(" — ");
  }
  return { code: causeCode ?? errorCode, message: message?.slice(0, 180) };
}

function mercadoPagoOperation(path: string, method: string): string {
  const pathname = new URL(path, API_BASE_URL).pathname;
  const normalizedMethod = method.toUpperCase();
  if (pathname === "/users/me") return "account_identity";
  if (pathname.endsWith("/v1/customers/search")) return "customer_search";
  if (pathname.endsWith("/v1/customers")) return "customer_create";
  if (/\/v1\/customers\/[^/]+\/cards$/.test(pathname)) {
    if (normalizedMethod === "POST") return "card_save";
    if (normalizedMethod === "GET") return "cards_list";
  }
  if (/\/v1\/customers\/[^/]+\/cards\/[^/]+$/.test(pathname)) {
    if (normalizedMethod === "DELETE") return "card_remove";
  }
  return "mercado_pago_api";
}

function safeRequestId(value: string | null): string | undefined {
  if (
    !value ||
    !/^[A-Za-z0-9._:-]{1,100}$/.test(value) ||
    /^\d{8,}$/.test(value)
  ) {
    return undefined;
  }
  return value;
}

function mercadoPagoRequestSummary(
  headers: Headers,
  init: RequestInit,
): NonNullable<MercadoPagoUpstreamDiagnostic["request"]> {
  const authorization = headers.get("Authorization");
  let bodyKeys: string[] | undefined;
  if (typeof init.body === "string") {
    try {
      const body: unknown = JSON.parse(init.body);
      if (body != null && typeof body === "object" && !Array.isArray(body)) {
        bodyKeys = Object.keys(body as Record<string, unknown>).slice(0, 40);
      }
    } catch {
      bodyKeys = ["[body is not valid JSON]"];
    }
  }
  return {
    method: (init.method ?? "GET").toUpperCase(),
    ...(authorization
      ? { authorizationScheme: authorization.split(/\s+/, 1)[0] }
      : {}),
    ...(headers.get("Content-Type")
      ? { contentType: headers.get("Content-Type")! }
      : {}),
    ...(bodyKeys ? { bodyKeys } : {}),
  };
}

export async function mercadoPagoRequest<T>(
  path: string,
  accessToken: string,
  init: RequestInit = {},
): Promise<T> {
  const headers = new Headers({
    Authorization: `Bearer ${accessToken}`,
    "Content-Type": "application/json",
  });
  new Headers(init.headers).forEach((value, key) => headers.set(key, value));
  const response = await fetch(new URL(path, API_BASE_URL), {
    ...init,
    headers,
  });
  const body = await response.json().catch(() => null) as unknown;
  if (!response.ok) {
    const details = mercadoPagoErrorDetails(body);
    const operation = mercadoPagoOperation(path, init.method ?? "GET");
    const requestId = safeRequestId(
      response.headers.get("x-request-id") ??
        response.headers.get("x-correlation-id"),
    );
    const responseBody = safeUpstreamResponseBody(body);
    const diagnostic: MercadoPagoUpstreamDiagnostic = {
      operation,
      status: response.status,
      ...(requestId ? { requestId } : {}),
      ...(details.code ? { code: details.code } : {}),
      ...(details.message ? { message: details.message } : {}),
      request: mercadoPagoRequestSummary(headers, init),
      ...(responseBody ? { responseBody } : {}),
    };
    throw new MercadoPagoApiError(
      `Mercado Pago respondeu com HTTP ${response.status}${
        details.message ? `: ${details.message}` : ""
      }`,
      response.status,
      diagnostic,
    );
  }
  if (body == null || typeof body !== "object") {
    throw new MercadoPagoApiError(
      "Mercado Pago retornou uma resposta inválida",
      response.status,
      {
        operation: mercadoPagoOperation(path, init.method ?? "GET"),
        status: response.status,
      },
    );
  }
  return body as T;
}
