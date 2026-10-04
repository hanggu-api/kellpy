import 'dart:async';
import 'dart:convert';

import 'package:http/http.dart' as http;

import '../constants/api_config.dart';
import '../models/home_layout.dart';
import '../utils/app_logger.dart';

/// Busca o layout da Home (Server-Driven UI).
///
/// O backend nunca falha aqui: se a tabela de blocos estiver vazia ou a chamada
/// der erro, ele responde com o layout padrão. Ainda assim o app tem um
/// fallback local para ficar com a Home visível offline.
class LayoutService {
  static const String _tag = 'LayoutService';
  static const Duration _cacheTtl = Duration(seconds: 60);
  static const Map<String, String> _screenTitles = {
    'login': 'Entrar na sua conta',
    'register': 'Cadastro',
    'client_profile': 'Perfil',
    'client_history': 'Histórico de viagens',
    'client_verification': 'Verificação de identidade',
    'client_ride_status': 'Acompanhar viagem',
    'client_food': 'Comer em Imperatriz',
    'client_pharmacies': 'Farmácias',
    'client_rating': 'Avaliar serviço',
    'client_wallet': 'Carteira',
    'client_card_registration': 'Cadastrar cartão',
    'client_notifications': 'Notificações',
    'provider_wallet': 'Carteira do motorista',
    'provider_activity': 'Atividade do motorista',
    'provider_settings': 'Ajustes do motorista',
    'provider_verification': 'Verificação do prestador',
    'provider_profile': 'Perfil e veículo',
  };

  final http.Client _client;
  final String? Function() _tokenProvider;

  LayoutService(
    this._client, {
    String? Function()? tokenProvider,
    bool? requireDatabaseLayouts,
  }) : _tokenProvider = tokenProvider ?? (() => null),
       requireDatabaseLayouts =
           requireDatabaseLayouts ?? ApiConfig.requireDatabaseLayouts;

  final bool requireDatabaseLayouts;
  final Map<String, HomeLayout> _cache = {};
  final Map<String, DateTime> _cachedAt = {};

  /// Carrega o layout da Home do passageiro/motorista.
  Future<HomeLayout> loadHome(String audience) async {
    final normalizedAudience = audience == 'PROVIDER' ? 'PROVIDER' : 'CLIENT';
    return _load(
      Uri.parse(
        '${ApiConfig.baseUrl}/layout/home',
      ).replace(queryParameters: {'audience': normalizedAudience}),
      normalizedAudience,
      normalizedAudience == 'CLIENT' ? _clientBlocks : _providerBlocks,
    );
  }

  /// Carrega o layout de uma tela pelo `key` (perfil, carteira, login...).
  /// Sem layout no banco o backend devolve `source: 'none'` e o app segue no
  /// código fixo em Dart — nenhum bloco é inventado aqui.
  Future<HomeLayout> loadScreen(String key) async {
    return _load(
      Uri.parse(
        '${ApiConfig.baseUrl}/layout/screen',
      ).replace(queryParameters: {'key': key}),
      key,
      [
        LayoutBlock(
          id: 'default-$key-title',
          type: 'screen_title',
          order: 10,
          title: _screenTitles[key] ?? key,
          props: const {},
          visibleWhen: const {},
        ),
        LayoutBlock(
          id: 'default-$key-content',
          type: 'native_content',
          order: 20,
          props: const {},
          visibleWhen: const {},
        ),
      ],
    );
  }

  Future<HomeLayout> _load(
    Uri uri,
    String cacheKey,
    List<LayoutBlock> fallback,
  ) async {
    final cached = _cache[cacheKey];
    final cachedAt = _cachedAt[cacheKey];
    if (cached != null &&
        cachedAt != null &&
        DateTime.now().difference(cachedAt) < _cacheTtl) {
      return cached;
    }

    try {
      final token = _tokenProvider();
      final response = await _client
          .get(
            uri,
            headers: {
              'Content-Type': 'application/json',
              if (token != null && token.isNotEmpty)
                'Authorization': 'Bearer $token',
            },
          )
          .timeout(const Duration(seconds: 8));

      if (response.statusCode != 200) {
        AppLogger.warn(_tag, 'layout $cacheKey -> HTTP ${response.statusCode}');
        return cached?.fromDatabase == true
            ? cached!
            : (requireDatabaseLayouts
                  ? _unavailable(cacheKey)
                  : (cached ?? _fallback(cacheKey, fallback)));
      }

      final layout = HomeLayout.fromJson(
        Map<String, dynamic>.from(jsonDecode(response.body) as Map),
      );
      if (requireDatabaseLayouts && !layout.fromDatabase) {
        return _unavailable(cacheKey);
      }
      // `none` = tela sem layout cadastrado. Guardamos o vazio para nao
      // consultar a cada build; a tela usa a versao fixa em Dart.
      _cache[cacheKey] = layout;
      _cachedAt[cacheKey] = DateTime.now();
      if (layout.blocks.isEmpty) return layout;

      AppLogger.debug(
        _tag,
        'layout $cacheKey v${layout.version} (${layout.source}) blocos=${layout.blocks.length}',
      );
      return layout;
    } catch (error) {
      AppLogger.warn(_tag, 'falha ao carregar layout $cacheKey: $error');
      return cached?.fromDatabase == true
          ? cached!
          : (requireDatabaseLayouts
                ? _unavailable(cacheKey)
                : (cached ?? _fallback(cacheKey, fallback)));
    }
  }

  void clearCache() {
    _cache.clear();
    _cachedAt.clear();
  }

  void dispose() => _client.close();

  /// Espelha o layout padrão do backend para o app não depender da rede.
  HomeLayout _fallback(String key, List<LayoutBlock> blocks) {
    final isClient = key == 'CLIENT';
    return HomeLayout(
      key: isClient
          ? 'client_home'
          : (key == 'PROVIDER' ? 'provider_home' : key),
      title: isClient
          ? 'Home do passageiro'
          : (key == 'PROVIDER'
                ? 'Home do motorista'
                : (_screenTitles[key] ?? key)),
      version: 0,
      source: 'default',
      blocks: blocks,
    );
  }

  HomeLayout _unavailable(String key) {
    final isClient = key == 'CLIENT';
    final screenKey = isClient
        ? 'client_home'
        : (key == 'PROVIDER' ? 'provider_home' : key);
    return HomeLayout(
      key: screenKey,
      title: isClient
          ? 'Home do passageiro'
          : (key == 'PROVIDER'
                ? 'Home do motorista'
                : (_screenTitles[key] ?? key)),
      version: 0,
      source: 'none',
      blocks: const [],
    );
  }

  static List<LayoutBlock> get _clientBlocks => [
    const LayoutBlock(
      id: 'default-destination',
      type: 'destination',
      order: 10,
      title: 'Para onde vamos?',
      props: {'placeholder': 'Digite o destino', 'cta': 'Buscar locais'},
      visibleWhen: {},
    ),
    const LayoutBlock(
      id: 'default-route-summary',
      type: 'route_summary',
      order: 20,
      title: 'Resumo da rota',
      props: {'showDistance': true, 'showDuration': true},
      visibleWhen: {'requiresDestination': true},
    ),
    const LayoutBlock(
      id: 'default-ride-options',
      type: 'ride_options',
      order: 30,
      title: 'Escolha seu meio de transporte',
      props: {
        'options': [
          {
            'key': 'carro',
            'label': 'Carro',
            'icon': 'directions_car',
            'color': '#1565C0',
            'enabled': true,
          },
          {
            'key': 'moto',
            'label': 'Moto',
            'icon': 'two_wheeler',
            'color': '#0B8F72',
            'enabled': true,
          },
        ],
        'selectionHint': 'Preço calculado pela rota',
      },
      visibleWhen: {'requiresDestination': true},
    ),
    const LayoutBlock(
      id: 'default-payment-selector',
      type: 'payment_selector',
      order: 40,
      title: 'Forma de pagamento',
      props: {
        'methods': [
          {'key': 'DIRECT', 'label': 'Direto', 'icon': 'cash', 'enabled': true},
          {'key': 'PIX', 'label': 'Pix', 'icon': 'pix', 'enabled': true},
          {
            'key': 'CARD',
            'label': 'Cartão',
            'icon': 'credit_card',
            'enabled': true,
          },
          {'key': 'CASH', 'label': 'Dinheiro', 'icon': 'cash', 'enabled': true},
        ],
        'defaultMethod': 'PIX',
      },
      visibleWhen: {'requiresDestination': true},
    ),
  ];

  static const List<LayoutBlock> _providerBlocks = [
    LayoutBlock(
      id: 'default-status-toggle',
      type: 'availability_toggle',
      order: 10,
      title: 'Disponibilidade',
      props: {
        'onlineLabel': 'VOCÊ ESTÁ ONLINE',
        'offlineLabel': 'VOCÊ ESTÁ OFFLINE',
      },
      visibleWhen: {},
    ),
    LayoutBlock(
      id: 'default-earnings',
      type: 'earnings_summary',
      order: 20,
      title: 'Ganhos de hoje',
      props: {'showTrips': true, 'showAverage': true},
      visibleWhen: {},
    ),
    LayoutBlock(
      id: 'default-offers',
      type: 'offer_feed',
      order: 30,
      title: 'Chamadas por perto',
      props: {'pollSeconds': 10, 'radiusKm': 20},
      visibleWhen: {'requiresAvailable': true},
    ),
    LayoutBlock(
      id: 'default-offer-modal',
      type: 'offer_modal',
      order: 40,
      title: 'Modal de oferta',
      props: {
        'mapFlex': 4,
        'cardFlex': 6,
        'cardAtTop': false,
        'declineWidth': 110,
        'buttonHeight': 54,
        'showFareCard': true,
        'showFinancialSummary': true,
      },
      visibleWhen: {},
    ),
  ];
}
