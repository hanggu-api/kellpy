import { createInterface } from "node:readline/promises";
import { randomUUID } from "node:crypto";
import { stdin, stdout } from "node:process";
import { parseStandalonePointChargeAmountToCents } from "../lib/storePointChargeInput";

const defaultApiBaseUrl =
  "https://uber-backend.carrobomebarato.workers.dev/api/v1";
const terminalPollIntervalMs = 3_000;
const terminalPollTimeoutMs = 5 * 60_000;

type ChargeStatus = "PENDING" | "PAID" | "FAILED" | "REFUNDED" | "DISPUTED";
type ChargeResponse = {
  chargeId: string;
  pointOrderId: string | null;
  paymentStatus: ChargeStatus;
  amountCents: number;
  description: string | null;
};

function isChargeStatus(value: unknown): value is ChargeStatus {
  return (
    value === "PENDING" ||
    value === "PAID" ||
    value === "FAILED" ||
    value === "REFUNDED" ||
    value === "DISPUTED"
  );
}

function readOption(name: string): string | undefined {
  const index = process.argv.indexOf(name);
  if (index < 0) return undefined;
  const value = process.argv[index + 1]?.trim();
  if (!value || value.startsWith("--")) {
    throw new Error(`Informe um valor válido após ${name}.`);
  }
  return value;
}

function readSecret(prompt: string): Promise<string> {
  if (!stdin.isTTY) {
    return Promise.reject(
      new Error(
        "Informe o token em KELPY_ACCESS_TOKEN ou execute em um terminal interativo.",
      ),
    );
  }
  return new Promise((resolve, reject) => {
    let value = "";
    stdout.write(prompt);
    stdin.setRawMode(true);
    stdin.resume();
    const finish = (error?: Error) => {
      stdin.removeListener("data", onData);
      stdin.setRawMode(false);
      stdout.write("\n");
      if (error) reject(error);
      else resolve(value);
    };
    const onData = (chunk: Buffer) => {
      for (const character of chunk.toString("utf8")) {
        if (character === "\u0003") {
          finish(new Error("Operação cancelada."));
          return;
        }
        if (character === "\r" || character === "\n") {
          finish();
          return;
        }
        if (character === "\u007f" || character === "\b") {
          value = value.slice(0, -1);
        } else if (character >= " ") {
          value += character;
        }
      }
    };
    stdin.on("data", onData);
  });
}

function prompt(question: string): Promise<string> {
  if (!stdin.isTTY) {
    return Promise.reject(
      new Error("Execute em um terminal interativo para informar os dados."),
    );
  }
  const interface_ = createInterface({ input: stdin, output: stdout });
  return interface_.question(question).finally(() => interface_.close());
}

function parseApiBaseUrl(value: string): string {
  const url = new URL(value);
  if (
    url.protocol !== "https:" &&
    !(url.protocol === "http:" && ["localhost", "127.0.0.1"].includes(url.hostname))
  ) {
    throw new Error("A API deve usar HTTPS.");
  }
  return url.toString().replace(/\/+$/, "");
}

async function requestCharge(
  url: string,
  token: string,
  method: "GET" | "POST",
  idempotencyKey?: string,
  body?: Record<string, unknown>,
): Promise<ChargeResponse> {
  const headers = new Headers({ Authorization: `Bearer ${token}` });
  if (body) headers.set("Content-Type", "application/json");
  if (idempotencyKey) headers.set("Idempotency-Key", idempotencyKey);
  const response = await fetch(url, {
    method,
    headers,
    body: body ? JSON.stringify(body) : undefined,
    signal: AbortSignal.timeout(20_000),
  });
  let payload: unknown;
  try {
    payload = await response.json();
  } catch {
    throw new Error(`A API retornou uma resposta inválida (HTTP ${response.status}).`);
  }
  if (!response.ok) {
    const errorMessage =
      payload && typeof payload === "object" && "error" in payload &&
      typeof payload.error === "string"
        ? payload.error
        : `A API recusou a solicitação (HTTP ${response.status}).`;
    const chargeId =
      payload && typeof payload === "object" && "chargeId" in payload &&
      typeof payload.chargeId === "string"
        ? payload.chargeId
        : null;
    throw new Error(
      chargeId
        ? `${errorMessage} ID da cobrança: ${chargeId}. Consulte com --charge-id ${chargeId}.`
        : errorMessage,
    );
  }
  if (
    !payload ||
    typeof payload !== "object" ||
    !("chargeId" in payload) ||
    typeof payload.chargeId !== "string" ||
    !("paymentStatus" in payload) ||
    !isChargeStatus(payload.paymentStatus) ||
    !("amountCents" in payload) ||
    typeof payload.amountCents !== "number" ||
    !("pointOrderId" in payload) ||
    (payload.pointOrderId !== null &&
      typeof payload.pointOrderId !== "string") ||
    !("description" in payload) ||
    (payload.description !== null &&
      typeof payload.description !== "string")
  ) {
    throw new Error("A API retornou os dados da cobrança em formato inválido.");
  }
  return {
    chargeId: payload.chargeId,
    pointOrderId: payload.pointOrderId,
    paymentStatus: payload.paymentStatus,
    amountCents: payload.amountCents,
    description: payload.description,
  };
}

function formatAmount(amountCents: number): string {
  return new Intl.NumberFormat("pt-BR", {
    style: "currency",
    currency: "BRL",
  }).format(amountCents / 100);
}

async function waitForPayment(
  endpoint: string,
  token: string,
  initial: ChargeResponse,
): Promise<void> {
  let charge = initial;
  const deadline = Date.now() + terminalPollTimeoutMs;
  while (charge.paymentStatus === "PENDING" && Date.now() < deadline) {
    await new Promise((resolve) => setTimeout(resolve, terminalPollIntervalMs));
    try {
      charge = await requestCharge(
        `${endpoint}/${encodeURIComponent(charge.chargeId)}`,
        token,
        "GET",
      );
    } catch (error) {
      const reason =
        error instanceof Error ? ` ${error.message}` : "";
      throw new Error(
        `A consulta parou; a cobrança ${charge.chargeId} pode ser verificada com --charge-id ${charge.chargeId}.${reason}`,
      );
    }
    stdout.write(`\rStatus da maquininha: ${charge.paymentStatus}   `);
  }
  stdout.write("\n");
  if (charge.paymentStatus === "PAID") {
    stdout.write(`Pagamento confirmado: ${formatAmount(charge.amountCents)}.\n`);
  } else if (charge.paymentStatus === "PENDING") {
    stdout.write(
      `A cobrança ainda está pendente. ID para consultar depois: ${charge.chargeId}\n`,
    );
  } else {
    stdout.write(`Cobrança encerrada com status ${charge.paymentStatus}.\n`);
  }
}

async function run(): Promise<void> {
  if (process.argv.includes("--help")) {
    stdout.write(
      "Uso: npm run point:store-charge -- [--store-id ID] [--charge-id ID]\n",
    );
    return;
  }

  const token =
    process.env.KELPY_ACCESS_TOKEN?.trim() ||
    (await readSecret("Token de acesso do dono da loja (entrada oculta): ")).trim();
  if (!token) throw new Error("O token de acesso é obrigatório.");

  const apiBase = parseApiBaseUrl(
    process.env.KELPY_API_BASE_URL?.trim() || defaultApiBaseUrl,
  );
  const storeId =
    readOption("--store-id") ||
    process.env.KELPY_STORE_ID?.trim() ||
    (await prompt("ID da loja: ")).trim();
  if (!storeId) throw new Error("O ID da loja é obrigatório.");

  const endpoint =
    `${apiBase}/provider/stores/${encodeURIComponent(storeId)}` +
    "/mercadopago-point/charges";
  const chargeId = readOption("--charge-id");
  if (chargeId) {
    const charge = await requestCharge(
      `${endpoint}/${encodeURIComponent(chargeId)}`,
      token,
      "GET",
    );
    stdout.write(
      `Cobrança ${charge.chargeId}: ${formatAmount(charge.amountCents)} — ${charge.paymentStatus}\n`,
    );
    await waitForPayment(endpoint, token, charge);
    return;
  }

  const amountInput = (await prompt("Valor em reais (ex.: 25,90): ")).trim();
  const amountCents = parseStandalonePointChargeAmountToCents(amountInput);
  if (amountCents === null) {
    throw new Error("Valor inválido. Use de R$ 0,01 até R$ 100.000,00.");
  }
  const description =
    (await prompt("Descrição (opcional): ")).trim() || undefined;
  const confirmation = (
    await prompt(`Enviar ${formatAmount(amountCents)} à maquininha desta loja? (s/N): `)
  )
    .trim()
    .toLowerCase();
  if (confirmation !== "s") {
    stdout.write("Cobrança cancelada; nada foi enviado à maquininha.\n");
    return;
  }

  const charge = await requestCharge(
    endpoint,
    token,
    "POST",
    randomUUID(),
    { amountCents, ...(description ? { description } : {}) },
  );
  stdout.write(
    `Cobrança enviada à maquininha: ${formatAmount(charge.amountCents)}. ID: ${charge.chargeId}\n`,
  );
  await waitForPayment(endpoint, token, charge);
}

run().catch((error: unknown) => {
  stdout.write("\n");
  console.error(error instanceof Error ? error.message : "Falha na cobrança Point.");
  process.exitCode = 1;
});
