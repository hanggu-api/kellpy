import { readFile } from "node:fs/promises";
import { stdout } from "node:process";

const defaultApiBaseUrl =
  "https://uber-backend.carrobomebarato.workers.dev/api/v1";
type JsonObject = Record<string, unknown>;

function readOption(name: string): string | undefined {
  const index = process.argv.indexOf(name);
  if (index < 0) return undefined;
  const value = process.argv[index + 1]?.trim();
  if (!value || value.startsWith("--")) {
    throw new Error(`Informe um valor válido após ${name}.`);
  }
  return value;
}

function requiredOption(name: string): string {
  const value = readOption(name);
  if (!value) throw new Error(`Informe ${name}.`);
  return value;
}

function parsePositiveInteger(value: string, option: string): number {
  if (!/^[1-9]\d*$/.test(value)) {
    throw new Error(`${option} deve ser um inteiro positivo.`);
  }
  return Number(value);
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

async function readJsonFile(path: string): Promise<JsonObject> {
  let value: unknown;
  try {
    value = JSON.parse(await readFile(path, "utf8")) as unknown;
  } catch (error) {
    throw new Error(`Não foi possível ler o JSON em ${path}: ${
      error instanceof Error ? error.message : "arquivo inválido"
    }`);
  }
  if (!value || typeof value !== "object" || Array.isArray(value)) {
    throw new Error(`O arquivo ${path} deve conter um objeto JSON.`);
  }
  return value as JsonObject;
}

async function requestAdminApi(
  apiBase: string,
  token: string,
  path: string,
  method: "GET" | "POST" | "PUT" | "DELETE",
  body?: JsonObject,
): Promise<unknown> {
  const response = await fetch(`${apiBase}${path}`, {
    method,
    headers: {
      Authorization: `Bearer ${token}`,
      ...(body ? { "Content-Type": "application/json" } : {}),
    },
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
    const message =
      payload && typeof payload === "object" && "error" in payload &&
      typeof payload.error === "string"
        ? payload.error
        : `A API recusou a solicitação (HTTP ${response.status}).`;
    throw new Error(message);
  }
  return payload;
}

function printJson(value: unknown): void {
  stdout.write(`${JSON.stringify(value, null, 2)}\n`);
}

function printHelp(): void {
  stdout.write(
    [
      "Uso:",
      "  npm run ride:cancellation-policy -- show",
      "  npm run ride:cancellation-policy -- list-scopes",
      "  npm run ride:cancellation-policy -- set-global --expected-version N --policy-file policy.json",
      "  npm run ride:cancellation-policy -- create-scope --scope-file scope.json",
      "  npm run ride:cancellation-policy -- update-scope --id ID --expected-version N --scope-file scope.json",
      "  npm run ride:cancellation-policy -- deactivate-scope --id ID --expected-version N",
      "",
      "A política deve conter todos os campos; o arquivo de escopo contém name, priority, geofence e policy.",
      "Use GeoJSON Polygon ou MultiPolygon, coordenadas [longitude, latitude] e anéis fechados.",
      "Quando áreas se sobrepõem, a de maior priority é aplicada.",
      "Autenticação: KELPY_ACCESS_TOKEN de um administrador. API: KELPY_API_BASE_URL (opcional).",
    ].join("\n") + "\n",
  );
}

async function run(): Promise<void> {
  const command = process.argv[2];
  if (command === "--help" || command === "help" || !command) {
    printHelp();
    return;
  }
  const token = process.env.KELPY_ACCESS_TOKEN?.trim();
  if (!token) throw new Error("Defina KELPY_ACCESS_TOKEN com um token de administrador.");
  const apiBase = parseApiBaseUrl(
    process.env.KELPY_API_BASE_URL?.trim() || defaultApiBaseUrl,
  );
  const endpoint = "/admin/ride-cancellation-policy";

  if (command === "show") {
    const [policy, scopes] = await Promise.all([
      requestAdminApi(apiBase, token, endpoint, "GET"),
      requestAdminApi(apiBase, token, `${endpoint}/scopes`, "GET"),
    ]);
    printJson({ policy, scopes });
    return;
  }
  if (command === "list-scopes") {
    printJson(await requestAdminApi(apiBase, token, `${endpoint}/scopes`, "GET"));
    return;
  }
  if (command === "set-global") {
    const policy = await readJsonFile(requiredOption("--policy-file"));
    policy.expectedVersion = parsePositiveInteger(
      requiredOption("--expected-version"),
      "--expected-version",
    );
    printJson(await requestAdminApi(apiBase, token, endpoint, "PUT", policy));
    return;
  }
  if (command === "create-scope") {
    const scope = await readJsonFile(requiredOption("--scope-file"));
    printJson(await requestAdminApi(apiBase, token, `${endpoint}/scopes`, "POST", scope));
    return;
  }
  if (command === "update-scope") {
    const id = encodeURIComponent(requiredOption("--id"));
    const scope = await readJsonFile(requiredOption("--scope-file"));
    scope.expectedVersion = parsePositiveInteger(
      requiredOption("--expected-version"),
      "--expected-version",
    );
    printJson(await requestAdminApi(apiBase, token, `${endpoint}/scopes/${id}`, "PUT", scope));
    return;
  }
  if (command === "deactivate-scope") {
    const id = encodeURIComponent(requiredOption("--id"));
    const expectedVersion = parsePositiveInteger(
      requiredOption("--expected-version"),
      "--expected-version",
    );
    const query = new URLSearchParams({ expectedVersion: String(expectedVersion) });
    printJson(await requestAdminApi(
      apiBase,
      token,
      `${endpoint}/scopes/${id}?${query}`,
      "DELETE",
    ));
    return;
  }
  throw new Error(`Comando desconhecido: ${command}. Use --help para ver as opções.`);
}

run().catch((error: unknown) => {
  console.error(error instanceof Error ? error.message : "Falha na configuração de cancelamento.");
  process.exitCode = 1;
});
