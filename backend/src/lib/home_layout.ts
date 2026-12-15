import { prisma } from './prisma';
import logger from './logger';

// Server-Driven UI: monta o payload da Home a partir dos blocos no banco.
// O app Flutter conhece apenas os tipos implementados no BlockRenderer; todo o
// conteúdo (categorias, rótulos, cores, banners, ordem) vem daqui.

export const LAYOUT_KEYS = {
  CLIENT: 'client_home',
  PROVIDER: 'provider_home',
} as const;

export type LayoutAudienceKey = keyof typeof LAYOUT_KEYS;

export type LayoutBlock = {
  id: string;
  type: string;
  order: number;
  enabled?: boolean;
  title: string | null;
  props: Record<string, unknown>;
  visibleWhen: Record<string, unknown>;
};

export type HomeLayoutPayload = {
  key: string;
  title: string;
  version: number;
  // `db` = veio do banco; `default` = layout padrão embutido (só as Homes);
  // `none` = tela sem layout cadastrado, o app usa a versão fixa em Dart.
  source: 'db' | 'default' | 'none';
  updatedAt: string | null;
  blocks: LayoutBlock[];
  document?: Record<string, unknown> | null;
};

/** Tipos conhecidos. O app ignora silenciosamente tipos não implementados. */
export const CLIENT_HOME_BLOCK_TYPES = [
  'destination',
  'route_summary',
  'ride_options',
  'payment_selector',
  'map_appearance',
  'banner',
] as const;

export const PROVIDER_HOME_BLOCK_TYPES = [
  'banner',
  'availability_toggle',
  'earnings_summary',
  'offer_feed',
  'offer_modal',
] as const;

export const HOME_BLOCK_TYPES = [
  ...CLIENT_HOME_BLOCK_TYPES,
  ...PROVIDER_HOME_BLOCK_TYPES.filter((type) => !CLIENT_HOME_BLOCK_TYPES.includes(type as typeof CLIENT_HOME_BLOCK_TYPES[number])),
] as const;

export const SCREEN_BLOCK_TYPES = [
  'screen_title',
  'text_block',
  'field',
  'select',
  'action_button',
  'list_row',
  'native_content',
  'store_hero',
  'store_categories',
  'store_catalog',
  'store_services',
  'store_availability',
  'banner',
  'spacer',
  'divider',
] as const;

/**
 * Limites dos blocos de formulário. O app valida na mesma faixa, para o painel
 * nunca aceitar algo que a tela não consiga desenhar.
 */
export const FIELD_LIMITS = {
  maxLength: { min: 1, max: 500, default: 120 },
  maxLines: { min: 1, max: 10, default: 1 },
  size: { min: 60, max: 200, default: 110 },
} as const;

/**
 * Faixas aceitas pelo bloco `offer_modal`. O painel e o app usam os mesmos
 * limites: um `mapFlex` fora da faixa quebraria o Column e deixaria a tela do
 * motorista sem mapa nem card.
 */
export const OFFER_MODAL_LIMITS = {
  mapFlex: { min: 1, max: 12, default: 4 },
  cardFlex: { min: 1, max: 12, default: 6 },
  declineWidth: { min: 60, max: 200, default: 110 },
  buttonHeight: { min: 40, max: 80, default: 54 },
} as const;

const CACHE_TTL_MS = 60_000;
const cache = new Map<string, { expiresAt: number; payload: HomeLayoutPayload }>();

export function invalidateLayoutCache(): void {
  cache.clear();
}

/** Layout padrão do passageiro: espelha o que já existe em client_home.dart. */
function defaultClientBlocks(): LayoutBlock[] {
  return [
    {
      id: 'default-destination',
      type: 'destination',
      order: 10,
      title: 'Para onde vamos?',
      props: { placeholder: 'Digite o destino', cta: 'Buscar locais' },
      visibleWhen: {},
    },
    {
      id: 'default-route-summary',
      type: 'route_summary',
      order: 20,
      title: 'Resumo da rota',
      props: { showDistance: true, showDuration: true },
      visibleWhen: { requiresDestination: true },
    },
    {
      id: 'default-ride-options',
      type: 'ride_options',
      order: 30,
      title: 'Escolha seu meio de transporte',
      props: {
        options: [
          { key: 'carro', label: 'Carro', icon: 'directions_car',           color: '#4B67CA', enabled: true },
          { key: 'moto', label: 'Moto', icon: 'two_wheeler', color: '#0B8F72', enabled: true },
        ],
        selectionHint: 'Preço calculado pela rota',
      },
      visibleWhen: { requiresDestination: true },
    },
    {
      id: 'default-payment-selector',
      type: 'payment_selector',
      order: 40,
      title: 'Forma de pagamento',
      props: {
        methods: [
          { key: 'PIX', label: 'PIX', icon: 'pix', enabled: true },
          { key: 'CARD', label: 'Cartão', icon: 'credit_card', enabled: true },
        ],
        defaultMethod: 'CARD',
      },
      visibleWhen: { requiresDestination: true },
    },
    {
      id: 'default-map-appearance',
      type: 'map_appearance',
      order: 50,
      title: 'Aparência do mapa',
      props: {
        originIcon: 'trip_origin_rounded',
        originColor: '#FF3D65',
        destinationIcon: 'flag_rounded',
        destinationColor: '#4B67CA',
        routeColor: '#FF3D65',
        routeWidth: 5,
      },
      visibleWhen: {},
    },
  ];
}

/** Layout padrão do motorista: mantém a Home atual com o toggle online. */
function defaultProviderBlocks(): LayoutBlock[] {
  return [
    {
      id: 'default-status-toggle',
      type: 'availability_toggle',
      order: 10,
      title: 'Disponibilidade',
      props: { onlineLabel: 'Ficar disponível', offlineLabel: 'Ficar indisponível' },
      visibleWhen: {},
    },
    {
      id: 'default-earnings',
      type: 'earnings_summary',
      order: 20,
      title: 'Ganhos de hoje',
      props: { showTrips: true, showAverage: true },
      visibleWhen: {},
    },
    {
      id: 'default-offers',
      type: 'offer_feed',
      order: 30,
      title: 'Chamadas por perto',
      props: { pollSeconds: 10, radiusKm: 20 },
      visibleWhen: { requiresAvailable: true },
    },
    {
      id: 'default-offer-modal',
      type: 'offer_modal',
      order: 40,
      title: 'Modal de oferta',
      // Card 60% / mapa 40% (6:4): o painel de valores e os botoes de
      // aceitar/recusar precisam caber sem ficarem sob a barra do sistema.
      props: {
        mapFlex: 4,
        cardFlex: 6,
        cardAtTop: false,
        declineWidth: 110,
        buttonHeight: 54,
        showFareCard: true,
        showFinancialSummary: true,
      },
      visibleWhen: {},
    },
  ];
}

export function defaultLayout(audience: LayoutAudienceKey): HomeLayoutPayload {
  const isClient = audience === 'CLIENT';
  return {
    key: LAYOUT_KEYS[audience],
    title: isClient ? 'Home do passageiro' : 'Home do motorista',
    version: 0,
    source: 'default',
    updatedAt: null,
    blocks: isClient ? defaultClientBlocks() : defaultProviderBlocks(),
  };
}

function asRecord(value: unknown): Record<string, unknown> {
  return value && typeof value === 'object' && !Array.isArray(value)
    ? (value as Record<string, unknown>)
    : {};
}

/**
 * Lê o layout de uma tela pelo `key`. Serve tanto as Homes (`client_home`,
 * `provider_home`) quanto qualquer outra tela.
 *
 * Telas sem layout no banco devolvem `blocks: []` com `source: 'none'`: o app
 * cai na versão fixa em Dart, que é o comportamento atual e não quebra nada.
 */
export async function getScreenLayout(
  key: string,
  audience?: LayoutAudienceKey,
  includeDisabled = false,
): Promise<HomeLayoutPayload> {
  const isHome = key === LAYOUT_KEYS.CLIENT || key === LAYOUT_KEYS.PROVIDER;
  if (isHome) {
    return getHomeLayout(key === LAYOUT_KEYS.CLIENT ? 'CLIENT' : 'PROVIDER', includeDisabled);
  }

  const cacheKey = includeDisabled ? `${key}:admin` : key;
  const cached = cache.get(cacheKey);
  if (cached && cached.expiresAt > Date.now()) return cached.payload;

  try {
    const layout = await prisma.homeLayout.findFirst({
      where: { key, active: true },
      include: {
        blocks: {
          ...(includeDisabled ? {} : { where: { enabled: true } }),
          orderBy: { order: 'asc' },
        },
      },
    });

    if (!layout || (layout.blocks.length === 0 && layout.document == null && !includeDisabled)) {
      return {
        key,
        title: key,
        version: 0,
        source: 'none',
        updatedAt: null,
        blocks: [],
      };
    }

    const payload: HomeLayoutPayload = {
      key: layout.key,
      title: layout.title,
      version: layout.version,
      source: 'db',
      updatedAt: layout.updatedAt.toISOString(),
      document: layout.document == null
        ? null
        : asRecord(layout.document),
      blocks: layout.blocks.map((block) => ({
        id: block.id,
        type: block.type,
        order: block.order,
        ...(includeDisabled ? { enabled: block.enabled } : {}),
        title: block.title,
        props: asRecord(block.props),
        visibleWhen: asRecord(block.visibleWhen),
      })),
    };
    cache.set(cacheKey, { expiresAt: Date.now() + CACHE_TTL_MS, payload });
    return payload;
  } catch (error) {
    logger.warn('screen layout indisponivel, usando padrao', {
      key,
      audience,
      error: error instanceof Error ? error.message : String(error),
    });
    return { key, title: key, version: 0, source: 'none', updatedAt: null, blocks: [] };
  }
}

/**
 * Lê o layout do banco. Nunca lança: qualquer falha (tabela ausente, erro de
 * rede, layout vazio) devolve o layout padrão para a Home nunca quebrar.
 */
export async function getHomeLayout(
  audience: LayoutAudienceKey,
  includeDisabled = false,
): Promise<HomeLayoutPayload> {
  const key = LAYOUT_KEYS[audience];
  const cacheKey = includeDisabled ? `${key}:admin` : key;
  const cached = cache.get(cacheKey);
  if (cached && cached.expiresAt > Date.now()) return cached.payload;

  try {
    const layout = await prisma.homeLayout.findFirst({
      where: { key, active: true, audience: { in: [audience, 'BOTH'] } },
      include: {
        blocks: {
          ...(includeDisabled ? {} : { where: { enabled: true } }),
          orderBy: { order: 'asc' },
        },
      },
    });

    if (!layout || (layout.blocks.length === 0 && !includeDisabled)) {
      return defaultLayout(audience);
    }

    const payload: HomeLayoutPayload = {
      key: layout.key,
      title: layout.title,
      version: layout.version,
      source: 'db',
      updatedAt: layout.updatedAt.toISOString(),
      document: layout.document == null
        ? null
        : asRecord(layout.document),
      blocks: layout.blocks.map((block) => ({
        id: block.id,
        type: block.type,
        order: block.order,
        ...(includeDisabled ? { enabled: block.enabled } : {}),
        title: block.title,
        props: asRecord(block.props),
        visibleWhen: asRecord(block.visibleWhen),
      })),
    };
    cache.set(cacheKey, { expiresAt: Date.now() + CACHE_TTL_MS, payload });
    return payload;
  } catch (error) {
    logger.warn('home layout indisponivel, usando padrao', {
      key,
      error: error instanceof Error ? error.message : String(error),
    });
    return defaultLayout(audience);
  }
}
