import { randomInt, randomUUID } from 'node:crypto';
import { createInterface } from 'node:readline/promises';
import { stdin, stdout } from 'node:process';
import Stripe from 'stripe';

type JsonObject = Record<string, unknown>;
type AuthResult = { token: string; user: { id: string } };
type ServiceResult = {
  id: string;
  status: string;
  paymentStatus: string;
  paymentMethod: 'CARD' | 'PIX';
  paymentIntentClientSecret?: string;
  startPin?: string;
  suggestedPrice: number;
  finalAmount: number;
};

const sandboxEnabled = process.env.STRIPE_SANDBOX_E2E === 'true';
const baseUrl = process.env.STRIPE_SANDBOX_API_URL?.replace(/\/+$/, '');
const stripeSecretKey = process.env.STRIPE_SANDBOX_SECRET_KEY;
const webhookSecret = process.env.STRIPE_SANDBOX_WEBHOOK_SECRET;
const isolatedEnvironmentConfirmed = process.env.STRIPE_SANDBOX_CONFIRM_ISOLATED_ENV === 'true';
let apiRoot: string;
let stripe: Stripe;

function requireConfiguration(): { apiUrl: URL; stripe: Stripe } {
  if (!sandboxEnabled) {
    throw new Error('Defina STRIPE_SANDBOX_E2E=true para habilitar testes que criam dados externos.');
  }
  if (!isolatedEnvironmentConfirmed) {
    throw new Error('Confirme o ambiente isolado definindo STRIPE_SANDBOX_CONFIRM_ISOLATED_ENV=true.');
  }
  if (!baseUrl || !stripeSecretKey?.startsWith('sk_test_') || !webhookSecret?.startsWith('whsec_')) {
    throw new Error('Informe STRIPE_SANDBOX_API_URL, STRIPE_SANDBOX_SECRET_KEY sk_test_ e STRIPE_SANDBOX_WEBHOOK_SECRET.');
  }

  const apiUrl = new URL(baseUrl);
  const hostname = apiUrl.hostname.toLowerCase();
  const localHost = ['localhost', '127.0.0.1', '::1', '[::1]'].includes(hostname);
  const testHost = /(?:test|staging|sandbox)/.test(hostname);
  if (apiUrl.username || apiUrl.password || apiUrl.search || apiUrl.hash) {
    throw new Error('A URL da API não pode conter credenciais, query string ou fragmento.');
  }
  if (!localHost && !testHost) {
    throw new Error('A URL da API deve apontar para localhost ou para um host de teste/staging/sandbox.');
  }
  if (!localHost && apiUrl.protocol !== 'https:') {
    throw new Error('Hosts remotos de teste devem usar HTTPS.');
  }
  return { apiUrl, stripe: new Stripe(stripeSecretKey) };
}

const prompts = createInterface({ input: stdin, output: stdout });

function pause(message: string): Promise<void> {
  return prompts.question(`${message}\nPressione Enter quando estiver pronto. `).then(() => undefined);
}

function sleep(ms: number): Promise<void> {
  return new Promise((resolve) => setTimeout(resolve, ms));
}

async function request<T>(path: string, options: {
  method?: string;
  token?: string;
  body?: JsonObject;
  rawBody?: string;
} = {}): Promise<T> {
  const headers: Record<string, string> = {};
  if (options.token) headers.authorization = `Bearer ${options.token}`;
  if (options.body || options.rawBody) headers['content-type'] = 'application/json';
  const response = await fetch(`${apiRoot}${path}`, {
    method: options.method ?? 'GET',
    headers,
    ...(options.rawBody
      ? { body: options.rawBody }
      : options.body
        ? { body: JSON.stringify(options.body) }
        : {}),
  });
  const text = await response.text();
  if (!response.ok) {
    let detail = text;
    try {
      const parsed = JSON.parse(text) as { error?: string };
      detail = parsed.error ?? text;
    } catch {
      // Keep the server response text when it is not JSON.
    }
    throw new Error(`${options.method ?? 'GET'} ${path} retornou HTTP ${response.status}: ${detail}`);
  }
  return (text ? JSON.parse(text) : undefined) as T;
}

async function deliverSignedStripeEvent(type: string, data: unknown, account?: string): Promise<void> {
  const event = {
    id: `evt_sandbox_${randomUUID().replaceAll('-', '')}`,
    object: 'event',
    created: Math.floor(Date.now() / 1000),
    type,
    ...(account ? { account } : {}),
    data: { object: data },
  };
  const rawBody = JSON.stringify(event);
  const signature = stripe.webhooks.generateTestHeaderString({
    payload: rawBody,
    secret: webhookSecret!,
  });
  for (let attempt = 1; attempt <= 4; attempt++) {
    const response = await fetch(`${apiRoot}/payments/webhooks/stripe`, {
      method: 'POST',
      headers: { 'content-type': 'application/json', 'stripe-signature': signature },
      body: rawBody,
    });
    if (response.ok) return;
    const text = await response.text();
    if (response.status !== 503 || attempt === 4) {
      throw new Error(`Webhook ${type} retornou HTTP ${response.status}: ${text}`);
    }
    await sleep(2_000);
  }
}

async function until<T>(
  description: string,
  read: () => Promise<T>,
  ready: (value: T) => boolean,
  timeoutMs = 10 * 60_000,
): Promise<T> {
  const deadline = Date.now() + timeoutMs;
  let latest: T;
  do {
    latest = await read();
    if (ready(latest)) return latest;
    await sleep(3_000);
  } while (Date.now() < deadline);
  throw new Error(`Tempo esgotado aguardando: ${description}`);
}

async function registerUser(name: string, phone?: string): Promise<AuthResult> {
  const email = `stripe-sandbox-${randomUUID()}@example.test`;
  return request<AuthResult>('/auth/register', {
    method: 'POST',
    body: { name, email, ...(phone ? { phone } : {}), password: `Sandbox-${randomUUID()}-Aa1` },
  });
}

function idFromClientSecret(clientSecret: string): string {
  const marker = clientSecret.indexOf('_secret_');
  if (marker < 0) throw new Error('Stripe não retornou um client secret válido.');
  return clientSecret.slice(0, marker);
}

async function waitForConnectedAccount(token: string): Promise<JsonObject> {
  const deadline = Date.now() + 120_000;
  let status: JsonObject = {};
  do {
    status = await request<JsonObject>('/payments/connect/status', { token });
    if (status.transfersEnabled === true && status.detailsSubmitted === true) return status;
    const requirementsDue = Array.isArray(status.requirementsDue)
      ? status.requirementsDue.filter((requirement): requirement is string => typeof requirement === 'string')
      : [];
    if (requirementsDue.length > 0) {
      throw new Error(`Stripe Connect ainda exige dados do motorista: ${requirementsDue.join('; ')}`);
    }
    await sleep(3_000);
  } while (Date.now() < deadline);
  throw new Error(`Stripe Connect não habilitou transferências após 2 minutos. Status: ${JSON.stringify(status)}`);
}

async function prepareConnectedDriver(): Promise<{ token: string; stripeAccountId: string }> {
  console.log('\n[1/6] Criando conta de motorista e conectando o Stripe Connect');
  const phone = `+55119${randomInt(0, 100_000_000).toString().padStart(8, '0')}`;
  const driver = await registerUser('Motorista Sandbox', phone);
  const providerProfile = await request<{ token: string }>('/providers/become', {
    method: 'POST',
    token: driver.token,
    body: { bio: 'Conta automatizada de teste Stripe', serviceAreaRadiusKm: 20 },
  });
  await request<JsonObject>('/payments/connect/onboard', {
    method: 'POST',
    token: providerProfile.token,
    body: {
      givenName: 'Motorista',
      surname: 'Sandbox',
      dateOfBirth: '1990-01-01',
      politicalExposure: 'none',
      cpf: '52998224725',
      address: {
        line1: 'Rua de Teste',
        number: '123',
        city: 'São Paulo',
        state: 'SP',
        postalCode: '01001000',
      },
      bank: {
        bankCode: '110',
        branchNumber: '0000',
        accountNumber: '000123',
        accountDigit: '4',
      },
      consent: true,
    },
  });
  console.log('Dados sintéticos do motorista enviados pelo endpoint de onboarding dentro do app.');
  await waitForConnectedAccount(providerProfile.token);
  const provider = await request<{ stripeAccountId?: string }>('/providers/me', { token: providerProfile.token });
  if (!provider.stripeAccountId) throw new Error('O motorista não ficou vinculado a uma conta Stripe Connect.');
  return { token: providerProfile.token, stripeAccountId: provider.stripeAccountId };
}

async function prepareCard(clientToken: string, clientUserId: string): Promise<void> {
  const setup = await request<{ setupIntentClientSecret: string }>('/payments/cards/setup-intent', {
    method: 'POST',
    token: clientToken,
    body: { consent: true },
  });
  const setupIntentId = idFromClientSecret(setup.setupIntentClientSecret);
  const setupIntent = await stripe.setupIntents.confirm(setupIntentId, {
    payment_method: 'pm_card_visa',
  });
  if (setupIntent.status !== 'succeeded') {
    throw new Error(`SetupIntent de teste terminou com status ${setupIntent.status}.`);
  }
  if (setupIntent.metadata?.user_id !== clientUserId) {
    throw new Error('O SetupIntent confirmado não pertence ao passageiro de teste.');
  }
  await deliverSignedStripeEvent('setup_intent.succeeded', setupIntent);
}

async function createRide(clientToken: string, paymentMethod: 'CARD' | 'PIX'): Promise<ServiceResult> {
  const ride = await request<ServiceResult>('/services', {
    method: 'POST',
    token: clientToken,
    body: {
      title: `Corrida sandbox ${paymentMethod}`,
      category: 'moto',
      originAddress: 'Praça Brasil, Imperatriz - MA',
      originLat: -5.5262,
      originLng: -47.4797,
      destAddress: 'Centro, Imperatriz - MA',
      destLat: -5.5182,
      destLng: -47.4752,
      paymentMethod,
    },
  });

  return ride;
}

async function completeRide(
  ride: ServiceResult,
  clientToken: string,
  driverToken: string,
): Promise<void> {
  if (!ride.startPin || !Number.isFinite(Number(ride.suggestedPrice))) {
    throw new Error('A corrida não retornou PIN ou preço necessário para o cenário de teste.');
  }
  await until(`corrida ${ride.id} pronta para oferta`, async () =>
    request<ServiceResult>(`/services/${ride.id}`, { token: clientToken }),
  (current) => current.status === 'PENDING' || current.status === 'OFFERED');

  const offer = await request<{ id: string }>(`/services/${ride.id}/offers`, {
    method: 'POST',
    token: driverToken,
    body: { price: Number(ride.suggestedPrice), message: 'Oferta automatizada de teste' },
  });
  await request(`/services/offers/${offer.id}/accept-provider`, {
    method: 'POST',
    token: driverToken,
    body: {},
  });
  if (ride.paymentMethod === 'CARD') {
    await until(`pré-autorização do cartão na plataforma para a corrida ${ride.id}`, async () =>
      request<ServiceResult>(`/services/${ride.id}`, { token: clientToken }),
    (current) => current.status === 'ACCEPTED' && current.paymentStatus === 'AUTHORIZED');
  }
  await request('/providers/location', {
    method: 'POST',
    token: driverToken,
    body: { lat: -5.5262, lng: -47.4797 },
  });
  await request(`/services/${ride.id}/status`, {
    method: 'POST',
    token: driverToken,
    body: { status: 'ARRIVED', lat: -5.5262, lng: -47.4797 },
  });
  await request(`/services/${ride.id}/status`, {
    method: 'POST',
    token: driverToken,
    body: { status: 'IN_PROGRESS', pin: ride.startPin },
  });
  await request(`/services/${ride.id}/status`, {
    method: 'POST',
    token: driverToken,
    body: { status: 'COMPLETED' },
  });
}

async function paymentIntentForRide(serviceId: string): Promise<Stripe.PaymentIntent> {
  const intent = await until(`pagamento Stripe da corrida ${serviceId}`, () => findRideIntent(serviceId),
    (latest) => latest !== null);
  if (!intent) throw new Error(`Pagamento Stripe da corrida ${serviceId} não encontrado.`);
  return intent;
}

async function findRideIntent(serviceId: string): Promise<Stripe.PaymentIntent | null> {
  const intents = await stripe.paymentIntents.list({ limit: 100 });
  return intents.data.find((intent) => intent.metadata.service_id === serviceId) ?? null;
}

async function verifyTransfer(
  intent: Stripe.PaymentIntent,
  stripeAccountId: string,
  applicationFeeCents: number,
): Promise<void> {
  if (intent.application_fee_amount) {
    throw new Error(`A cobrança ${intent.id} não deveria reter application fee; o fee é apurado na transferência.`);
  }
  const chargeId = typeof intent.latest_charge === 'string'
    ? intent.latest_charge
    : intent.latest_charge?.id;
  if (!chargeId) throw new Error(`PaymentIntent ${intent.id} não possui charge.`);
  const serviceId = intent.metadata.service_id;
  const expectedTransferCents = Math.max(0, intent.amount_received - Math.min(intent.amount_received, applicationFeeCents));
  if (expectedTransferCents < 50) {
    throw new Error(`Valor transferível da cobrança ${intent.id} é inferior ao mínimo.`);
  }
  const transfer = await until(`transferência da corrida ${serviceId} ao motorista`, async () => {
    const transfers = await stripe.transfers.list({ transfer_group: `ride_${serviceId}`, limit: 100 });
    return transfers.data.find((item) => item.source_transaction === chargeId) ?? null;
  }, (latest) => latest !== null);
  if (!transfer) throw new Error(`Transferência da corrida ${serviceId} não foi encontrada.`);
  const destination = typeof transfer.destination === 'string' ? transfer.destination : transfer.destination?.id;
  if (
    destination !== stripeAccountId ||
    transfer.amount !== expectedTransferCents ||
    transfer.currency !== intent.currency
  ) {
    throw new Error(`Transferência ${transfer.id} tem destino ou valor diferente do esperado.`);
  }
}

async function runCardScenario(
  clientToken: string,
  clientUserId: string,
  driverToken: string,
  stripeAccountId: string,
  applicationFeeCents: number,
): Promise<void> {
  console.log('\n[2/6] Cadastrando cartão de teste');
  await prepareCard(clientToken, clientUserId);

  console.log('\n[3/6] Criando e concluindo viagem com cartão');
  const ride = await createRide(clientToken, 'CARD');
  await completeRide(ride, clientToken, driverToken);
  await until(`pagamento com cartão da corrida ${ride.id}`, async () =>
    request<ServiceResult>(`/services/${ride.id}`, { token: clientToken }),
  (current) => current.paymentStatus === 'PAID');
  const intent = await paymentIntentForRide(ride.id);
  await verifyTransfer(intent, stripeAccountId, applicationFeeCents);
}

async function runPixScenario(
  clientToken: string,
  driverToken: string,
  stripeAccountId: string,
  applicationFeeCents: number,
): Promise<void> {
  console.log('\n[4/6] Criando e concluindo viagem com Pix');
  const ride = await createRide(clientToken, 'PIX');
  await completeRide(ride, clientToken, driverToken);

  console.log('\n[5/6] Gerando cobrança Pix e aguardando confirmação do comprador de teste');
  const checkout = await request<{
    paymentStatus: string;
    pix?: { ticketUrl?: string; qrCode?: string };
  }>(`/payments/checkout/${ride.id}`, {
    method: 'POST',
    token: clientToken,
    body: {},
  });
  const paymentUrl = checkout.pix?.ticketUrl;
  if (paymentUrl) {
    console.log(`Abra o checkout Pix de teste: ${requireStripeUrl(paymentUrl, ['pay.stripe.com', 'checkout.stripe.com'])}`);
  }
  else if (checkout.pix?.qrCode) console.log(`Código Pix de teste: ${checkout.pix.qrCode}`);
  else throw new Error('Stripe não retornou as instruções Pix para a corrida.');
  await pause('Pague o Pix usando a conta compradora de teste da Stripe.');

  const maybeIntent = await until(`confirmação Pix da corrida ${ride.id}`, async () => {
    const latest = await findRideIntent(ride.id);
    return latest?.status === 'succeeded' ? latest : null;
  }, (latest) => latest !== null);
  if (!maybeIntent) throw new Error(`Pagamento Pix da corrida ${ride.id} não foi confirmado.`);
  const intent = maybeIntent;
  await deliverSignedStripeEvent('payment_intent.succeeded', intent);
  await until(`corrida Pix ${ride.id} marcada como paga`, async () =>
    request<ServiceResult>(`/services/${ride.id}`, { token: clientToken }),
  (current) => current.paymentStatus === 'PAID');
  await verifyTransfer(intent, stripeAccountId, applicationFeeCents);
}

async function main(): Promise<void> {
  const configured = requireConfiguration();
  apiRoot = configured.apiUrl.toString().replace(/\/+$/, '');
  stripe = configured.stripe;
  const publicConfig = await request<{
    provider: string;
    mode: string;
    pixEnabled: boolean;
    applicationFeeCents: number;
  }>('/payments/public-config');
  if (
    publicConfig.provider !== 'stripe' ||
    publicConfig.mode !== 'test' ||
    !publicConfig.pixEnabled
  ) {
    throw new Error('A API deve estar com Stripe test mode e Pix habilitado.');
  }
  if (publicConfig.applicationFeeCents < 0) {
    throw new Error('A taxa da plataforma configurada na API é inválida.');
  }

  const driver = await prepareConnectedDriver();
  const client = await registerUser('Passageiro Sandbox');
  await runCardScenario(
    client.token,
    client.user.id,
    driver.token,
    driver.stripeAccountId,
    publicConfig.applicationFeeCents,
  );
  await runPixScenario(client.token, driver.token, driver.stripeAccountId, publicConfig.applicationFeeCents);
  console.log('\n[6/6] Cartão, Pix, taxa da plataforma e transferências pós-corrida ao motorista validados.');
}

main()
  .catch((error: unknown) => {
    const message = error instanceof Error ? error.message : 'Erro desconhecido na suíte Stripe sandbox.';
    console.error(`\nFalha na suíte Stripe sandbox: ${message}`);
    process.exitCode = 1;
  })
  .finally(() => prompts.close());
