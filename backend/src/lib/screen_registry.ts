export type ScreenAudience = 'PUBLIC' | 'CLIENT' | 'PROVIDER';

export type ScreenDefinition = {
  key: string;
  title: string;
  audience: ScreenAudience;
  publicRead: boolean;
  actions: readonly string[];
  nativeContentRequired?: boolean;
};

export const SCREEN_REGISTRY = [
  { key: 'login', title: 'Entrar na sua conta', audience: 'PUBLIC', publicRead: true, actions: ['auth.login', 'auth.login.google', 'auth.login.apple', 'navigation.register'] },
  { key: 'register', title: 'Cadastro', audience: 'PUBLIC', publicRead: true, actions: ['auth.register', 'navigation.login'], nativeContentRequired: true },
  { key: 'client_profile', title: 'Perfil do passageiro', audience: 'CLIENT', publicRead: false, actions: ['client.profile.update', 'client.password.change', 'client.support.create', 'auth.logout', 'navigation.client.home', 'navigation.client.history', 'navigation.client.notifications'] },
  { key: 'client_history', title: 'Histórico do passageiro', audience: 'CLIENT', publicRead: false, actions: ['navigation.client.home'] },
  { key: 'client_verification', title: 'Verificação do passageiro', audience: 'CLIENT', publicRead: false, actions: ['verification.client.start_liveness', 'navigation.client.home'] },
  { key: 'client_ride_status', title: 'Acompanhar corrida', audience: 'CLIENT', publicRead: false, actions: ['ride.cancel', 'ride.pay', 'ride.review', 'navigation.client.home'] },
  { key: 'client_food', title: 'Comida por perto', audience: 'CLIENT', publicRead: false, actions: ['food.search', 'food.filter', 'food.open_place', 'navigation.client.home'] },
  { key: 'client_pharmacies', title: 'Farmácias', audience: 'CLIENT', publicRead: false, actions: ['pharmacy.search_medicine', 'pharmacy.select_medicine', 'pharmacy.order_whatsapp', 'navigation.client.home'] },
  { key: 'client_rating', title: 'Avaliar corrida', audience: 'CLIENT', publicRead: false, actions: ['ride.rating.submit', 'navigation.client.home'] },
  { key: 'client_wallet', title: 'Carteira do passageiro', audience: 'CLIENT', publicRead: false, actions: ['wallet.card.add', 'wallet.pix.pay', 'navigation.client.home'] },
  { key: 'client_card_registration', title: 'Cadastrar cartão', audience: 'CLIENT', publicRead: false, actions: ['wallet.card.register', 'navigation.client.wallet'], nativeContentRequired: true },
  { key: 'client_notifications', title: 'Notificações', audience: 'CLIENT', publicRead: false, actions: ['notifications.read_all', 'notifications.filter', 'navigation.client.home'] },
  { key: 'provider_wallet', title: 'Carteira do motorista', audience: 'PROVIDER', publicRead: false, actions: ['navigation.provider.home'] },
  { key: 'provider_activity', title: 'Atividade do motorista', audience: 'PROVIDER', publicRead: false, actions: ['navigation.provider.home'] },
  { key: 'provider_settings', title: 'Ajustes do motorista', audience: 'PROVIDER', publicRead: false, actions: ['provider.settings.open_profile', 'provider.settings.toggle_availability', 'auth.logout'] },
  { key: 'provider_verification', title: 'Verificação do motorista', audience: 'PROVIDER', publicRead: false, actions: ['verification.provider.upload', 'verification.provider.save_vehicle', 'verification.provider.submit', 'navigation.provider.home'] },
  { key: 'provider_profile', title: 'Perfil do motorista', audience: 'PROVIDER', publicRead: false, actions: ['provider.profile.save', 'save_profile'] },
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
    source: 'default' as const,
    updatedAt: null,
    blocks: [
      {
        id: `default-${screen.key}-title`,
        type: 'screen_title',
        order: 10,
        title: screen.title,
        props: {},
        visibleWhen: {},
      },
      {
        id: `default-${screen.key}-content`,
        type: 'native_content',
        order: 20,
        title: null,
        props: {},
        visibleWhen: {},
      },
    ],
  };
}

export function isAllowedScreenAction(key: string, action: unknown): action is string {
  const screen = screenDefinition(key);
  return typeof action === 'string' && screen?.actions.includes(action) === true;
}