import { Prisma, PrismaClient } from '@prisma/client';

const prisma = new PrismaClient();

type Audience = 'CLIENT' | 'PROVIDER' | 'BOTH';
type SeedBlock = {
  type: string;
  title?: string;
  props?: Prisma.InputJsonObject;
  visibleWhen?: Prisma.InputJsonObject;
};

type SeedLayout = {
  key: string;
  title: string;
  audience: Audience;
  blocks: SeedBlock[];
};

const screens: Array<{ key: string; title: string; audience: Audience }> = [
  { key: 'login', title: 'Entrar na sua conta', audience: 'BOTH' },
  { key: 'register', title: 'Cadastro', audience: 'BOTH' },
  { key: 'client_profile', title: 'Perfil do passageiro', audience: 'CLIENT' },
  { key: 'client_history', title: 'Histórico do passageiro', audience: 'CLIENT' },
  { key: 'client_verification', title: 'Verificação do passageiro', audience: 'CLIENT' },
  { key: 'client_ride_status', title: 'Acompanhar corrida', audience: 'CLIENT' },
  { key: 'client_food', title: 'Comida por perto', audience: 'CLIENT' },
  { key: 'client_pharmacies', title: 'Farmácias', audience: 'CLIENT' },
  { key: 'client_rating', title: 'Avaliar corrida', audience: 'CLIENT' },
  { key: 'client_wallet', title: 'Carteira do passageiro', audience: 'CLIENT' },
  { key: 'client_card_registration', title: 'Cadastrar cartão', audience: 'CLIENT' },
  { key: 'client_notifications', title: 'Notificações', audience: 'CLIENT' },
  { key: 'provider_wallet', title: 'Carteira do motorista', audience: 'PROVIDER' },
  { key: 'provider_activity', title: 'Atividade do motorista', audience: 'PROVIDER' },
  { key: 'provider_settings', title: 'Ajustes do motorista', audience: 'PROVIDER' },
  { key: 'provider_verification', title: 'Verificação do motorista', audience: 'PROVIDER' },
  { key: 'provider_profile', title: 'Perfil do motorista', audience: 'PROVIDER' },
];

async function ensureLayout(input: SeedLayout): Promise<void> {
  const layout = await prisma.homeLayout.upsert({
    where: { key: input.key },
    create: {
      key: input.key,
      title: input.title,
      audience: input.audience,
      active: true,
      blocks: {
        create: input.blocks.map((block, index) => ({
          type: block.type,
          order: (index + 1) * 10,
          title: block.title ?? null,
          props: block.props ?? {},
          visibleWhen: block.visibleWhen ?? {},
        })),
      },
    },
    update: {},
  });
  console.log(`Layout disponível: ${layout.key} (v${layout.version})`);
}

async function main(): Promise<void> {
  await ensureLayout({
    key: 'client_home',
    title: 'Home do passageiro',
    audience: 'CLIENT',
    blocks: [
      {
        type: 'destination',
        title: 'Para onde vamos?',
        props: { placeholder: 'Digite o destino', cta: 'Buscar locais' },
      },
      {
        type: 'route_summary',
        title: 'Resumo da rota',
        props: { showDistance: true, showDuration: true },
        visibleWhen: { requiresDestination: true },
      },
      {
        type: 'ride_options',
        title: 'Escolha seu meio de transporte',
        props: {
          options: [
            { key: 'carro', label: 'Carro', icon: 'directions_car', color: '#1565C0', enabled: true },
            { key: 'moto', label: 'Moto', icon: 'two_wheeler', color: '#0B8F72', enabled: true },
          ],
          selectionHint: 'Preço calculado pela rota',
        },
        visibleWhen: { requiresDestination: true },
      },
      {
        type: 'payment_selector',
        title: 'Forma de pagamento',
        props: {
          methods: [
            { key: 'DIRECT', label: 'Direto', icon: 'cash', enabled: true },
            { key: 'PIX', label: 'Pix', icon: 'pix', enabled: true },
            { key: 'CARD', label: 'Cartão', icon: 'credit_card', enabled: true },
            { key: 'CASH', label: 'Dinheiro', icon: 'cash', enabled: true },
          ],
          defaultMethod: 'PIX',
        },
        visibleWhen: { requiresDestination: true },
      },
    ],
  });

  await ensureLayout({
    key: 'provider_home',
    title: 'Home do motorista',
    audience: 'PROVIDER',
    blocks: [
      {
        type: 'availability_toggle',
        title: 'Disponibilidade',
        props: { onlineLabel: 'Ficar disponível', offlineLabel: 'Ficar indisponível' },
      },
      {
        type: 'earnings_summary',
        title: 'Ganhos de hoje',
        props: { showTrips: true, showAverage: true },
      },
      {
        type: 'offer_feed',
        title: 'Chamadas por perto',
        props: { pollSeconds: 10, radiusKm: 20 },
        visibleWhen: { requiresAvailable: true },
      },
      {
        type: 'offer_modal',
        title: 'Modal de oferta',
        props: {
          mapFlex: 4,
          cardFlex: 6,
          cardAtTop: false,
          declineWidth: 110,
          buttonHeight: 54,
          showFareCard: true,
          showFinancialSummary: true,
        },
      },
    ],
  });

  for (const screen of screens) {
    await ensureLayout({
      ...screen,
      blocks: [
        { type: 'screen_title', title: screen.title },
        { type: 'native_content' },
      ],
    });
  }

  console.log(`Layouts verificados: ${screens.length + 2}`);
}

main()
  .catch((error) => {
    console.error('Falha ao semear layouts:', error);
    process.exitCode = 1;
  })
  .finally(async () => {
    await prisma.$disconnect();
  });
