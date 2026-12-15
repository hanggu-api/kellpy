export type ScreenAudience =
  | "PUBLIC"
  | "CLIENT"
  | "PROVIDER"
  | "STORE_OWNER"
  | "DELIVERY_DRIVER";
export type ScreenRole = Exclude<ScreenAudience, "PUBLIC">;

export type ScreenDefinition = {
  key: string;
  title: string;
  audience: ScreenAudience;
  allowedRoles?: readonly ScreenRole[];
  publicRead: boolean;
  actions: readonly string[];
  bindings?: readonly string[];
  nativeContentRequired?: boolean;
  layoutSlots?: readonly string[];
  requiredLayoutSlots?: readonly string[];
  fallbackPolicy?: "local_safe" | "unavailable";
};

export type ScreenManifest = {
  schemaVersion: number;
  key: string;
  title: string;
  audience: ScreenAudience;
  actions: readonly string[];
  bindings: readonly string[];
  nativeSlots: readonly string[];
  requiredNativeSlots: readonly string[];
  fallbackPolicy: "local_safe" | "unavailable";
};

export const LAYOUT_SCHEMA_VERSION = 3;
export const LAYOUT_MIN_APP_VERSION = "1.1.0";

export const HOME_LAYOUT_NODE_TYPES = [
  "column",
  "row",
  "stack",
  "scroll_view",
  "padding",
  "container",
  "expanded",
  "positioned",
  "safe_area",
  "spacer",
  "divider",
  "text",
  "native_slot",
] as const;

export const HOME_LAYOUT_NATIVE_SLOTS = [
  "map",
  "destination",
  "destination_search",
  "route_summary",
  "ride_options",
  "payment_selector",
  "ride_preferences",
  "ride_actions",
  "destination_panel",
  "notifications",
  "bottom_navigation",
] as const;

export const SCREEN_LAYOUT_NATIVE_SLOTS = ["native_content"] as const;

export const REQUIRED_CLIENT_HOME_SLOTS = [
  "map",
  "destination",
  "destination_search",
  "route_summary",
  "ride_options",
  "payment_selector",
  "ride_preferences",
  "ride_actions",
  "destination_panel",
  "notifications",
  "bottom_navigation",
] as const;

export const SCREEN_REGISTRY = [
  {
    key: "login",
    title: "Entrar na sua conta",
    audience: "PUBLIC",
    publicRead: true,
    actions: [
      "auth.login",
      "auth.login.google",
      "auth.login.apple",
      "navigation.register",
    ],
  },
  {
    key: "register",
    title: "Cadastro",
    audience: "PUBLIC",
    publicRead: true,
    actions: ["auth.register", "navigation.login"],
    nativeContentRequired: true,
  },
  {
    key: "public_home",
    title: "Início",
    audience: "PUBLIC",
    publicRead: true,
    actions: ["navigation.login", "navigation.register"],
  },
  {
    key: "public_ride_tracking",
    title: "Acompanhar viagem compartilhada",
    audience: "PUBLIC",
    publicRead: true,
    actions: [],
    nativeContentRequired: true,
  },
  {
    key: "store_cart",
    title: "Sacola",
    audience: "PUBLIC",
    publicRead: true,
    actions: ["navigation.client.home"],
    nativeContentRequired: true,
  },
  {
    key: "store_public_home",
    title: "Lojas",
    audience: "PUBLIC",
    publicRead: true,
    actions: [],
    bindings: ["store.name", "store.description", "store.products"],
  },
  {
    key: "client_home",
    title: "Início do passageiro",
    audience: "CLIENT",
    publicRead: false,
    actions: [],
    layoutSlots: [...REQUIRED_CLIENT_HOME_SLOTS],
    requiredLayoutSlots: [...REQUIRED_CLIENT_HOME_SLOTS],
  },
  {
    key: "provider_home",
    title: "Início do motorista",
    audience: "PROVIDER",
    publicRead: false,
    actions: [],
  },
  {
    key: "client_explore",
    title: "Explorar",
    audience: "CLIENT",
    publicRead: false,
    actions: ["navigation.client.home"],
  },
  {
    key: "client_favorites",
    title: "Favoritos",
    audience: "CLIENT",
    publicRead: false,
    actions: ["navigation.client.home", "navigation.client.profile"],
  },
  {
    key: "client_favorite_drivers",
    title: "Motoristas favoritos",
    audience: "CLIENT",
    publicRead: false,
    actions: ["navigation.client.home"],
  },
  {
    key: "client_trusted_contacts",
    title: "Contatos de confiança",
    audience: "CLIENT",
    publicRead: false,
    actions: ["navigation.client.profile"],
  },
  {
    key: "client_store_orders",
    title: "Pedidos",
    audience: "CLIENT",
    publicRead: false,
    actions: ["navigation.client.home"],
    layoutSlots: [
      "store_order_status",
      "store_order_summary",
      "store_profile",
      "store_order_conversations",
      "store_order_details",
    ],
    requiredLayoutSlots: [
      "store_order_status",
      "store_order_summary",
      "store_profile",
      "store_order_conversations",
      "store_order_details",
    ],
  },
  {
    key: "client_card_payment",
    title: "Pagamento da viagem",
    audience: "CLIENT",
    publicRead: false,
    actions: ["navigation.client.home"],
    nativeContentRequired: true,
  },
  {
    key: "client_payment_methods",
    title: "Cartões de pagamento",
    audience: "CLIENT",
    publicRead: false,
    actions: ["navigation.client.home"],
    nativeContentRequired: true,
  },
  {
    key: "client_ride_details",
    title: "Detalhes da viagem",
    audience: "CLIENT",
    publicRead: false,
    actions: ["ride.cancel", "ride.review", "navigation.client.home"],
    nativeContentRequired: true,
  },
  {
    key: "client_profile",
    title: "Perfil do passageiro",
    audience: "CLIENT",
    publicRead: false,
    actions: [
      "client.profile.update",
      "client.password.change",
      "client.support.create",
      "auth.logout",
      "navigation.client.home",
      "navigation.client.history",
      "navigation.client.notifications",
      "navigation.client.verification",
      "navigation.client.food",
      "navigation.client.pharmacies",
    ],
  },
  {
    key: "client_history",
    title: "Histórico do passageiro",
    audience: "CLIENT",
    publicRead: false,
    actions: ["navigation.client.home", "navigation.client.profile"],
    bindings: ["history.count", "history.hasTrips"],
  },
  {
    key: "client_verification",
    title: "Verificação do passageiro",
    audience: "CLIENT",
    publicRead: false,
    actions: [
      "verification.client.start_liveness",
      "navigation.client.home",
      "navigation.client.profile",
    ],
  },
  {
    key: "client_ride_status",
    title: "Acompanhar corrida",
    audience: "CLIENT",
    publicRead: false,
    actions: ["ride.cancel", "ride.review", "navigation.client.home"],
    layoutSlots: [
      "ride_map",
      "ride_status_panel",
      "ride_pickup_photo",
      "ride_chat",
    ],
    requiredLayoutSlots: ["ride_map", "ride_status_panel", "ride_chat"],
  },
  {
    key: "client_ride_chat",
    title: "Chat da corrida",
    audience: "CLIENT",
    publicRead: false,
    actions: [],
    layoutSlots: [
      "ride_chat_header",
      "ride_chat_messages",
      "ride_chat_composer",
    ],
    requiredLayoutSlots: [
      "ride_chat_header",
      "ride_chat_messages",
      "ride_chat_composer",
    ],
  },
  {
    key: "storefront",
    title: "Loja",
    audience: "PUBLIC",
    publicRead: true,
    actions: [],
    bindings: [
      "store.name",
      "store.description",
      "store.products",
      "store.services",
      "store.availability",
    ],
  },
  {
    key: "client_food",
    title: "Comida por perto",
    audience: "CLIENT",
    publicRead: false,
    actions: [
      "food.search",
      "food.filter",
      "food.open_place",
      "navigation.client.home",
    ],
  },
  {
    key: "client_pharmacies",
    title: "Farmácias",
    audience: "CLIENT",
    publicRead: false,
    actions: [
      "pharmacy.search_medicine",
      "pharmacy.select_medicine",
      "pharmacy.order_whatsapp",
      "navigation.client.home",
    ],
  },
  {
    key: "client_beauty",
    title: "Beleza e estética",
    audience: "CLIENT",
    publicRead: false,
    actions: [
      "beauty.search",
      "beauty.filter",
      "beauty.open_place",
      "navigation.client.home",
    ],
  },
  {
    key: "client_beauty_store",
    title: "Estabelecimento de beleza",
    audience: "CLIENT",
    publicRead: false,
    actions: [
      "beauty.open_service",
      "beauty.start_booking",
      "navigation.client.beauty",
    ],
    bindings: ["store.name", "store.description", "store.services"],
  },
  {
    key: "client_beauty_booking",
    title: "Agendar serviço",
    audience: "CLIENT",
    publicRead: false,
    actions: [
      "beauty.booking.submit",
      "navigation.client.beauty",
    ],
    nativeContentRequired: true,
  },
  {
    key: "client_rating",
    title: "Avaliar corrida",
    audience: "CLIENT",
    publicRead: false,
    actions: ["ride.rating.submit", "navigation.client.home"],
  },
  {
    key: "client_wallet",
    title: "Carteira do passageiro",
    audience: "CLIENT",
    publicRead: false,
    actions: ["wallet.card.add", "navigation.client.home"],
    bindings: ["wallet.cards.count", "wallet.cards.hasSavedCard"],
  },
  {
    key: "client_card_registration",
    title: "Cadastrar cartão",
    audience: "CLIENT",
    publicRead: false,
    actions: [],
    nativeContentRequired: true,
  },
  {
    key: "client_notifications",
    title: "Notificações",
    audience: "CLIENT",
    publicRead: false,
    actions: [
      "notifications.read_all",
      "notifications.filter",
      "navigation.client.home",
    ],
  },
  {
    key: "provider_wallet",
    title: "Carteira do motorista",
    audience: "PROVIDER",
    publicRead: false,
    actions: [
      "navigation.provider.home",
      "navigation.provider.activity",
      "navigation.provider.settings",
    ],
    bindings: ["provider.name", "provider.available", "provider.activeTab"],
  },
  {
    key: "provider_network",
    title: "Rede de motoristas",
    audience: "PROVIDER",
    publicRead: false,
    actions: ["navigation.provider.home"],
    layoutSlots: [
      "provider_network_header",
      "provider_network_navigation",
      "native_content",
    ],
    requiredLayoutSlots: [
      "provider_network_header",
      "provider_network_navigation",
      "native_content",
    ],
  },
  {
    key: "provider_notifications",
    title: "Notificações do motorista",
    audience: "PROVIDER",
    publicRead: false,
    actions: [
      "notifications.read_all",
      "notifications.filter",
      "navigation.provider.home",
    ],
  },
  {
    key: "provider_ride_chat",
    title: "Chat da corrida",
    audience: "PROVIDER",
    publicRead: false,
    actions: [],
    layoutSlots: [
      "ride_chat_header",
      "ride_chat_messages",
      "ride_chat_composer",
    ],
    requiredLayoutSlots: [
      "ride_chat_header",
      "ride_chat_messages",
      "ride_chat_composer",
    ],
  },
  {
    key: "provider_rating",
    title: "Avaliar passageiro",
    audience: "PROVIDER",
    publicRead: false,
    actions: ["navigation.provider.home"],
    nativeContentRequired: true,
  },
  {
    key: "provider_storefront",
    title: "Painel do estabelecimento",
    audience: "PROVIDER",
    allowedRoles: ["STORE_OWNER"],
    publicRead: false,
    actions: [],
    nativeContentRequired: true,
  },
  {
    key: "provider_point_charge",
    title: "Cobrança Point",
    audience: "PROVIDER",
    allowedRoles: ["STORE_OWNER"],
    publicRead: false,
    actions: [],
    nativeContentRequired: true,
  },
  {
    key: "provider_activity",
    title: "Atividade do motorista",
    audience: "PROVIDER",
    publicRead: false,
    actions: [
      "navigation.provider.home",
      "navigation.provider.wallet",
      "navigation.provider.settings",
    ],
    bindings: ["provider.name", "provider.available", "provider.activeTab"],
  },
  {
    key: "provider_settings",
    title: "Ajustes do motorista",
    audience: "PROVIDER",
    publicRead: false,
    actions: [
      "provider.settings.open_profile",
      "provider.settings.toggle_availability",
      "auth.logout",
      "navigation.provider.home",
      "navigation.provider.profile",
      "navigation.provider.verification",
    ],
    bindings: ["provider.name", "provider.available", "provider.activeTab"],
  },
  {
    key: "provider_verification",
    title: "Verificação do motorista",
    audience: "PROVIDER",
    publicRead: false,
    nativeContentRequired: true,
    actions: [
      "verification.provider.upload",
      "verification.provider.submit",
      "navigation.provider.home",
      "navigation.provider.profile",
    ],
  },
  {
    key: "provider_profile",
    title: "Perfil do motorista",
    audience: "PROVIDER",
    publicRead: false,
    actions: [
      "provider.profile.save",
      "save_profile",
      "navigation.provider.home",
      "navigation.provider.settings",
    ],
  },
  {
    key: "provider_point",
    title: "Configuração do Mercado Pago Point",
    audience: "PROVIDER",
    publicRead: false,
    actions: [],
    nativeContentRequired: true,
  },
  {
    key: "store_owner_home",
    title: "Início do estabelecimento",
    audience: "STORE_OWNER",
    publicRead: false,
    actions: [],
    nativeContentRequired: true,
  },
  {
    key: "delivery_driver_home",
    title: "Início do entregador",
    audience: "DELIVERY_DRIVER",
    publicRead: false,
    actions: [],
    nativeContentRequired: true,
  },
  {
    key: "delivery_driver_profile",
    title: "Perfil do entregador",
    audience: "DELIVERY_DRIVER",
    publicRead: false,
    actions: ["auth.logout"],
    nativeContentRequired: true,
  },
] as const satisfies readonly ScreenDefinition[];

const screensByKey = new Map<string, ScreenDefinition>(
  SCREEN_REGISTRY.map((screen) => [screen.key, screen]),
);

export function screenDefinition(key: string): ScreenDefinition | undefined {
  return screensByKey.get(key);
}

export function screenManifest(screen: ScreenDefinition): ScreenManifest {
  const nativeSlots = screen.layoutSlots ??
    (screen.nativeContentRequired ? ["native_content"] : []);
  return {
    schemaVersion: LAYOUT_SCHEMA_VERSION,
    key: screen.key,
    title: screen.title,
    audience: screen.audience,
    actions: screen.actions,
    bindings: screen.bindings ?? [],
    nativeSlots,
    requiredNativeSlots: screen.requiredLayoutSlots ?? nativeSlots,
    fallbackPolicy: screen.fallbackPolicy ?? "local_safe",
  };
}

export function defaultScreenLayout(key: string) {
  const screen = screenDefinition(key);
  if (!screen) return null;
  if (key === "provider_network") {
    return {
      key: screen.key,
      title: screen.title,
      version: 0,
      schemaVersion: LAYOUT_SCHEMA_VERSION,
      minAppVersion: LAYOUT_MIN_APP_VERSION,
      source: "default" as const,
      updatedAt: null,
      blocks: [],
      document: {
        type: "safe_area",
        props: { bottom: false },
        children: [
          {
            type: "column",
            props: { crossAxisAlignment: "stretch" },
            children: [
              {
                type: "native_slot",
                props: { name: "provider_network_header" },
              },
              {
                type: "native_slot",
                props: { name: "native_content" },
              },
              {
                type: "native_slot",
                props: { name: "provider_network_navigation" },
              },
            ],
          },
        ],
      },
    };
  }
  if (key === "client_store_orders") {
    return {
      key: screen.key,
      title: screen.title,
      version: 0,
      schemaVersion: LAYOUT_SCHEMA_VERSION,
      minAppVersion: LAYOUT_MIN_APP_VERSION,
      source: "default" as const,
      updatedAt: null,
      blocks: [],
      document: {
        type: "column",
        props: { crossAxisAlignment: "stretch" },
        children: [
          "store_order_status",
          "store_order_summary",
          "store_profile",
          "store_order_conversations",
          "store_order_details",
        ].map((name) => ({
          type: "native_slot",
          props: { name },
        })),
      },
    };
  }
  return {
    key: screen.key,
    title: screen.title,
    version: 0,
    schemaVersion: LAYOUT_SCHEMA_VERSION,
    minAppVersion: LAYOUT_MIN_APP_VERSION,
    source: "default" as const,
    updatedAt: null,
    blocks: [
      {
        id: `default-${screen.key}-title`,
        type: "screen_title",
        order: 10,
        title: screen.title,
        props: {},
        visibleWhen: {},
      },
      {
        id: `default-${screen.key}-content`,
        type: "native_content",
        order: 20,
        title: null,
        props: {},
        visibleWhen: {},
      },
    ],
  };
}

export function isAllowedScreenAction(
  key: string,
  action: unknown,
): action is string {
  const screen = screenDefinition(key);
  return (
    typeof action === "string" && screen?.actions.includes(action) === true
  );
}

export function canAccessScreen(
  screen: ScreenDefinition,
  role: string | undefined,
): boolean {
  if (role === "ADMIN") return true;
  if (screen.audience === "PUBLIC") return true;
  return (
    role === screen.audience ||
    (role !== undefined &&
      screen.allowedRoles?.includes(role as ScreenRole) === true)
  );
}
