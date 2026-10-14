import { readFile } from "node:fs/promises";
import { config } from "../lib/config";
import {
  PagBankAccountResponse,
  pagBankAccountInputSchema,
} from "../lib/pagbankAccount";
import { pagBankRequest } from "../lib/pagbank";
import { decryptPagBankSecret } from "../lib/pagbankEncryption";
import { prisma } from "../lib/prisma";

async function main(): Promise<void> {
  const inputPath = process.argv[2];
  if (!inputPath || inputPath === "--help") {
    console.log(
      "Uso: npm run pagbank:create-sandbox-account -- <arquivo-json>\n" +
        "O JSON deve conter type, email, person (name, birth_date, tax_id, " +
        "mother_name) e tos_acceptance (user_ip, date). SELLER também exige " +
        "business_category.\n" +
        "Use somente dados autorizados do titular e não versione o JSON. " +
        "A senha não é aceita nem criada por esse endpoint.",
    );
    process.exitCode = inputPath === "--help" ? 0 : 2;
    return;
  }
  if (!config.pagbankSandboxMode) {
    throw new Error("Criação de contas permitida somente no Sandbox.");
  }
  if (!config.pagbankPlatformAccessToken) {
    throw new Error("PAGBANK_PLATFORM_ACCESS_TOKEN não está configurado.");
  }

  const raw = await readFile(inputPath, "utf8");
  const parsed = pagBankAccountInputSchema.safeParse(JSON.parse(raw));
  if (!parsed.success) {
    throw new Error(
      `Dados da conta inválidos: ${parsed.error.issues
        .map((issue) => `${issue.path.join(".")}: ${issue.message}`)
        .join("; ")}`,
    );
  }
  const application = await prisma.pagBankPlatformApplication.findUnique({
    where: { id: "platform" },
  });
  if (!application) {
    throw new Error("Aplicação PagBank Connect não está configurada.");
  }

  const response = await pagBankRequest<PagBankAccountResponse>("/accounts", {
    method: "POST",
    headers: {
      "x-client-id": application.clientId,
      "x-client-secret": decryptPagBankSecret(
        application.clientSecretEncrypted,
      ),
    },
    body: parsed.data,
  });
  if (!response.id || !response.email || !response.type) {
    throw new Error("PagBank retornou uma resposta incompleta ao criar a conta.");
  }

  console.log(
    JSON.stringify(
      {
        created: true,
        sandbox: true,
        id: response.id,
        email: response.email,
        type: response.type,
        created_at: response.created_at,
        passwordCreated: false,
        nextStep:
          "Conclua a verificação cadastral e crie uma senha pelo fluxo oficial do PagBank.",
      },
      null,
      2,
    ),
  );
}

main()
  .catch((error: unknown) => {
    const message =
      error instanceof Error ? error.message : "Erro inesperado na criação.";
    console.error(message);
    process.exitCode = 1;
  })
  .finally(async () => {
    await prisma.$disconnect();
  });
