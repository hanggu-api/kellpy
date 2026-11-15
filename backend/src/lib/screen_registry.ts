export type ScreenAudience = "PUBLIC" | "CLIENT" | "PROVIDER";

export type ScreenDefinition = {
  key: string;
  title: string;
  audience: ScreenAudience;
  publicRead: boolean;
  actions: readonly string[];
  bindings?: readonly string[];
  nativeContentRequired?: boolean;
  layoutSlots?: readonly string[];
  requiredLayoutSlots?: readonly string[];
};

export const LAYOUT_SCHEMA_VERSION = 2;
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
] as const satisfies readonly ScreenDefinition[];

const screensByKey = new Map<string, ScreenDefinition>(
  SCREEN_REGISTRY.map((screen) => [screen.key, screen]),
);

export function screenDefinition(key: string): ScreenDefinition | undefined {
  return screensByKey.get(key);
}

export function defaultScreenLayout(key: string) {
  const screen = screenDefinition(key);
  if (!screen) return null;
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
