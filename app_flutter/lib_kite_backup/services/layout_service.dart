import 'dart:async';
import 'dart:convert';

import 'package:http/http.dart' as http;
import 'package:package_info_plus/package_info_plus.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../constants/api_config.dart';
import '../models/home_layout.dart';
import '../utils/app_logger.dart';
import '../utils/perf_monitor.dart';

/// Busca a árvore JSON da Home e mantém compatibilidade com layouts legados.
///
/// Se a rede ou o documento falhar, usa o último layout compatível salvo e,
/// depois, a composição local segura.
class LayoutService {
  static const String _tag = 'LayoutService';
  static const Duration _cacheTtl = Duration(seconds: 60);
  static const Map<String, Set<String>> _screenSlots = {
    'client_ride_status': {
      'ride_map',
      'ride_status_panel',
      'ride_pickup_photo',
      'ride_chat',
    },
    'client_ride_chat': {
      'ride_chat_header',
      'ride_chat_messages',
      'ride_chat_composer',
    },
    'provider_ride_chat': {
      'ride_chat_header',
      'ride_chat_messages',
      'ride_chat_composer',
    },
    'provider_network': {
      'provider_network_header',
      'provider_network_navigation',
      'native_content',
    },
    'client_store_orders': {
      'store_order_status',
      'store_order_summary',
      'store_profile',
      'store_order_conversations',
      'store_order_details',
    },
  };
  static const Map<String, Set<String>> _requiredScreenSlots = {
    'client_ride_status': {'ride_map', 'ride_status_panel', 'ride_chat'},
    'client_ride_chat': {
      'ride_chat_header',
      'ride_chat_messages',
      'ride_chat_composer',
    },
    'provider_ride_chat': {
      'ride_chat_header',
      'ride_chat_messages',
      'ride_chat_composer',
    },
    'provider_network': {
      'provider_network_header',
      'provider_network_navigation',
      'native_content',
    },
    'client_store_orders': {
      'store_order_status',
      'store_order_summary',
      'store_profile',
      'store_order_conversations',
      'store_order_details',
    },
  };
  static final Future<PackageInfo> _appInfo = PackageInfo.fromPlatform();
  static const Map<String, String> _screenTitles = {
    'login': 'Entrar na sua conta',
    'register': 'Cadastro',
    'client_profile': 'Perfil',
    'client_history': 'Histórico de viagens',
    'client_verification': 'Verificação de identidade',
    'client_ride_status': 'Acompanhar viagem',
    'client_ride_chat': 'Chat da corrida',
    'client_food': 'Comer em Imperatriz',
    'client_pharmacies': 'Farmácias',
    'client_beauty': 'Beleza e estética',
    'client_beauty_store': 'Estabelecimento de beleza',
    'client_beauty_booking': 'Agendar serviço',
    'storefront': 'Loja',
    'client_rating': 'Avaliar serviço',
    'client_wallet': 'Carteira',
    'client_card_registration': 'Cadastrar cartão',
    'client_payment_methods': 'Cartões de pagamento',
    'client_notifications': 'Notificações',
    'provider_wallet': 'Carteira do motorista',
    'provider_activity': 'Atividade do motorista',
    'provider_settings': 'Ajustes do motorista',
    'provider_notifications': 'Notificações do motorista',
    'provider_ride_chat': 'Chat da corrida',
    'provider_verification': 'Verificação do prestador',
    'provider_profile': 'Perfil e veículo',
    'provider_point': 'Configuração do Mercado Pago Point',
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
    if (!ApiConfig.serverDrivenLayoutsEnabled) {
      final isProvider = normalizedAudience == 'PROVIDER';
      return _nativeLayout(
        isProvider ? 'provider_home' : 'client_home',
        isProvider ? 'Home do motorista' : 'Home do passageiro',
      );
    }
    return _load(
      Uri.parse(
        '${ApiConfig.baseUrl}/layout/home',
      ).replace(queryParameters: {'audience': normalizedAudience}),
      normalizedAudience,
      normalizedAudience == 'CLIENT' ? _clientBlocks : _providerBlocks,
    );
  }

  /// Returns the structurally compatible persisted Home layout immediately.
  ///
  /// App-version compatibility is checked by the background refresh so the
  /// cached Home can render without waiting on the platform package-info call.
  Future<HomeLayout?> loadCachedHome(String audience) async {
    final normalizedAudience = audience == 'PROVIDER' ? 'PROVIDER' : 'CLIENT';
    if (!ApiConfig.serverDrivenLayoutsEnabled) {
      final isProvider = normalizedAudience == 'PROVIDER';
      return _nativeLayout(
        isProvider ? 'provider_home' : 'client_home',
        isProvider ? 'Home do motorista' : 'Home do passageiro',
      );
    }

    final cached = await _readCached(
      normalizedAudience,
      validateCompatibility: false,
    );
    if (requireDatabaseLayouts && cached?.fromDatabase != true) return null;
    return cached;
  }

  /// Fetches the latest Home layout even when a recent in-memory cache exists.
  Future<HomeLayout> refreshHome(String audience) async {
    final normalizedAudience = audience == 'PROVIDER' ? 'PROVIDER' : 'CLIENT';
    if (!ApiConfig.serverDrivenLayoutsEnabled) {
      final isProvider = normalizedAudience == 'PROVIDER';
      return _nativeLayout(
        isProvider ? 'provider_home' : 'client_home',
        isProvider ? 'Home do motorista' : 'Home do passageiro',
      );
    }

    return _load(
      Uri.parse(
        '${ApiConfig.baseUrl}/layout/home',
      ).replace(queryParameters: {'audience': normalizedAudience}),
      normalizedAudience,
      normalizedAudience == 'CLIENT' ? _clientBlocks : _providerBlocks,
      forceRefresh: true,
    );
  }

  /// Carrega o layout de uma tela pelo `key` (perfil, carteira, login...).
  /// Sem layout no banco o backend devolve `source: 'none'` e o app segue no
  /// código fixo em Dart — nenhum bloco é inventado aqui.
  Future<HomeLayout> loadScreen(String key) async {
    if (!ApiConfig.serverDrivenLayoutsEnabled) {
      if (key == 'provider_network') {
        return HomeLayout(
          key: key,
          title: _screenTitles[key] ?? key,
          version: 0,
          source: 'none',
          blocks: const [],
          document: _providerNetworkDocument(),
        );
      }
      return _nativeLayout(key, _screenTitles[key] ?? key);
    }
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
    List<LayoutBlock> fallback, {
    bool forceRefresh = false,
  }) async {
    final cached = await _readCached(cacheKey);
    final cachedAt = _cachedAt[cacheKey];
    if (!forceRefresh &&
        cached != null &&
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
      await _ensureCompatible(layout);
      if (cached?.fromDatabase == true && !layout.fromDatabase) {
        return cached!;
      }
      if (requireDatabaseLayouts && !layout.fromDatabase) {
        return _unavailable(cacheKey);
      }

      // `none` = tela sem layout cadastrado. Guardamos o vazio para nao
      // consultar a cada build; a tela usa a versao fixa em Dart.
      _cache[cacheKey] = layout;
      _cachedAt[cacheKey] = DateTime.now();
      if (layout.fromDatabase) {
        try {
          final preferences = await SharedPreferences.getInstance();
          await preferences.setString(
            'sdui.layout.$cacheKey',
            jsonEncode(jsonDecode(response.body)),
          );
        } catch (error) {
          AppLogger.warn(_tag, 'falha ao persistir layout $cacheKey: $error');
        }
      }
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

  Future<HomeLayout?> _readCached(
    String cacheKey, {
    bool validateCompatibility = true,
  }) async {
    var cached = _cache[cacheKey];
    if (cached != null) return cached;

    try {
      final preferences = await PerfMonitor.measure(
        'layout_cache_prefs_init',
        SharedPreferences.getInstance,
        category: PerfCategory.layout,
      );
      final stored = preferences.getString('sdui.layout.$cacheKey');
      if (stored == null) return null;

      try {
        final decoded = PerfMonitor.measureSync(
          'layout_cache_decode',
          () => HomeLayout.fromJson(
            Map<String, dynamic>.from(jsonDecode(stored) as Map),
          ),
          category: PerfCategory.layout,
        );
        cached = decoded;
      } catch (error) {
        AppLogger.warn(_tag, 'cache SDUI inválido $cacheKey: $error');
        await preferences.remove('sdui.layout.$cacheKey');
        return null;
      }

      final decoded = cached;
      if (!validateCompatibility) {
        try {
          _ensureStructurallyCompatible(decoded);
        } catch (error) {
          AppLogger.warn(_tag, 'cache SDUI incompatível $cacheKey: $error');
          await preferences.remove('sdui.layout.$cacheKey');
          return null;
        }
        return decoded;
      }

      try {
        await PerfMonitor.measure(
          'layout_cache_compatibility',
          () => _ensureCompatible(decoded),
          category: PerfCategory.layout,
        );
        _cache[cacheKey] = decoded;
      } catch (error) {
        AppLogger.warn(_tag, 'cache SDUI incompatível $cacheKey: $error');
        await preferences.remove('sdui.layout.$cacheKey');
        return null;
      }
    } catch (error) {
      AppLogger.warn(_tag, 'falha ao ler cache SDUI $cacheKey: $error');
    }

    return cached;
  }

  Future<void> _ensureCompatible(HomeLayout layout) async {
    _ensureStructurallyCompatible(layout);
    final minimum = layout.minAppVersion;
    if (minimum != null && !await _supportsMinimumAppVersion(minimum)) {
      throw StateError('layout ${layout.key} requer app $minimum ou superior');
    }
  }

  void _ensureStructurallyCompatible(HomeLayout layout) {
    if (layout.schemaVersion > HomeLayout.supportedSchemaVersion) {
      throw StateError(
        'layout ${layout.key} usa schema ${layout.schemaVersion}; '
        'app suporta ${HomeLayout.supportedSchemaVersion}',
      );
    }
    final manifest = layout.manifest;
    if (manifest != null) {
      if (manifest.schemaVersion > HomeLayout.supportedSchemaVersion ||
          manifest.key != layout.key) {
        throw StateError('manifesto incompatível para ${layout.key}');
      }
      if (layout.document != null) {
        final slots = layout.document!.nativeSlots;
        if (!manifest.nativeSlots.containsAll(slots) ||
            !slots.containsAll(manifest.requiredNativeSlots)) {
          throw StateError('layout ${layout.key} viola o manifesto');
        }
      }
    }
    if (layout.key == 'client_home' && layout.document != null) {
      final missing = LayoutDocumentNode.requiredClientHomeSlots.difference(
        layout.document!.nativeSlots,
      );
      if (missing.isNotEmpty) {
        throw StateError(
          'layout ${layout.key} não contém componentes obrigatórios: '
          '${missing.join(', ')}',
        );
      }
    }
    if (layout.document != null &&
        layout.key != 'client_home' &&
        layout.key != 'provider_home') {
      final slots = layout.document!.nativeSlots;
      final allowed = _screenSlots[layout.key] ?? const {'native_content'};
      final required = _requiredScreenSlots[layout.key] ?? allowed;
      final invalid = slots.difference(allowed);
      final missing = required.difference(slots);
      if (slots.isEmpty || invalid.isNotEmpty || missing.isNotEmpty) {
        throw StateError(
          'layout ${layout.key} tem componentes nativos inválidos',
        );
      }
    }
  }

  Future<bool> _supportsMinimumAppVersion(String minimum) async {
    final minimumParts = _versionParts(minimum);
    if (minimumParts == null) {
      throw FormatException('minAppVersion inválida: $minimum');
    }
    final info = await _appInfo;
    final appParts = _versionParts(info.version);
    if (appParts == null) {
      throw FormatException('versão instalada inválida: ${info.version}');
    }
    for (var index = 0; index < 3; index++) {
      if (appParts[index] != minimumParts[index]) {
        return appParts[index] > minimumParts[index];
      }
    }
    return true;
  }

  List<int>? _versionParts(String value) {
    final normalized = value.split('+').first;
    final match = RegExp(
      r'^(\d+)\.(\d+)\.(\d+)(?:[-+].*)?$',
    ).firstMatch(normalized);
    if (match == null) return null;
    return [
      int.parse(match.group(1)!),
      int.parse(match.group(2)!),
      int.parse(match.group(3)!),
    ];
  }

  void clearCache() {
    _cache.clear();
    _cachedAt.clear();
  }

  void dispose() => _client.close();

  HomeLayout _nativeLayout(String key, String title) => HomeLayout(
    key: key,
    title: title,
    version: 0,
    source: 'none',
    blocks: const [],
  );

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
      document: key == 'provider_network' ? _providerNetworkDocument() : null,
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
      document: screenKey == 'provider_network'
          ? _providerNetworkDocument()
          : null,
    );
  }

  LayoutDocumentNode _providerNetworkDocument() => LayoutDocumentNode.fromJson({
    'type': 'safe_area',
    'props': {'bottom': false},
    'children': [
      {
        'type': 'column',
        'props': {'crossAxisAlignment': 'stretch'},
        'children': [
          {
            'type': 'native_slot',
            'props': {'name': 'provider_network_header'},
          },
          {
            'type': 'native_slot',
            'props': {'name': 'native_content'},
          },
          {
            'type': 'native_slot',
            'props': {'name': 'provider_network_navigation'},
          },
        ],
      },
    ],
  });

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
      props: {
        'options': [
          {
            'key': 'carro',
            'label': 'Carro',
            'icon': 'directions_car',
            'color': '#111111',
            'enabled': true,
          },
          {
            'key': 'moto',
            'label': 'Moto',
            'icon': 'two_wheeler',
            'color': '#6B6B6B',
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
