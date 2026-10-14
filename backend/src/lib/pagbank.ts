import { createHash } from "node:crypto";
import { config } from "./config";
import { decryptPagBankSecret, encryptPagBankSecret } from "./pagbankEncryption";
import { prisma } from "./prisma";

const SANDBOX_URL = "https://sandbox.api.pagseguro.com";
const PRODUCTION_URL = "https://api.pagseguro.com";
export class PagBankApiError extends Error {
  constructor(
    message: string,
    readonly status: number,
    readonly details?: unknown,
  ) {
    super(message);
    this.name = "PagBankApiError";
  }
}

export type PagBankRequestOptions = {
  accessToken?: string;
  method?: "GET" | "POST" | "PUT";
  body?: unknown;
  headers?: Record<string, string>;
};

export function pagBankBaseUrl(): string {
  return config.pagbankSandboxMode ? SANDBOX_URL : PRODUCTION_URL;
}

export async function pagBankRequest<T>(
  path: string,
  options: PagBankRequestOptions = {},
): Promise<T> {
  const accessToken = options.accessToken ?? config.pagbankPlatformAccessToken;
  if (!accessToken) {
    throw new PagBankApiError("Token PagBank não configurado", 503);
  }
  if (!path.startsWith("/") || path.startsWith("//")) {
    throw new PagBankApiError("Caminho PagBank inválido", 500);
  }

  const response = await fetch(`${pagBankBaseUrl()}${path}`, {
    method: options.method ?? "GET",
    signal: AbortSignal.timeout(15_000),
    headers: {
      Authorization: `Bearer ${accessToken}`,
      Accept: "application/json",
      ...(options.body === undefined
        ? {}
        : { "Content-Type": "application/json" }),
      ...options.headers,
    },
    ...(options.body === undefined
      ? {}
      : { body: JSON.stringify(options.body) }),
  });
  const raw = await response.text();
  let result: unknown;
  try {
    result = raw ? JSON.parse(raw) : null;
  } catch {
    result = null;
  }
  if (!response.ok) {
    const detail =
      result && typeof result === "object"
        ? result
        : raw.slice(0, 500);
    throw new PagBankApiError(
      `PagBank respondeu com HTTP ${response.status}`,
      response.status,
      detail,
    );
  }
  return result as T;
}

export function pagBankIdempotencyKey(value: string): string {
  return createHash("sha256").update(value).digest("hex");
}

export function pagBankSplitReceivers(input: {
  platformAccountId: string;
  driverAccountId: string;
  totalCents: number;
  platformFeeCents: number;
}) {
  const driverCents = input.totalCents - input.platformFeeCents;
  if (
    !input.platformAccountId ||
    !input.driverAccountId ||
    input.platformAccountId === input.driverAccountId ||
    !Number.isSafeInteger(input.totalCents) ||
    !Number.isSafeInteger(input.platformFeeCents) ||
    input.totalCents <= 0 ||
    input.platformFeeCents < 0 ||
    driverCents <= 0
  ) {
    throw new PagBankApiError("Valores ou recebedores do split inválidos", 400);
  }
  return {
    method: "FIXED" as const,
    receivers: [
      {
        account: { id: input.platformAccountId },
        amount: { value: input.platformFeeCents },
        reason: "Taxa da plataforma",
      },
      {
        account: { id: input.driverAccountId },
        amount: { value: driverCents },
        reason: "Repasse da corrida",
      },
    ],
  };
}

export async function pagBankDriverAccessToken(
  providerId: string,
): Promise<string> {
  const [connection, application] = await Promise.all([
    prisma.pagBankConnection.findUnique({ where: { providerId } }),
    prisma.pagBankPlatformApplication.findUnique({
      where: { id: "platform" },
    }),
  ]);
  if (!connection || !application) {
    throw new PagBankApiError(
      "Motorista ainda não conectou uma conta PagBank",
      409,
    );
  }
  if (connection.expiresAt.getTime() > Date.now() + 60_000) {
    return decryptPagBankSecret(connection.accessTokenEncrypted);
  }

  const priorRefreshToken = connection.refreshTokenEncrypted;
  const refreshed = await pagBankRequest<{
    access_token?: string;
    refresh_token?: string;
    expires_in?: string | number;
  }>("/oauth2/refresh", {
    method: "POST",
    headers: {
      X_CLIENT_ID: application.clientId,
      X_CLIENT_SECRET: decryptPagBankSecret(
        application.clientSecretEncrypted,
      ),
    },
    body: {
      grant_type: "refresh_token",
      refresh_token: decryptPagBankSecret(priorRefreshToken),
    },
  });
  const expiresIn = Number(refreshed.expires_in);
  if (
    !refreshed.access_token ||
    !refreshed.refresh_token ||
    !Number.isSafeInteger(expiresIn) ||
    expiresIn <= 0
  ) {
    throw new PagBankApiError("Resposta de renovação PagBank inválida", 502);
  }
  const updated = await prisma.pagBankConnection.updateMany({
    where: {
      providerId,
      refreshTokenEncrypted: priorRefreshToken,
    },
    data: {
      accessTokenEncrypted: encryptPagBankSecret(refreshed.access_token),
      refreshTokenEncrypted: encryptPagBankSecret(refreshed.refresh_token),
      expiresAt: new Date(Date.now() + expiresIn * 1000),
    },
  });
  if (!updated.count) {
    throw new PagBankApiError(
      "Token PagBank atualizado em outra requisição; tente novamente",
      409,
    );
  }
  return refreshed.access_token;
}
