This file is a merged representation of a subset of the codebase, containing specifically included files and files not matching ignore patterns, combined into a single document by Repomix.

# File Summary

## Purpose
This file contains a packed representation of a subset of the repository's contents that is considered the most important context.
It is designed to be easily consumable by AI systems for analysis, code review,
or other automated processes.

## File Format
The content is organized as follows:
1. This summary section
2. Repository information
3. Directory structure
4. Repository files (if enabled)
5. Multiple file entries, each consisting of:
  a. A header with the file path (## File: path/to/file)
  b. The full contents of the file in a code block

## Usage Guidelines
- This file should be treated as read-only. Any changes should be made to the
  original repository files, not this packed version.
- When processing this file, use the file path to distinguish
  between different files in the repository.
- Be aware that this file may contain sensitive information. Handle it with
  the same level of security as you would the original repository.

## Notes
- Some files may have been excluded based on .gitignore rules and Repomix's configuration
- Binary files are not included in this packed representation. Please refer to the Repository Structure section for a complete list of file paths, including binary files
- Only files matching these patterns are included: lib/**, pubspec.yaml, analysis_options.yaml
- Files matching these patterns are excluded: build/**, **/*.g.dart, **/*.freezed.dart
- Files matching patterns in .gitignore are excluded
- Files matching default ignore patterns are excluded
- Files are sorted by Git change count (files with more changes are at the bottom)

# Directory Structure
```
lib/
  constants/
    api_config.dart
  models/
    home_layout.dart
    service_model.dart
    user_model.dart
  providers/
    auth_provider.dart
    location_provider.dart
    service_provider.dart
  screens/
    client/
      card_registration_screen.dart
      client_home.dart
      client_profile.dart
      food_screen.dart
      notifications_screen.dart
      pharmacy_screen.dart
      ride_rating.dart
      ride_status.dart
      wallet_screen.dart
    provider/
      provider_home.dart
      provider_profile.dart
    shared/
      login_screen.dart
      register_screen.dart
    verification/
      client_verification_screen.dart
      provider_verification_screen.dart
  services/
    active_service_storage.dart
    api_client.dart
    auth_service.dart
    face_liveness_native.dart
    fare_calculator.dart
    food_service.dart
    layout_service.dart
    learning_service.dart
    maps_service.dart
    navigation_service.dart
    nlp_service.dart
    pharmacy_service.dart
    provider_api.dart
    push_service.dart
    ride_location_sync.dart
    search_cache_service.dart
    spell_checker_service.dart
    support_service.dart
    verification_service.dart
    ws_service.dart
  theme/
    app_theme_config.dart
    brand_theme.dart
  utils/
    app_logger.dart
  widgets/
    account_deletion_button.dart
    address_autocomplete_field.dart
    block_renderer.dart
    mapbox_map_widget_types.dart
    mapbox_map_widget_web.dart
    mapbox_map_widget.dart
    mapbox_web_fallback_stub.dart
    mapbox_web_fallback.dart
    notifying_driver_card.dart
    osm_map.dart
    pix_payment_dialog.dart
    ride_category_selector.dart
    screen_layout_body.dart
    verification_status_bar.dart
  main.dart
analysis_options.yaml
pubspec.yaml
```

# Files

## File: lib/constants/api_config.dart
```dart
import 'package:flutter_dotenv/flutter_dotenv.dart';
import 'package:flutter/foundation.dart' show kReleaseMode;

class ApiConfig {
  static const bool _forceDatabaseLayouts = bool.fromEnvironment(
    'SDUI_REQUIRE_DATABASE_LAYOUTS',
  );

  /// Release builds require layouts published in the selected backend's DB.
  /// Debug builds can opt in with --dart-define=SDUI_REQUIRE_DATABASE_LAYOUTS=true.
  static bool get requireDatabaseLayouts =>
      kReleaseMode || _forceDatabaseLayouts;

  static String? _runtimeEnv(String name) =>
      dotenv.isInitialized ? dotenv.env[name] : null;

  // NOTA: String.fromEnvironment só funciona em contexto `const`
  // (quebra em debug no Chrome/DDC se chamado em runtime).
  // Por isso os valores de --dart-define são capturados como const
  // e a escolha por plataforma acontece fora, nos getters.

  static const String _envBaseUrl = String.fromEnvironment('API_BASE_URL');
  static const String _envWsUrl = String.fromEnvironment('WS_BASE_URL');

  // Backend único compartilhado por Web, Android e iOS.
  // O ambiente local ainda pode sobrescrever estes valores com dart-define.
  // Backend local apontando para a máquina física (192.168.101.229:3001) para o celular físico (moto g34 5G)
  static const String _baseUrlRemote =
      'https://uber-backend.carrobomebarato.workers.dev/api/v1';
  static const String _wsUrlRemote =
      'wss://uber-backend.carrobomebarato.workers.dev/ws';

  /// Backend remoto por padrão para Web, Android e iOS.
  /// Pode ser sobrescrito localmente com --dart-define=API_BASE_URL=...
  static String get baseUrl {
    if (_envBaseUrl.isNotEmpty) return _envBaseUrl;
    final envUrl = _runtimeEnv('API_BASE_URL');
    if (envUrl != null && envUrl.isNotEmpty) return envUrl;
    return _baseUrlRemote;
  }

  static String get wsUrl {
    if (_envWsUrl.isNotEmpty) return _normalizeWsUrl(_envWsUrl);
    final envUrl = _runtimeEnv('WS_BASE_URL');
    if (envUrl != null && envUrl.isNotEmpty) return _normalizeWsUrl(envUrl);
    return _wsUrlRemote;
  }

  static String _normalizeWsUrl(String value) {
    final uri = Uri.tryParse(value.trim());
    if (uri == null || uri.host.isEmpty) return value;
    final scheme = uri.scheme == 'https'
        ? 'wss'
        : uri.scheme == 'http'
        ? 'ws'
        : uri.scheme;
    return uri
        .replace(scheme: scheme, port: uri.port == 0 ? null : uri.port)
        .toString();
  }

  // ── Mapbox (obrigatório) ──
  static const String _envMapboxToken = String.fromEnvironment(
    'MAPBOX_PUBLIC_TOKEN',
  );
  static const String _defaultMapboxToken =
      '[REDACTED_MAPBOX_TOKEN]';

  static const String _envMapboxStyle = String.fromEnvironment(
    'MAPBOX_STYLE',
    defaultValue: 'mapbox://styles/mapbox/streets-v12',
  );

  static String get mapboxPublicToken => _envMapboxToken.isNotEmpty
      ? _envMapboxToken
      : (_runtimeEnv('MAPBOX_PUBLIC_TOKEN') ?? _defaultMapboxToken);
  static bool get hasMapboxToken => mapboxPublicToken.startsWith('pk.');
  static String get mapboxStyle => _envMapboxStyle;

  // Busca de endereços e rotas passam pelo backend Mapbox (/geo/*).
}
```

## File: lib/models/home_layout.dart
```dart
import 'package:flutter/material.dart';

/// Bloco de layout recebido do servidor (Server-Driven UI).
///
/// O app não conhece o conteúdo: ele só sabe renderizar os [type]s
/// implementados em `HomeBlockRenderer`. Criar, reordenar, renomear ou
/// desativar um bloco é alteração no banco, sem novo build.
class LayoutBlock {
  const LayoutBlock({
    required this.id,
    required this.type,
    required this.order,
    required this.props,
    required this.visibleWhen,
    this.title,
  });

  final String id;
  final String type;
  final int order;
  final String? title;
  final Map<String, dynamic> props;
  final Map<String, dynamic> visibleWhen;

  factory LayoutBlock.fromJson(Map<String, dynamic> json) => LayoutBlock(
    id: json['id'] as String? ?? '',
    type: json['type'] as String? ?? '',
    order: (json['order'] as num?)?.toInt() ?? 0,
    title: json['title'] as String?,
    props: mapOrEmpty(json['props']),
    visibleWhen: mapOrEmpty(json['visibleWhen']),
  );

  static Map<String, dynamic> mapOrEmpty(dynamic value) =>
      value is Map ? Map<String, dynamic>.from(value) : <String, dynamic>{};

  /// Cor hexadecimal (#RRGGBB) vinda do servidor, com fallback seguro.
  Color colorOr(Color fallback, [String? key = 'color']) {
    final raw = props[key] as String?;
    if (raw == null || raw.isEmpty) return fallback;
    return RideOption.parseHex(raw, fallback: fallback);
  }

  String textOr(String fallback, String key) {
    final value = props[key];
    return value is String && value.isNotEmpty ? value : fallback;
  }

  bool flagOr(String key, {bool fallback = true}) {
    final value = props[key];
    return value is bool ? value : fallback;
  }

  /// Avalia `visibleWhen`. Regras suportadas: `requiresDestination` e
  /// `requiresAvailable`. Regras desconhecidas não escondem o bloco, para o
  /// servidor nunca apagar a Home.
  bool isVisible({required bool hasDestination, required bool isAvailable}) {
    if (visibleWhen['requiresDestination'] == true && !hasDestination) {
      return false;
    }
    if (visibleWhen['requiresAvailable'] == true && !isAvailable) {
      return false;
    }
    return true;
  }
}

/// Payload completo do layout de uma Home.
class HomeLayout {
  const HomeLayout({
    required this.key,
    required this.title,
    required this.version,
    required this.source,
    required this.blocks,
    this.updatedAt,
  });

  final String key;
  final String title;
  final int version;

  /// `db` quando veio do banco; `default` quando o backend usou o padrão;
  /// `none` quando a tela não tem layout cadastrado (app usa a versão fixa).
  final String source;
  final DateTime? updatedAt;
  final List<LayoutBlock> blocks;

  bool get fromDatabase => source == 'db';

  String? get screenTitle {
    for (final block in blocks) {
      if (block.type == 'screen_title' && block.title != null) {
        return block.title;
      }
    }
    return null;
  }

  /// A block omitted from a database layout is intentionally disabled.
  /// Built-in/offline layouts keep the legacy screen when no block is defined.
  bool isBlockVisible(
    String type, {
    required bool hasDestination,
    required bool isAvailable,
  }) {
    LayoutBlock? matching;
    for (final block in blocks) {
      if (block.type == type) {
        matching = block;
        break;
      }
    }
    if (matching == null) return !fromDatabase;
    return matching.isVisible(
      hasDestination: hasDestination,
      isAvailable: isAvailable,
    );
  }

  factory HomeLayout.fromJson(Map<String, dynamic> json) {
    final raw = json['blocks'];
    final blocks = raw is List
        ? (raw.whereType<Map>().toList()..sort(
                (a, b) => ((a['order'] as num?)?.toInt() ?? 0).compareTo(
                  (b['order'] as num?)?.toInt() ?? 0,
                ),
              ))
              .map((b) => LayoutBlock.fromJson(Map<String, dynamic>.from(b)))
              .toList()
        : <LayoutBlock>[];
    return HomeLayout(
      key: json['key'] as String? ?? '',
      title: json['title'] as String? ?? '',
      version: (json['version'] as num?)?.toInt() ?? 0,
      source: json['source'] as String? ?? 'default',
      updatedAt: DateTime.tryParse(json['updatedAt'] as String? ?? ''),
      blocks: blocks,
    );
  }
}

/// Opção de meio de transporte / pagamento configurada no servidor.
class RideOption {
  const RideOption({
    required this.key,
    required this.label,
    required this.icon,
    required this.color,
  });

  final String key;
  final String label;
  final String icon;
  final Color color;

  /// O app só desenha os ícones que implementa; nomes desconhecidos do banco
  /// caem no ícone genérico em vez de quebrar a tela.
  IconData get iconData {
    switch (icon) {
      case 'two_wheeler':
        return Icons.two_wheeler_rounded;
      case 'airport_shuttle':
        return Icons.airport_shuttle_rounded;
      case 'local_shipping':
        return Icons.local_shipping_rounded;
      case 'pedal_cycle':
        return Icons.pedal_bike;
      case 'electric_bolt':
        return Icons.electric_bolt_rounded;
      default:
        return Icons.directions_car_rounded;
    }
  }

  static IconData paymentIcon(String icon) {
    switch (icon) {
      case 'pix':
        return Icons.pix_rounded;
      case 'cash':
        return Icons.payments_rounded;
      case 'credit_card':
        return Icons.credit_card_rounded;
      default:
        return Icons.account_balance_wallet_rounded;
    }
  }

  static Color parseHex(
    String raw, {
    Color fallback = const Color(0xFF1565C0),
  }) {
    final hex = raw.replaceFirst('#', '');
    final value = int.tryParse(hex, radix: 16);
    if (value == null) return fallback;
    return hex.length <= 6 ? Color(0xFF000000 | value) : Color(value);
  }

  factory RideOption.fromJson(Map<String, dynamic> json) {
    final rawColor = json['color'] as String?;
    return RideOption(
      key: json['key'] as String? ?? '',
      label: json['label'] as String? ?? '',
      icon: json['icon'] as String? ?? 'directions_car',
      color: rawColor == null
          ? const Color(0xFF1565C0)
          : parseHex(rawColor, fallback: const Color(0xFF1565C0)),
    );
  }

  /// Lê `props.options` / `props.methods` do bloco, pulando os desativados.
  static List<RideOption> listFrom(Map<String, dynamic> props, String key) {
    final raw = props[key];
    if (raw is! List) return const [];
    final options = <RideOption>[];
    for (final item in raw.whereType<Map>()) {
      final json = Map<String, dynamic>.from(item);
      if (json['enabled'] == false) continue;
      options.add(RideOption.fromJson(json));
    }
    return options;
  }
}
```

## File: lib/models/service_model.dart
```dart
double? _jsonDouble(dynamic value) {
  if (value is num) return value.toDouble();
  if (value is String) return double.tryParse(value.trim().replaceAll(',', '.'));
  return null;
}

double _requiredJsonDouble(dynamic value, String field) {
  final parsed = _jsonDouble(value);
  if (parsed == null) throw FormatException('Campo numérico inválido: $field');
  return parsed;
}

int? _jsonInt(dynamic value) {
  if (value is num) return value.toInt();
  if (value is String) return int.tryParse(value.trim());
  return null;
}

class ServiceRequest {
  final String id;
  final String clientId;
  final String title;
  final String category;
  final double originLat;
  final double originLng;
  final String originAddress;
  final double? destLat;
  final double? destLng;
  final String? destAddress;
  final double? suggestedPrice;
  final double? baseFare;
  final double finalAmount;
  final List<FareAdjustment> fareAdjustments;
  final String paymentMethod;
  final String paymentStatus;
  final DateTime? paidAt;
  final String status;
  final String? providerId;
  final AssignedDriver? assignedDriver;
  final DateTime createdAt;
  final DateTime updatedAt;
  /// Valor entregue ao motorista quando o cliente cancela a viagem atribuída.
  final double cancellationFee;
  final DateTime? waitingStartedAt;
  final DateTime? waitingFreeUntil;
  final int? waitingSeconds;
  final double waitingFee;
  final double totalAmount;
  final String? startPin;

  /// Prestadores notificados no despacho, antes do aceite.
  final List<NotifiedDriver> notifiedDrivers;

  ServiceRequest({
    required this.id,
    required this.clientId,
    required this.title,
    required this.category,
    required this.originLat,
    required this.originLng,
    required this.originAddress,
    this.destLat,
    this.destLng,
    this.destAddress,
    this.suggestedPrice,
    this.baseFare,
    this.finalAmount = 0.0,
    this.fareAdjustments = const [],
    this.paymentMethod = 'CASH',
    this.paymentStatus = 'PENDING',
    this.paidAt,
    required this.status,
    this.providerId,
    this.assignedDriver,
    required this.createdAt,
    required this.updatedAt,
    this.cancellationFee = 0.0,
    this.waitingStartedAt,
    this.waitingFreeUntil,
    this.waitingSeconds,
    this.waitingFee = 0.0,
    this.totalAmount = 0.0,
    this.startPin,
    this.notifiedDrivers = const [],
  });

  factory ServiceRequest.fromJson(Map<String, dynamic> json) => ServiceRequest(
    id: json['id'] as String,
    clientId: json['clientId'] as String,
    title: json['title'] as String,
    category: json['category'] as String,
    originLat: _requiredJsonDouble(json['originLat'], 'originLat'),
    originLng: _requiredJsonDouble(json['originLng'], 'originLng'),
    originAddress: json['originAddress'] as String,
    destLat: _jsonDouble(json['destLat']),
    destLng: _jsonDouble(json['destLng']),
    destAddress: json['destAddress'] as String?,
    suggestedPrice: json['suggestedPrice'] != null
        ? _jsonDouble(json['suggestedPrice'])
        : null,
      baseFare: _jsonDouble(json['baseFare']),
      finalAmount: _jsonDouble(json['finalAmount']) ??
        _jsonDouble(json['totalAmount']) ?? 0.0,
    fareAdjustments: (json['fareAdjustments'] as List<dynamic>? ?? const [])
        .whereType<Map<String, dynamic>>()
        .map(FareAdjustment.fromJson)
        .toList(),
    paymentMethod: json['paymentMethod'] as String? ?? 'CASH',
    paymentStatus: json['paymentStatus'] as String? ?? 'PENDING',
    paidAt: json['paidAt'] != null
        ? DateTime.tryParse(json['paidAt'] as String)
        : null,
    status: json['status'] as String,
    providerId: json['providerId'] as String?,
    assignedDriver: json['assignedDriver'] is Map<String, dynamic>
        ? AssignedDriver.fromJson(
            json['assignedDriver'] as Map<String, dynamic>,
          )
        : null,
    createdAt: DateTime.parse(json['createdAt'] as String),
    updatedAt: DateTime.parse(json['updatedAt'] as String),
    cancellationFee: _jsonDouble(json['cancellationFee']) ?? 0.0,
    waitingStartedAt: json['waitingStartedAt'] != null ? DateTime.tryParse(json['waitingStartedAt'] as String) : null,
    waitingFreeUntil: json['waitingFreeUntil'] != null ? DateTime.tryParse(json['waitingFreeUntil'] as String) : null,
    waitingSeconds: _jsonInt(json['waitingSeconds']),
    waitingFee: _jsonDouble(json['waitingFee']) ?? 0.0,
    totalAmount: _jsonDouble(json['totalAmount']) ?? 0.0,
    startPin: json['startPin'] as String?,
    notifiedDrivers: (json['notifiedDrivers'] as List<dynamic>? ?? const [])
        .whereType<Map<String, dynamic>>()
        .map(NotifiedDriver.fromJson)
        .toList(),
  );

  Map<String, dynamic> toJson() => {
    'id': id,
    'clientId': clientId,
    'title': title,
    'category': category,
    'originLat': originLat,
    'originLng': originLng,
    'originAddress': originAddress,
    'destLat': destLat,
    'destLng': destLng,
    'destAddress': destAddress,
    'suggestedPrice': suggestedPrice,
    'baseFare': baseFare,
    'finalAmount': finalAmount,
    'status': status,
    'providerId': providerId,
    'cancellationFee': cancellationFee,
    'createdAt': createdAt.toIso8601String(),
    'updatedAt': updatedAt.toIso8601String(),
  };

  ServiceRequest copyWith({
    String? id,
    String? clientId,
    String? title,
    String? category,
    double? originLat,
    double? originLng,
    String? originAddress,
    double? destLat,
    double? destLng,
    String? destAddress,
    double? suggestedPrice,
    double? baseFare,
    double? finalAmount,
    List<FareAdjustment>? fareAdjustments,
    String? paymentMethod,
    String? paymentStatus,
    DateTime? paidAt,
    String? status,
    String? providerId,
    AssignedDriver? assignedDriver,
    DateTime? createdAt,
    DateTime? updatedAt,
    double? cancellationFee,
    DateTime? waitingStartedAt,
    DateTime? waitingFreeUntil,
    int? waitingSeconds,
    double? waitingFee,
    double? totalAmount,
    String? startPin,
  }) {
    return ServiceRequest(
      id: id ?? this.id,
      clientId: clientId ?? this.clientId,
      title: title ?? this.title,
      category: category ?? this.category,
      originLat: originLat ?? this.originLat,
      originLng: originLng ?? this.originLng,
      originAddress: originAddress ?? this.originAddress,
      destLat: destLat ?? this.destLat,
      destLng: destLng ?? this.destLng,
      destAddress: destAddress ?? this.destAddress,
      suggestedPrice: suggestedPrice ?? this.suggestedPrice,
      baseFare: baseFare ?? this.baseFare,
      finalAmount: finalAmount ?? this.finalAmount,
      fareAdjustments: fareAdjustments ?? this.fareAdjustments,
      paymentMethod: paymentMethod ?? this.paymentMethod,
      paymentStatus: paymentStatus ?? this.paymentStatus,
      paidAt: paidAt ?? this.paidAt,
      status: status ?? this.status,
      providerId: providerId ?? this.providerId,
      assignedDriver: assignedDriver ?? this.assignedDriver,
      createdAt: createdAt ?? this.createdAt,
      updatedAt: updatedAt ?? this.updatedAt,
      cancellationFee: cancellationFee ?? this.cancellationFee,
      waitingStartedAt: waitingStartedAt ?? this.waitingStartedAt,
      waitingFreeUntil: waitingFreeUntil ?? this.waitingFreeUntil,
      waitingSeconds: waitingSeconds ?? this.waitingSeconds,
      waitingFee: waitingFee ?? this.waitingFee,
      totalAmount: totalAmount ?? this.totalAmount,
      startPin: startPin ?? this.startPin,
    );
  }
}

class FareAdjustment {
  final String type;
  final String reason;
  final double amount;

  const FareAdjustment({
    required this.type,
    required this.reason,
    required this.amount,
  });

  factory FareAdjustment.fromJson(Map<String, dynamic> json) => FareAdjustment(
    type: json['type'] as String? ?? 'OTHER',
    reason: json['reason'] as String? ?? 'Adicional da viagem',
    amount: _jsonDouble(json['amount']) ?? 0.0,
  );
}

class AssignedDriver {
  final String id;
  final String name;
  final String vehicleType;
  final String? avatarUrl;
  final double ratingAvg;
  final int ratingCount;
  final int completedTrips;
  final String? vehicleModel;
  final String? vehicleColor;
  final String? vehiclePlate;
  final double? lat;
  final double? lng;
  final double? speedKmh;

  const AssignedDriver({
    required this.id,
    required this.name,
    required this.vehicleType,
    this.avatarUrl,
    this.ratingAvg = 0,
    this.ratingCount = 0,
    this.completedTrips = 0,
    this.vehicleModel,
    this.vehicleColor,
    this.vehiclePlate,
    this.lat,
    this.lng,
    this.speedKmh,
  });

  factory AssignedDriver.fromJson(Map<String, dynamic> json) => AssignedDriver(
    id: json['id'] as String,
    name: json['name'] as String? ?? 'Motorista',
    vehicleType: json['vehicleType'] as String? ?? 'carro',
    avatarUrl: json['avatarUrl'] as String?,
    ratingAvg: _jsonDouble(json['ratingAvg']) ?? 0,
    ratingCount: _jsonInt(json['ratingCount']) ?? 0,
    completedTrips: _jsonInt(json['completedTrips']) ?? 0,
    vehicleModel: json['vehicleModel'] as String?,
    vehicleColor: json['vehicleColor'] as String?,
    vehiclePlate: json['vehiclePlate'] as String?,
    lat: _jsonDouble(json['lat']),
    lng: _jsonDouble(json['lng']),
    speedKmh: _jsonDouble(json['speedKmh']),
  );

  AssignedDriver copyWith({
    String? id,
    String? name,
    String? vehicleType,
    String? vehicleModel,
    String? vehicleColor,
    String? vehiclePlate,
    double? lat,
    double? lng,
    double? speedKmh,
  }) {
    return AssignedDriver(
      id: id ?? this.id,
      name: name ?? this.name,
      vehicleType: vehicleType ?? this.vehicleType,
      avatarUrl: avatarUrl ?? avatarUrl,
      ratingAvg: ratingAvg,
      ratingCount: ratingCount,
      completedTrips: completedTrips,
      vehicleModel: vehicleModel ?? this.vehicleModel,
      vehicleColor: vehicleColor ?? this.vehicleColor,
      vehiclePlate: vehiclePlate ?? this.vehiclePlate,
      lat: lat ?? this.lat,
      lng: lng ?? this.lng,
      speedKmh: speedKmh ?? this.speedKmh,
    );
  }
}

/// Prestador notificado no despacho, ainda sem aceite da corrida.
///
/// Não traz telefone nem avaliações: apenas o suficiente para o passageiro
/// enxergar o veículo e o nome de quem está recebendo a notificação.
class NotifiedDriver {
  final String id;
  final String name;
  final String vehicleType;
  final String? avatarUrl;
  final String? vehicleModel;
  final String? vehicleColor;
  final String? vehiclePlate;
  final double? lat;
  final double? lng;

  const NotifiedDriver({
    required this.id,
    required this.name,
    required this.vehicleType,
    this.avatarUrl,
    this.vehicleModel,
    this.vehicleColor,
    this.vehiclePlate,
    this.lat,
    this.lng,
  });

  bool get isMoto => vehicleType.toLowerCase() == 'moto';

  factory NotifiedDriver.fromJson(Map<String, dynamic> json) => NotifiedDriver(
    id: json['id'] as String,
    name: json['name'] as String? ?? 'Motorista',
    vehicleType: json['vehicleType'] as String? ?? 'carro',
    avatarUrl: json['avatarUrl'] as String?,
    vehicleModel: json['vehicleModel'] as String?,
    vehicleColor: json['vehicleColor'] as String?,
    vehiclePlate: json['vehiclePlate'] as String?,
    lat: _jsonDouble(json['lat']),
    lng: _jsonDouble(json['lng']),
  );
}

class ServiceOffer {
  final String id;
  final String serviceRequestId;
  final String providerId;
  final double price;
  final String status;
  final String? message;
  final DateTime createdAt;

  ServiceOffer({
    required this.id,
    required this.serviceRequestId,
    required this.providerId,
    required this.price,
    required this.status,
    this.message,
    required this.createdAt,
  });

  factory ServiceOffer.fromJson(Map<String, dynamic> json) => ServiceOffer(
    id: json['id'] as String,
    serviceRequestId: json['serviceRequestId'] as String,
    providerId: json['providerId'] as String,
    price: _requiredJsonDouble(json['price'], 'price'),
    status: json['status'] as String,
    message: json['message'] as String?,
    createdAt: DateTime.parse(json['createdAt'] as String),
  );
}
```

## File: lib/models/user_model.dart
```dart
class User {
  final String id;
  final String name;
  final String? email;
  final String? phone;
  final String role;
  final bool active;
  final DateTime createdAt;

  User({
    required this.id,
    required this.name,
    this.email,
    this.phone,
    required this.role,
    required this.active,
    required this.createdAt,
  });

  factory User.fromJson(Map<String, dynamic> json) => User(
    id: json['id'] as String,
    name: json['name'] as String,
    email: json['email'] as String?,
    phone: json['phone'] as String?,
    role: json['role'] as String,
    active: json['active'] == true || json['active'] == 1,
    createdAt: DateTime.parse(json['createdAt'] as String),
  );

  Map<String, dynamic> toJson() => {
    'id': id,
    'name': name,
    'email': email,
    'phone': phone,
    'role': role,
    'active': active,
    'createdAt': createdAt.toIso8601String(),
  };
}
```

## File: lib/providers/auth_provider.dart
```dart
import 'package:flutter/material.dart';
import 'package:firebase_messaging/firebase_messaging.dart';
import 'package:shared_preferences/shared_preferences.dart';
import '../services/auth_service.dart';
import '../services/push_service.dart';
import '../services/active_service_storage.dart';
import '../models/user_model.dart';

class AuthProvider with ChangeNotifier {
  AuthService? _authService;
  User? _user;
  bool _loading = false;
  String? _error;

  User? get user => _user;
  bool get loading => _loading;
  String? get error => _error;
  bool get isAuthenticated => _user != null;
  bool get isProvider => _user?.role == 'PROVIDER';
  bool get isAdmin => _user?.role == 'ADMIN';

  Future<void> init() async {
    final prefs = await SharedPreferences.getInstance();
    _authService = AuthService(prefs);
    _user = await _authService!.loadCurrentUser() ?? _authService!.user;
    if (_user != null) {
      syncFcmToken();
    }
    notifyListeners();
  }

  /// Envia um token FCM já obtido ao backend. Usado pelo PushService.init
  /// (callback) — evita o AuthProvider precisar importar firebase_messaging.
  Future<void> syncTokenToBackend(String fcmToken) async {
    try {
      await _authService?.updateFcmToken(fcmToken);
    } catch (e) {
      debugPrint('Erro ao enviar FCM token ao backend: $e');
    }
  }

  /// Envia o token FCM atual ao backend. Agora delega a obtencao do token
  /// ao PushService (que trata permissao, refresh e iOS/APNs). Mantido o
  /// nome para nao quebrar chamadas existentes.
  Future<void> syncFcmToken() async {
    try {
      // Se o PushService ja foi inicializado no main, o token inicial ja foi
      // sincronizado pelo callback. Este caminho cobre login/registro feitos
      // DEPOIS do init (token pode ter mudado ou ainda nao ter sido enviado).
      final messagingToken = await PushService.getTokenForSync();
      if (messagingToken != null && messagingToken.isNotEmpty) {
        await _authService?.updateFcmToken(messagingToken);
      }
    } catch (e) {
      debugPrint('Erro ao sincronizar FCM token: $e');
    }
  }

  Future<void> register({
    required String name,
    required String phone,
    required String email,
    required String password,
    required String role,
  }) async {
    _loading = true;
    _error = null;
    notifyListeners();
    try {
      _user = await _authService!.register(
        name: name,
        phone: phone,
        email: email,
        password: password,
      );
      if (role == 'PROVIDER') {
        await _authService!.becomeProvider();
        _user = await _authService!.login(
          identifier: email.isNotEmpty ? email : phone,
          password: password,
        );
      }
      syncFcmToken();
      notifyListeners();
    } catch (e) {
      await _authService?.logout();
      _user = null;
      _error = e.toString();
    } finally {
      _loading = false;
      notifyListeners();
    }
  }

  Future<void> login({
    required String identifier,
    required String password,
  }) async {
    _loading = true;
    _error = null;
    notifyListeners();
    try {
      _user = await _authService!.login(
        identifier: identifier,
        password: password,
      );
      syncFcmToken();
      notifyListeners();
    } catch (e) {
      _error = e.toString();
    } finally {
      _loading = false;
      notifyListeners();
    }
  }

  Future<void> loginWithGoogle({
    required String googleId,
    required String email,
    required String name,
    String? avatarUrl,
  }) async {
    _loading = true;
    _error = null;
    notifyListeners();
    try {
      _user = await _authService!.loginWithGoogle(
        googleId: googleId,
        email: email,
        name: name,
        avatarUrl: avatarUrl,
      );
      syncFcmToken();
      notifyListeners();
    } catch (e) {
      _error = e.toString();
    } finally {
      _loading = false;
      notifyListeners();
    }
  }

  Future<void> loginWithApple({
    required String appleId,
    required String email,
    required String name,
  }) async {
    _loading = true;
    _error = null;
    notifyListeners();
    try {
      _user = await _authService!.loginWithApple(
        appleId: appleId,
        email: email,
        name: name,
      );
      syncFcmToken();
      notifyListeners();
    } catch (e) {
      _error = e.toString();
    } finally {
      _loading = false;
      notifyListeners();
    }
  }

  Future<void> logout() async {
    final userId = _user?.id;
    try {
      // Remove o vínculo do aparelho antes de invalidar a sessão local.
      await _authService?.clearFcmToken();
    } catch (_) {}
    try {
      await FirebaseMessaging.instance.deleteToken();
    } catch (e) {
      debugPrint('Erro ao remover token FCM no logout: $e');
    }
    try {
      await _authService?.logout();
    } catch (e) {
      // A sessão local deve ser encerrada mesmo sem conexão com o backend.
      debugPrint('Erro no logout remoto: $e');
    } finally {
      if (userId != null) await ActiveServiceStorage.clear(userId);
      _user = null;
      _error = null;
      notifyListeners();
    }
  }

  Future<void> updateProfile({
    required String name,
    String? phone,
    String? email,
  }) async {
    _user = await _authService!.updateProfile(
      name: name,
      phone: phone,
      email: email,
    );
    notifyListeners();
  }

  Future<void> changePassword({
    required String currentPassword,
    required String newPassword,
  }) async {
    await _authService!.changePassword(
      currentPassword: currentPassword,
      newPassword: newPassword,
    );
    _user = null;
    notifyListeners();
  }

  Future<void> deleteAccount(String password) async {
    _loading = true;
    _error = null;
    notifyListeners();
    try {
      await _authService?.deleteAccount(password);
      _user = null;
    } catch (e) {
      _error = e.toString();
      rethrow;
    } finally {
      _loading = false;
      notifyListeners();
    }
  }

  String? get token => _authService?.token;
}
```

## File: lib/providers/location_provider.dart
```dart
import 'dart:async';

import 'package:flutter/material.dart';
import 'package:geolocator/geolocator.dart';
import 'package:http/http.dart' as http;
import 'dart:convert';
import '../constants/api_config.dart';

class LocationProvider with ChangeNotifier {
  Position? _position;
  bool _loading = false;
  bool _disposed = false;

  @override
  void notifyListeners() { if (!_disposed) super.notifyListeners(); }

  @override
  void dispose() { _disposed = true; super.dispose(); }
  String? _error;

  Position? get position => _position;
  bool get loading => _loading;
  String? get error => _error;

  final String? Function()? tokenProvider;
  LocationProvider({this.tokenProvider});

  Future<Position> getCurrentPosition() async {
    final serviceEnabled = await Geolocator.isLocationServiceEnabled();
    if (!serviceEnabled) {
      throw Exception('Localização desativada');
    }

    var permission = await Geolocator.checkPermission();
    if (permission == LocationPermission.denied) {
      permission = await Geolocator.requestPermission();
      if (permission == LocationPermission.denied) {
        throw Exception('Permissão de localização negada');
      }
    }

    if (permission == LocationPermission.deniedForever) {
      throw Exception('Permissão negada permanentemente');
    }

    // Use the cached fix when GPS needs time to obtain a fresh reading.
    final lastKnown = await Geolocator.getLastKnownPosition();
    try {
      _position = await Geolocator.getCurrentPosition(
        locationSettings: const LocationSettings(
          accuracy: LocationAccuracy.high,
          distanceFilter: 0,
          timeLimit: Duration(seconds: 8),
        ),
      );
    } on TimeoutException {
      if (lastKnown == null || DateTime.now().difference(lastKnown.timestamp) > const Duration(minutes: 2)) {
        rethrow;
      }
      _position = lastKnown;
    } catch (_) {
      if (lastKnown == null || DateTime.now().difference(lastKnown.timestamp) > const Duration(minutes: 2)) {
        rethrow;
      }
      _position = lastKnown;
    }
    notifyListeners();
    return _position!;
  }

  Future<void> updateLocation(double lat, double lng) =>
      updateProviderLocation(lat: lat, lng: lng);

  Future<void> updateProviderLocation({
    required double lat,
    required double lng,
    double? heading,
    double? speedKmh,
  }) async {
    _loading = true;
    notifyListeners();

    try {
      final token = tokenProvider?.call();
      if (token == null || token.isEmpty) throw Exception('Sessão expirada');
      final response = await http.post(
        Uri.parse('${ApiConfig.baseUrl}/providers/location'),
        headers: {'Content-Type': 'application/json', 'Authorization': 'Bearer $token'},
        body: jsonEncode({'lat': lat, 'lng': lng, if (heading != null) 'heading': heading, if (speedKmh != null) 'speedKmh': speedKmh}),
      );
      if (response.statusCode < 200 || response.statusCode >= 300) throw Exception('Falha ao atualizar localização');
    } finally {
      _loading = false;
      notifyListeners();
    }
  }
}
```

## File: lib/providers/service_provider.dart
```dart
import 'package:flutter/material.dart';
import 'dart:convert';
import 'dart:developer';
import 'package:http/http.dart' as http;
import '../constants/api_config.dart';
import '../models/service_model.dart';
import '../services/active_service_storage.dart';

class ServiceProvider with ChangeNotifier {
  final String? Function()? _tokenProvider;
  final String? Function()? _userIdProvider;
  final List<ServiceRequest> _requests = [];
  ServiceRequest? _currentRequest;
  bool _loading = false;
  String? _error;

  final http.Client _client;

  ServiceProvider(
    this._tokenProvider, {
    this._userIdProvider,
    http.Client? client,
  }) : _client = client ?? http.Client();

  @override
  void dispose() {
    _client.close();
    super.dispose();
  }

  List<ServiceRequest> get requests => _requests;
  ServiceRequest? get currentRequest => _currentRequest;
  bool get loading => _loading;
  String? get error => _error;

  Future<void> loadServices() async {
    final resp = await _client.get(
      Uri.parse('${ApiConfig.baseUrl}/services'),
      headers: _headers,
    );
    if (resp.statusCode != 200) {
      throw Exception('Não foi possível carregar o histórico de viagens');
    }
    final data = jsonDecode(resp.body) as List;
    _requests
      ..clear()
      ..addAll(
        data.map(
          (item) => ServiceRequest.fromJson(item as Map<String, dynamic>),
        ),
      );
    notifyListeners();
  }

  Future<ServiceRequest?> restoreActiveService() async {
    final userId = _userIdProvider?.call();
    if (userId == null || userId.isEmpty) return null;
    final serviceId = await ActiveServiceStorage.read(userId);
    if (serviceId == null || serviceId.isEmpty) return null;

    final request = await refreshService(serviceId);
    if (request == null || !_isActive(request.status)) {
      await ActiveServiceStorage.clear(userId);
      if (request != null && _currentRequest?.id == request.id) {
        _currentRequest = null;
        notifyListeners();
      }
      return null;
    }
    return request;
  }

  bool _isActive(String status) => const [
    'PENDING',
    'OFFERED',
    'ACCEPTED',
    'MISSED_PICKUP',
    'ARRIVED',
    'IN_PROGRESS',
  ].contains(status);

  Future<void> _persistActiveService(String serviceId) async {
    final userId = _userIdProvider?.call();
    if (userId != null && userId.isNotEmpty) {
      await ActiveServiceStorage.save(userId, serviceId);
    }
  }

  Future<void> _clearPersistedActiveService([String? serviceId]) async {
    final userId = _userIdProvider?.call();
    if (userId != null && userId.isNotEmpty) {
      if (serviceId == null ||
          await ActiveServiceStorage.read(userId) == serviceId) {
        await ActiveServiceStorage.clear(userId);
      }
    }
  }

  Map<String, String> get _headers {
    final token = _tokenProvider?.call();
    return {
      'Content-Type': 'application/json',
      if (token != null) 'Authorization': 'Bearer $token',
    };
  }

  Future<ServiceRequest> createService({
    required String title,
    required String category,
    required String originAddress,
    required double originLat,
    required double originLng,
    required String destAddress,
    required double destLat,
    required double destLng,
    required String paymentMethod,
    String? idempotencyKey,
  }) async {
    _loading = true;
    _error = null;
    notifyListeners();

    log(
      'SERVICE: Creating service - title=$title, category=$category',
      name: 'ServiceProvider',
    );
    final sw = Stopwatch()..start();

    try {
      final resp = await _client.post(
        Uri.parse('${ApiConfig.baseUrl}/services'),
        headers: {
          ..._headers,
          if (idempotencyKey != null && idempotencyKey.trim().isNotEmpty)
            'Idempotency-Key': idempotencyKey.trim(),
        },
        body: jsonEncode({
          'title': title,
          'category': category,
          'originAddress': originAddress,
          'originLat': originLat,
          'originLng': originLng,
          'destAddress': destAddress,
          'destLat': destLat,
          'destLng': destLng,
          'paymentMethod': paymentMethod,
        }),
      );

      sw.stop();
      log(
        'SERVICE: Create response - status=${resp.statusCode}, ${sw.elapsedMilliseconds}ms',
        name: 'ServiceProvider',
      );

      if (resp.statusCode != 201 && resp.statusCode != 200) {
        final err = jsonDecode(resp.body)['error'] ?? 'Erro ao solicitar';
        log(
          'SERVICE: Create FAILED - $err',
          name: 'ServiceProvider',
          error: err,
        );
        throw Exception(err);
      }

      final request = ServiceRequest.fromJson(jsonDecode(resp.body));
      _currentRequest = request;
      _requests.insert(0, request);
      await _persistActiveService(request.id);
      log(
        'SERVICE: Created successfully - status=${request.status}',
        name: 'ServiceProvider',
      );
      notifyListeners();
      return request;
    } catch (e) {
      _error = e.toString();
      log('SERVICE: Exception - $e', name: 'ServiceProvider', error: e);
      rethrow;
    } finally {
      _loading = false;
      notifyListeners();
    }
  }

  Future<void> updateStatus(
    String serviceId,
    String status, {
    String? reason,
  }) async {
    log(
      'SERVICE: Updating status - id=$serviceId, status=$status',
      name: 'ServiceProvider',
    );

    final payload = <String, dynamic>{'status': status};
    if (reason != null && reason.trim().isNotEmpty) {
      payload['reason'] = reason.trim();
    }

    final resp = await _client.post(
      Uri.parse('${ApiConfig.baseUrl}/services/$serviceId/status'),
      headers: _headers,
      body: jsonEncode(payload),
    );

    log(
      'SERVICE: Update status response - ${resp.statusCode}',
      name: 'ServiceProvider',
    );

    if (resp.statusCode != 200) {
      final err = jsonDecode(resp.body)['error'] ?? 'Erro ao atualizar';
      log('SERVICE: Update FAILED - $err', name: 'ServiceProvider', error: err);
      throw Exception(err);
    }

    final updated = ServiceRequest.fromJson(jsonDecode(resp.body));
    _currentRequest = updated;
    final index = _requests.indexWhere((r) => r.id == serviceId);
    if (index >= 0) {
      _requests[index] = updated;
    } else {
      _requests.insert(0, updated);
    }
    notifyListeners();
    if (status == 'CANCELLED' || status == 'COMPLETED' || status == 'EXPIRED') {
      // O cancelamento encerra a corrida mesmo que a resposta antiga do
      // backend venha sem o status normalizado no modelo Flutter.
      await _clearPersistedActiveService(serviceId);
    } else if (_isActive(updated.status)) {
      await _persistActiveService(updated.id);
    } else {
      await _clearPersistedActiveService(updated.id);
    }
  }

  Future<void> cancelService(String serviceId, {String? reason}) async {
    await updateStatus(serviceId, 'CANCELLED', reason: reason);
  }

  void updateDriverLocationLocally(
    String serviceId,
    double lat,
    double lng, {
    double? speedKmh,
  }) {
    final index = _requests.indexWhere((r) => r.id == serviceId);
    if (index >= 0) {
      final req = _requests[index];
      if (req.assignedDriver != null) {
        _requests[index] = req.copyWith(
          assignedDriver: req.assignedDriver!.copyWith(
            lat: lat,
            lng: lng,
            speedKmh: speedKmh,
          ),
        );
        if (_currentRequest?.id == serviceId) {
          _currentRequest = _requests[index];
        }
        notifyListeners();
      }
    }
  }

  /// Recarrega uma corrida para refletir aceite e avanço do motorista.
  /// O simulador atualiza o banco diretamente, então o polling complementa
  /// o WebSocket sem exigir um segundo aparelho para testar o fluxo.
  Future<ServiceRequest?> refreshService(String serviceId) async {
    final response = await _client.get(
      Uri.parse('${ApiConfig.baseUrl}/services/$serviceId'),
      headers: _headers,
    );
    if (response.statusCode != 200) {
      if (response.statusCode == 404) await _clearPersistedActiveService();
      return null;
    }

    final updated = ServiceRequest.fromJson(jsonDecode(response.body));
    final index = _requests.indexWhere((request) => request.id == serviceId);
    if (index >= 0) {
      _requests[index] = updated;
    } else {
      _requests.insert(0, updated);
    }
    if (_currentRequest?.id == serviceId || _currentRequest == null) {
      _currentRequest = updated;
    }
    notifyListeners();
    if (_isActive(updated.status)) {
      await _persistActiveService(updated.id);
    } else {
      await _clearPersistedActiveService(updated.id);
    }
    return updated;
  }

  Future<void> submitReview(
    String serviceId,
    int rating,
    String? comment, {
    bool asProvider = false,
  }) async {
    log(
      'SERVICE: Submitting review - serviceId=$serviceId, rating=$rating',
      name: 'ServiceProvider',
    );

    final payload = <String, dynamic>{'rating': rating};
    if (asProvider) payload['subject'] = 'PROVIDER_TO_CLIENT';
    if (comment != null && comment.trim().isNotEmpty) {
      payload['comment'] = comment.trim();
    }

    final resp = await _client.post(
      Uri.parse('${ApiConfig.baseUrl}/services/$serviceId/review'),
      headers: _headers,
      body: jsonEncode(payload),
    );

    log(
      'SERVICE: Review response - ${resp.statusCode}',
      name: 'ServiceProvider',
    );

    // Backend retorna 201 (Created) em sucesso — qualquer 2xx é válido.
    if (resp.statusCode < 200 || resp.statusCode >= 300) {
      throw Exception(jsonDecode(resp.body)['error'] ?? 'Erro ao avaliar');
    }
  }

  Future<Map<String, dynamic>> createPaymentCheckout(
    String serviceId, {
    String? cardToken,
    String? paymentMethodId,
    String? paymentMethodType,
    int? installments,
  }) async {
    final payload = <String, dynamic>{};
    if (cardToken != null && cardToken.isNotEmpty) {
      payload['cardToken'] = cardToken;
    }
    if (paymentMethodId != null && paymentMethodId.isNotEmpty) {
      payload['paymentMethodId'] = paymentMethodId;
    }
    if (paymentMethodType != null && paymentMethodType.isNotEmpty) {
      payload['paymentMethodType'] = paymentMethodType;
    }
    if (installments != null) {
      payload['installments'] = installments;
    }

    final response = await _client.post(
      Uri.parse('${ApiConfig.baseUrl}/payments/checkout/$serviceId'),
      headers: {..._headers, 'Idempotency-Key': 'ride:$serviceId:checkout'},
      body: jsonEncode(payload),
    );
    final body = jsonDecode(response.body) as Map<String, dynamic>;
    if (response.statusCode < 200 || response.statusCode >= 300) {
      throw Exception(body['error'] ?? 'Não foi possível iniciar o pagamento');
    }
    return body;
  }

  Future<String> getMercadoPagoPublicKey() async {
    final response = await _client.get(
      Uri.parse('${ApiConfig.baseUrl}/payments/public-config'),
      headers: _headers,
    );
    final body = jsonDecode(response.body) as Map<String, dynamic>;
    if (response.statusCode < 200 || response.statusCode >= 300) {
      throw Exception(body['error'] ?? 'Não foi possível carregar o pagamento seguro');
    }
    final publicKey = body['publicKey'];
    if (publicKey is! String || publicKey.isEmpty) {
      throw Exception('Pagamento com cartão não está configurado');
    }
    return publicKey;
  }

  Future<List<Map<String, dynamic>>> getSavedPaymentCards() async {
    final response = await _client.get(
      Uri.parse('${ApiConfig.baseUrl}/payments/cards'),
      headers: _headers,
    );
    final body = jsonDecode(response.body) as Map<String, dynamic>;
    if (response.statusCode < 200 || response.statusCode >= 300) {
      throw Exception(body['error'] ?? 'Não foi possível consultar cartões');
    }
    return (body['cards'] as List? ?? const [])
        .whereType<Map<String, dynamic>>()
        .toList(growable: false);
  }

  Future<Map<String, dynamic>> saveTokenizedPaymentCard(String token) async {
    final response = await _client.post(
      Uri.parse('${ApiConfig.baseUrl}/payments/cards'),
      headers: _headers,
      body: jsonEncode({'token': token}),
    );
    final body = jsonDecode(response.body) as Map<String, dynamic>;
    if (response.statusCode < 200 || response.statusCode >= 300) {
      throw Exception(body['error'] ?? 'Não foi possível salvar o cartão');
    }
    return body['card'] as Map<String, dynamic>;
  }

  Future<void> refreshPayment(String serviceId) async {
    await refreshService(serviceId);
  }
}
```

## File: lib/screens/client/card_registration_screen.dart
```dart
import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:provider/provider.dart';
import 'package:webview_flutter/webview_flutter.dart';

import '../../constants/api_config.dart';
import '../../providers/auth_provider.dart';
import '../../providers/service_provider.dart';
import '../../theme/brand_theme.dart';
import '../../widgets/screen_layout_body.dart';

class CardRegistrationScreen extends StatefulWidget {
  const CardRegistrationScreen({super.key});

  @override
  State<CardRegistrationScreen> createState() => _CardRegistrationScreenState();
}

class _CardRegistrationScreenState extends State<CardRegistrationScreen> {
  WebViewController? _controller;
  String? _error;
  String _screenTitle = 'Cadastrar cartão';
  bool _saving = false;

  @override
  void initState() {
    super.initState();
    _initializeCardFields();
  }

  Future<void> _initializeCardFields() async {
    setState(() => _error = null);
    try {
      final service = context.read<ServiceProvider>();
      final publicKey = await service.getMercadoPagoPublicKey();
      final controller = WebViewController()
        ..setJavaScriptMode(JavaScriptMode.unrestricted)
        ..setBackgroundColor(Colors.white)
        ..addJavaScriptChannel(
          'CardRegistration',
          onMessageReceived: (message) => _handleCardMessage(message.message),
        );
      await controller.loadHtmlString(
        _cardFieldsHtml(publicKey),
        baseUrl: '${ApiConfig.baseUrl}/',
      );
      if (mounted) setState(() => _controller = controller);
    } catch (error) {
      if (mounted)
        setState(
          () => _error = error.toString().replaceFirst('Exception: ', ''),
        );
    }
  }

  Future<void> _handleCardMessage(String rawMessage) async {
    if (_saving) return;
    try {
      final message = jsonDecode(rawMessage) as Map<String, dynamic>;
      if (message['type'] == 'error') {
        if (mounted)
          setState(
            () => _error =
                message['message'] as String? ?? 'Confira os dados do cartão.',
          );
        return;
      }
      final token = message['token'];
      if (message['type'] != 'token' || token is! String || token.isEmpty)
        return;

      setState(() {
        _saving = true;
        _error = null;
      });
      final response = await context
          .read<ServiceProvider>()
          .saveTokenizedPaymentCard(token);
      if (!mounted) return;
      Navigator.of(context).pop(response);
    } catch (error) {
      if (mounted)
        setState(
          () => _error = error.toString().replaceFirst('Exception: ', ''),
        );
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final controller = _controller;
    return Scaffold(
      backgroundColor: BrandColors.background,
      appBar: AppBar(title: Text(_screenTitle)),
      body: ScreenLayoutBody(
        screenKey: 'client_card_registration',
        tokenProvider: () => context.read<AuthProvider>().token,
        renderScreenTitle: false,
        onLayoutLoaded: (layout) {
          final title = layout.screenTitle;
          if (mounted && title != null && title != _screenTitle) {
            setState(() => _screenTitle = title);
          }
        },
        actions: {
          'wallet.card.register': (_) async => _initializeCardFields(),
          'navigation.client.wallet': (_) async =>
              Navigator.of(context).maybePop(),
        },
        child: SafeArea(
          child: Column(
            children: [
              const Padding(
                padding: EdgeInsets.fromLTRB(20, 16, 20, 12),
                child: Text(
                  'Os dados do cartão são digitados em campos seguros do Mercado Pago.',
                  style: TextStyle(color: BrandColors.muted),
                ),
              ),
              if (_error != null)
                Padding(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 20,
                    vertical: 8,
                  ),
                  child: Column(
                    children: [
                      Text(_error!, style: const TextStyle(color: Colors.red)),
                      const SizedBox(height: 8),
                      TextButton.icon(
                        onPressed: _initializeCardFields,
                        icon: const Icon(Icons.refresh),
                        label: const Text('Tentar novamente'),
                      ),
                    ],
                  ),
                ),
              if (controller == null && _error == null)
                const Expanded(
                  child: Center(child: CircularProgressIndicator()),
                )
              else if (controller != null)
                Expanded(child: WebViewWidget(controller: controller)),
              if (_saving) const LinearProgressIndicator(),
            ],
          ),
        ),
      ),
    );
  }
}

String _cardFieldsHtml(String publicKey) {
  final encodedKey = jsonEncode(publicKey);
  return '''
<!doctype html>
<html lang="pt-BR">
<head>
  <meta name="viewport" content="width=device-width, initial-scale=1, maximum-scale=1">
  <meta charset="utf-8">
  <script src="https://sdk.mercadopago.com/js/v2"></script>
  <style>
    * { box-sizing: border-box; }
    body { margin: 0; padding: 8px 20px 24px; color: #18211f; font-family: Arial, sans-serif; }
    form { display: flex; flex-direction: column; gap: 14px; }
    label { font-size: 14px; font-weight: 600; margin-bottom: -8px; }
    .secure-field { height: 48px; padding: 12px; border: 1px solid #aab7b2; border-radius: 8px; background: #fff; }
    input, select { width: 100%; height: 48px; padding: 0 12px; border: 1px solid #aab7b2; border-radius: 8px; background: #fff; font-size: 16px; }
    button { height: 52px; margin-top: 6px; border: 0; border-radius: 12px; color: #fff; background: #087c62; font-size: 16px; font-weight: 700; }
    button:disabled { opacity: .6; }
    #message { min-height: 20px; color: #b42318; font-size: 14px; }
  </style>
</head>
<body>
  <form id="card-form">
    <label for="card-number">Número do cartão</label>
    <div id="card-number" class="secure-field"></div>
    <label for="expiration-date">Validade</label>
    <div id="expiration-date" class="secure-field"></div>
    <label for="security-code">Código de segurança</label>
    <div id="security-code" class="secure-field"></div>
    <label for="cardholder-name">Nome impresso no cartão</label>
    <input id="cardholder-name" autocomplete="cc-name" required>
    <label for="identification-number">CPF do titular</label>
    <input id="identification-number" inputmode="numeric" autocomplete="off" maxlength="14" required>
    <button id="submit-card" type="submit" disabled>Carregando segurança...</button>
    <div id="message" role="alert"></div>
  </form>
  <script>
    const mp = new MercadoPago($encodedKey, { locale: 'pt-BR' });
    const fields = [
      mp.fields.create('cardNumber', { placeholder: '0000 0000 0000 0000' }),
      mp.fields.create('expirationDate', { placeholder: 'MM/AA' }),
      mp.fields.create('securityCode', { placeholder: 'CVV' }),
    ];
    let readyFields = 0;
    fields.forEach((field, index) => {
      field.on('ready', () => {
        readyFields += 1;
        if (readyFields === fields.length) {
          document.getElementById('submit-card').disabled = false;
          document.getElementById('submit-card').textContent = 'Salvar cartão';
        }
      });
      field.on('error', () => showError('Não foi possível carregar o campo seguro.'));
      field.mount(['card-number', 'expiration-date', 'security-code'][index]);
    });
    function showError(message) {
      document.getElementById('message').textContent = message;
      if (window.CardRegistration) CardRegistration.postMessage(JSON.stringify({ type: 'error', message }));
    }
    document.getElementById('card-form').addEventListener('submit', async (event) => {
      event.preventDefault();
      const button = document.getElementById('submit-card');
      button.disabled = true;
      document.getElementById('message').textContent = '';
      try {
        const token = await mp.fields.createCardToken({
          cardholderName: document.getElementById('cardholder-name').value.trim(),
          identificationType: 'CPF',
          identificationNumber: document.getElementById('identification-number').value.replace(/\\D/g, ''),
        });
        if (!token || !token.id) throw new Error('Confira os dados do cartão e do CPF.');
        CardRegistration.postMessage(JSON.stringify({ type: 'token', token: token.id }));
      } catch (error) {
        showError(error && error.message ? error.message : 'Não foi possível validar o cartão.');
        button.disabled = false;
      }
    });
  </script>
</body>
</html>
''';
}
```

## File: lib/screens/client/client_home.dart
```dart
import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:sensors_plus/sensors_plus.dart';
import 'package:go_router/go_router.dart';
import 'package:http/http.dart' as http;
import 'package:provider/provider.dart';

import '../../providers/auth_provider.dart';
import '../../constants/api_config.dart';
import '../../providers/location_provider.dart';
import '../../providers/service_provider.dart';
import '../../models/service_model.dart';
import '../../services/maps_service.dart';
import '../../services/fare_calculator.dart';
import '../../services/layout_service.dart';
import '../../models/home_layout.dart';
import '../../theme/brand_theme.dart';
import '../../widgets/address_autocomplete_field.dart';
import '../../widgets/block_renderer.dart';
import '../../widgets/osm_map.dart';
import '../../widgets/pix_payment_dialog.dart';
import '../../widgets/screen_layout_body.dart';

class MapAppearanceConfig {
  final IconData originIcon;
  final Color originColor;
  final IconData destinationIcon;
  final Color destinationColor;
  final Color routeColor;
  final double routeWidth;

  const MapAppearanceConfig({
    required this.originIcon,
    required this.originColor,
    required this.destinationIcon,
    required this.destinationColor,
    required this.routeColor,
    required this.routeWidth,
  });

  static const List<IconData> availableIcons = [
    Icons.trip_origin_rounded,
    Icons.location_on_rounded,
    Icons.flag_rounded,
    Icons.place_rounded,
    Icons.home_rounded,
    Icons.store_rounded,
    Icons.local_taxi_rounded,
    Icons.pin_drop_rounded,
    Icons.navigation_rounded,
    Icons.my_location_rounded,
    Icons.gps_fixed_rounded,
    Icons.map_rounded,
  ];

  static IconData _iconFromString(String? value) {
    switch (value) {
      case 'location_on_rounded':
        return Icons.location_on_rounded;
      case 'flag_rounded':
        return Icons.flag_rounded;
      case 'place_rounded':
        return Icons.place_rounded;
      case 'home_rounded':
        return Icons.home_rounded;
      case 'store_rounded':
        return Icons.store_rounded;
      case 'local_taxi_rounded':
        return Icons.local_taxi_rounded;
      case 'pin_drop_rounded':
        return Icons.pin_drop_rounded;
      case 'navigation_rounded':
        return Icons.navigation_rounded;
      case 'my_location_rounded':
        return Icons.my_location_rounded;
      case 'gps_fixed_rounded':
        return Icons.gps_fixed_rounded;
      case 'map_rounded':
        return Icons.map_rounded;
      case 'trip_origin_rounded':
      default:
        return Icons.trip_origin_rounded;
    }
  }

  factory MapAppearanceConfig.fromLayoutBlock(LayoutBlock? block) {
    final props = block?.props ?? const {};
    final routeWidth = (props['routeWidth'] is num)
        ? (props['routeWidth'] as num).toDouble().clamp(2.0, 12.0)
        : 5.0;
    return MapAppearanceConfig(
      originIcon: _iconFromString(props['originIcon'] as String?),
      originColor: RideOption.parseHex(
        props['originColor'] as String? ?? '#1565C0',
        fallback: BrandColors.primary,
      ),
      destinationIcon: _iconFromString(props['destinationIcon'] as String?),
      destinationColor: RideOption.parseHex(
        props['destinationColor'] as String? ?? '#D32F2F',
        fallback: Colors.red,
      ),
      routeColor: RideOption.parseHex(
        props['routeColor'] as String? ?? '#1565C0',
        fallback: BrandColors.primary,
      ),
      routeWidth: routeWidth,
    );
  }

  MapAppearanceConfig copyWith({
    IconData? originIcon,
    Color? originColor,
    IconData? destinationIcon,
    Color? destinationColor,
    Color? routeColor,
    double? routeWidth,
  }) => MapAppearanceConfig(
    originIcon: originIcon ?? this.originIcon,
    originColor: originColor ?? this.originColor,
    destinationIcon: destinationIcon ?? this.destinationIcon,
    destinationColor: destinationColor ?? this.destinationColor,
    routeColor: routeColor ?? this.routeColor,
    routeWidth: routeWidth ?? this.routeWidth,
  );
}

class ClientHomeScreen extends StatefulWidget {
  const ClientHomeScreen({super.key});

  @override
  State<ClientHomeScreen> createState() => _ClientHomeScreenState();
}

class _ClientHomeScreenState extends State<ClientHomeScreen> {
  final _titleCtrl = TextEditingController(text: 'Corrida VeloDireto');

  /// Fica vazia até o cliente escolher Carro ou Moto nos cards.
  final _categoryCtrl = TextEditingController();
  final _originCtrl = TextEditingController();
  final _destCtrl = TextEditingController();
  String _paymentMethod = 'PIX';

  bool _checkingCardSetup = false;
  final _originLatCtrl = TextEditingController();
  final _originLngCtrl = TextEditingController();
  final _destLatCtrl = TextEditingController();
  final _destLngCtrl = TextEditingController();
  late final MapsService _maps;
  final LocationProvider _location = LocationProvider();

  PlaceLocation? _origin;
  PlaceLocation? _destination;
  List<MapPoint> _route = [];
  bool _routeLoading = false;
  bool _locationReady = false;
  bool _locationLoading = false;
  LatLng? _currentLatLng;
  final MapController _mapController = MapController();
  final MapController _pickupMapController = MapController();
  final ScrollController _pageScrollController = ScrollController();
  final GlobalKey _destinationHomeKey = GlobalKey();
  FareEstimate? _fareEstimate;

  int? _selectedRide;
  bool _destinationSearchOpen = false;
  bool _editingLocations = false;
  final int _notificationsUnread = 3;
  double _mapRotation = 0;
  double _currentCompassHeading = 0;
  bool _followModeEnabled = true;
  StreamSubscription<MagnetometerEvent>? _compassSubscription;

  /// Mapa inclinado em 3D (pitch) — alternado pelo botão da coluna de zoom.
  bool _mapTilted = true;
  bool _pickingDestinationOnMap = false;
  int _routeAnimationSeq = 0;
  Timer? _nearbyDriversTimer;
  Timer? _trackingTimer;
  String? _trackingRequestId;
  MapAppearanceConfig _mapAppearance = const MapAppearanceConfig(
    originIcon: Icons.trip_origin_rounded,
    originColor: BrandColors.primary,
    destinationIcon: Icons.flag_rounded,
    destinationColor: Colors.red,
    routeColor: BrandColors.primary,
    routeWidth: 5,
  );
  String? _requestIdempotencyKey;
  List<LatLng> _pickupRoute = [];
  bool _trackingRefreshing = false;
  String? _pickupRouteKey;
  List<NearbyDriver> _nearbyDrivers = [];
  bool _nearbyAuthFailed = false;
  bool _nearbyDriversLoading = false;
  List<NearbyDriver>? _pendingNearbyDrivers;
  bool _nearbyDriversUpdateScheduled = false;

  // Server-Driven UI: layout da Home vindo do backend. Enquanto não chega (ou
  // se a chamada falhar), vale o layout padrão do próprio app. O token vem do
  // AuthProvider — a rota `/layout` exige sessão.
  late final LayoutService _layoutService;
  bool _layoutLoading = true;
  HomeLayout _layout = const HomeLayout(
    key: 'client_home',
    title: 'Home do passageiro',
    version: 0,
    source: 'default',
    blocks: [],
  );

  @override
  void initState() {
    super.initState();
    _maps = MapsService(
      tokenProvider: () => context.read<AuthProvider>().token,
    );
    _layoutService = LayoutService(
      http.Client(),
      tokenProvider: () => context.read<AuthProvider>().token,
    );
    _nearbyDriversTimer = Timer.periodic(
      const Duration(seconds: 5),
      (_) => _refreshNearbyDrivers(),
    );
    WidgetsBinding.instance.addPostFrameCallback((_) {
      _useCurrentLocation();
      _loadLayout();
      _startCompassTracking();
      context
          .read<ServiceProvider>()
          .loadServices()
          .then((_) {
            if (!mounted) return null;
            return context.read<ServiceProvider>().restoreActiveService();
          })
          .then((active) {
            if (!mounted || active == null) return;
            _startTracking(active.id);
          })
          .catchError((_) {});
    });
  }

  /// Carrega o layout (Server-Driven UI) do passageiro. Falha de rede não
  /// quebra a Home: o serviço devolve o layout padrão embutido.
  Future<void> _loadLayout() async {
    if (mounted) setState(() => _layoutLoading = true);
    final layout = await _layoutService.loadHome('CLIENT');
    if (!mounted) return;
    setState(() {
      _layout = layout;
      _layoutLoading = false;
      _mapAppearance = MapAppearanceConfig.fromLayoutBlock(_blockOfType('map_appearance'));
      final paymentBlock = _blockOfType('payment_selector');
      if (paymentBlock == null) return;
      final methods = RideOption.listFrom(paymentBlock.props, 'methods');
      if (methods.isEmpty) return;
      final configuredDefault = paymentBlock.props['defaultMethod'];
      if (!methods.any((method) => method.key == _paymentMethod)) {
        _paymentMethod =
            methods.any((method) => method.key == configuredDefault)
            ? configuredDefault as String
            : methods.first.key;
      }
    });
    assert(() {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        final renderObject =
            _destinationHomeKey.currentContext?.findRenderObject();
        if (renderObject is RenderBox) {
          debugPrint(
            'client_home destination bounds: size=${renderObject.size} top=${renderObject.localToGlobal(Offset.zero).dy}',
          );
        } else {
          debugPrint('client_home destination bounds: no render box');
        }
      });
      return true;
    }());
  }

  /// Primeiro bloco habilitado do tipo [type] no layout atual.
  LayoutBlock? _blockOfType(String type) {
    for (final block in _layout.blocks) {
      if (block.type == type) return block;
    }
    return null;
  }

  /// Meios de transporte configurados no servidor. Sem bloco no layout (ou com
  /// lista vazia) mantém Carro e Moto, que é o comportamento atual do app.
  List<RideOption> _rideOptions() {
    final block = _blockOfType('ride_options');
    if (block == null) return const [];
    return RideOption.listFrom(block.props, 'options');
  }

  /// Formas de pagamento configuradas no servidor, na ordem do painel.
  List<RideOption> _paymentMethods() {
    final block = _blockOfType('payment_selector');
    if (block == null) return const [];
    return RideOption.listFrom(block.props, 'methods');
  }

  Map<String, BlockBuilder> get _homeBlockBuilders => {
    'destination': (context, block) => _destinationBlock(block),
    'route_summary': (context, block) => _routeSummaryBlock(block),
    'ride_options': (context, block) => _rideOptionsBlock(block),
    'payment_selector': (context, block) => _paymentSelectorBlock(block),
    'text_block': (context, block) => LayoutBlocks.text(context, block),
    'spacer': (context, block) => LayoutBlocks.spacer(block),
    'divider': (context, block) => LayoutBlocks.divider(context, block),
    'banner': (context, block) => LayoutBlocks.banner(context, block),
  };

  Widget _destinationBlock(LayoutBlock block) {
    assert(() {
      debugPrint(
        'client_home destination builder: destination=$_destination search=$_destinationSearchOpen editing=$_editingLocations',
      );
      return true;
    }());
    if (_destination != null) return const SizedBox.shrink();
    return _buildRouteSummary(destinationBlock: block);
  }

  Widget _routeSummaryBlock(LayoutBlock block) {
    if (_destination == null) return const SizedBox.shrink();
    return _buildRouteSummary(routeBlock: block);
  }

  Widget _rideOptionsBlock(LayoutBlock block) {
    if (_destination == null || _editingLocations) {
      return const SizedBox.shrink();
    }
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 4),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          if (block.title?.isNotEmpty == true)
            Padding(
              padding: const EdgeInsets.only(bottom: 8),
              child: Text(
                block.title!,
                style: const TextStyle(fontWeight: FontWeight.w800),
              ),
            ),
          _buildRideOptions(),
        ],
      ),
    );
  }

  Widget _paymentSelectorBlock(LayoutBlock block) {
    if (_destination == null || _editingLocations || _selectedRide == null) {
      return const SizedBox.shrink();
    }
    if (_paymentMethods().isEmpty) {
      return const Padding(
        padding: EdgeInsets.symmetric(vertical: 8),
        child: Text('Nenhuma forma de pagamento disponível.'),
      );
    }
    return _buildPaymentMethodSelector(title: block.title);
  }

  @override
  void dispose() {
    _stopCompassTracking();
    _layoutService.dispose();
    for (final controller in [
      _titleCtrl,
      _categoryCtrl,
      _originCtrl,
      _destCtrl,
      _originLatCtrl,
      _originLngCtrl,
      _destLatCtrl,
      _destLngCtrl,
    ]) {
      controller.dispose();
    }
    _maps.dispose();
    _pageScrollController.dispose();
    _mapController.dispose();
    _pickupMapController.dispose();
    _nearbyDriversTimer?.cancel();
    _trackingTimer?.cancel();
    super.dispose();
  }

  Future<void> _onOriginSelected(PlaceLocation loc) async {
    if (!mounted) return;
    setState(() => _origin = loc);
    await _updateRoute();
  }

  Future<void> _onDestinationSelected(PlaceLocation loc) async {
    if (!mounted) return;
    setState(() {
      _destination = loc;
      _destinationSearchOpen = false;
    });
    await _updateRoute();
  }

  void _cancelRideSelection() {
    if (!mounted) return;
    FocusManager.instance.primaryFocus?.unfocus();
    setState(() {
      _routeAnimationSeq++;
      _destination = null;
      _destCtrl.clear();
      _destLatCtrl.clear();
      _destLngCtrl.clear();
      _route = [];
      _routeLoading = false;
      _fareEstimate = null;
      _selectedRide = null;
      _categoryCtrl.text = '';
      _destinationSearchOpen = false;
      _pickingDestinationOnMap = false;
    });
    final origin = _origin;
    if (origin != null) {
      _moveCamera(LatLng(origin.lat, origin.lng), 15);
    }
  }

  void _startMapDestinationPicker() {
    if (!mounted) return;
    FocusManager.instance.primaryFocus?.unfocus();
    setState(() {
      _destinationSearchOpen = false;
      _pickingDestinationOnMap = true;
    });
  }

  void _showNotifications() => context.push('/client/notifications');

  Future<void> _selectDestinationOnMap(LatLng point) async {
    if (!mounted) return;
    setState(() => _pickingDestinationOnMap = false);
    final address = await _maps.reverseGeocode(point.latitude, point.longitude);
    if (!mounted) return;
    _destCtrl.text = address ?? 'Destino selecionado no mapa';
    await _onDestinationSelected(
      PlaceLocation(
        lat: point.latitude,
        lng: point.longitude,
        formattedAddress: address,
      ),
    );
  }

  Future<void> _updateRoute() async {
    final origin = _origin;
    final destination = _destination;
    if (origin == null || destination == null) return;
    var points = <MapPoint>[];
    if (_maps.isConfigured) {
      if (mounted) setState(() => _routeLoading = true);
      points = await _maps.getRoute(
        originLat: origin.lat,
        originLng: origin.lng,
        destLat: destination.lat,
        destLng: destination.lng,
      );
    }
    if (!mounted || _origin != origin || _destination != destination) return;
    setState(() {
      _route = points;
      _routeLoading = false;
      _fareEstimate = FareCalculator.calculate(
        origin: origin,
        destination: destination,
        category: _categoryCtrl.text,
        route: points,
      );
    });
    _fitRouteOnMap();
    await _animateRouteCamera();
  }

  double _routeZoom({
    required double latitudeSpan,
    required double longitudeSpan,
  }) {
    final viewportWidth = MediaQuery.sizeOf(context).width;
    final viewportHeight = (MediaQuery.sizeOf(context).height * .52).clamp(
      390.0,
      620.0,
    );
    const routePadding = 1.55;
    final paddedLat = math.max(latitudeSpan * routePadding, 0.008);
    final paddedLng = math.max(longitudeSpan * routePadding, 0.008);

    // Web Mercator aproximado: escolhe o menor zoom permitido pela largura
    // ou altura, garantindo que a rota inteira caiba em ambas as dimensões.
    final zoomForWidth =
        math.log((360 * viewportWidth * .88) / (256 * paddedLng)) / math.ln2;
    final zoomForHeight =
        math.log((360 * viewportHeight * .78) / (256 * paddedLat)) / math.ln2;
    return math.min(
      15.5,
      math.max(10.0, math.min(zoomForWidth, zoomForHeight)),
    );
  }

  List<LatLng> _routeCameraPoints() => [
    if (_origin != null) LatLng(_origin!.lat, _origin!.lng),
    if (_destination != null) LatLng(_destination!.lat, _destination!.lng),
    ..._route.map((point) => LatLng(point.lat, point.lng)),
  ];

  ({LatLng center, double zoom}) _routeOverview() {
    final points = _routeCameraPoints();
    var minLat = points.first.latitude;
    var maxLat = points.first.latitude;
    var minLng = points.first.longitude;
    var maxLng = points.first.longitude;
    for (final point in points.skip(1)) {
      minLat = math.min(minLat, point.latitude);
      maxLat = math.max(maxLat, point.latitude);
      minLng = math.min(minLng, point.longitude);
      maxLng = math.max(maxLng, point.longitude);
    }
    final latitudeSpan = maxLat - minLat;
    final longitudeSpan = maxLng - minLng;
    return (
      center: LatLng((minLat + maxLat) / 2, (minLng + maxLng) / 2),
      zoom: _routeZoom(
        latitudeSpan: latitudeSpan,
        longitudeSpan: longitudeSpan,
      ),
    );
  }

  void _moveCamera(LatLng center, double zoom) {
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      try {
        _mapController.move(center, zoom);
      } catch (_) {
        // O mapa ainda pode estar montando no primeiro frame.
      }
    });
  }

  Future<void> _animateRouteCamera() async {
    final origin = _origin;
    final destination = _destination;
    if (origin == null || destination == null) return;
    final points = _routeCameraPoints();
    if (points.length < 2) return;
    final sequence = ++_routeAnimationSeq;
    final overview = _routeOverview();

    Future<bool> move(LatLng center, double zoom, Duration duration) async {
      if (!mounted || sequence != _routeAnimationSeq) return false;
      _moveCamera(center, zoom);
      await Future<void>.delayed(duration);
      return mounted && sequence == _routeAnimationSeq;
    }

    // Mantém início, fim e rota completos na janela. Não aproxima em etapas,
    // pois isso escondia uma das pontas enquanto o passageiro confirmava.
    await move(
      overview.center,
      overview.zoom,
      const Duration(milliseconds: 700),
    );
  }

  void _fitRouteOnMap() {
    final points = _routeCameraPoints();
    if (points.length < 2) return;
    var minLat = points.first.latitude;
    var maxLat = points.first.latitude;
    var minLng = points.first.longitude;
    var maxLng = points.first.longitude;
    for (final point in points.skip(1)) {
      minLat = math.min(minLat, point.latitude);
      maxLat = math.max(maxLat, point.latitude);
      minLng = math.min(minLng, point.longitude);
      maxLng = math.max(maxLng, point.longitude);
    }
    final zoom = _routeZoom(
      latitudeSpan: maxLat - minLat,
      longitudeSpan: maxLng - minLng,
    );
    _moveCamera(LatLng((minLat + maxLat) / 2, (minLng + maxLng) / 2), zoom);
  }

  Future<void> _useCurrentLocation() async {
    if (_locationLoading || !mounted) return;
    setState(() => _locationLoading = true);
    try {
      final position = await _location.getCurrentPosition();
      if (!mounted) return;
      _originCtrl.text = 'Minha localização atual';
      final location = PlaceLocation(
        lat: position.latitude,
        lng: position.longitude,
        formattedAddress: null,
      );
      setState(() {
        _locationReady = true;
        _locationLoading = false;
        _currentLatLng = LatLng(position.latitude, position.longitude);
      });
      await _refreshNearbyDrivers();
      await _onOriginSelected(location);
      _moveCamera(LatLng(position.latitude, position.longitude), 15);
      final address = await _maps.reverseGeocode(
        position.latitude,
        position.longitude,
      );
      if (!mounted || address == null || address.isEmpty) return;
      _originCtrl.text = address;
      setState(() {
        _origin = PlaceLocation(
          lat: position.latitude,
          lng: position.longitude,
          formattedAddress: address,
        );
      });
    } catch (error) {
      if (!mounted) return;
      setState(() {
        _locationLoading = false;
      });
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text('Não foi possível obter sua localização: $error'),
        ),
      );
    }
  }

  Future<void> _refreshNearbyDrivers() async {
    final current = _currentLatLng;
    if (current == null || _nearbyAuthFailed || _nearbyDriversLoading) return;
    _nearbyDriversLoading = true;
    try {
      final drivers = await _maps.getNearbyDrivers(
        lat: current.latitude,
        lng: current.longitude,
      );
      if (!mounted || _nearbyDriversEqual(drivers)) return;
      _pendingNearbyDrivers = List<NearbyDriver>.unmodifiable(drivers);
      if (_nearbyDriversUpdateScheduled) return;
      _nearbyDriversUpdateScheduled = true;
      WidgetsBinding.instance.endOfFrame.then((_) {
        _nearbyDriversUpdateScheduled = false;
        if (!mounted) return;
        final pending = _pendingNearbyDrivers;
        _pendingNearbyDrivers = null;
        if (pending == null || _nearbyDriversEqual(pending)) return;
        setState(() => _nearbyDrivers = pending);
      });
    } on NearbyDriversAuthError {
      // A lista de motoristas próximos é apenas decorativa na Home. Se o
      // endpoint opcional rejeitar a sessão, a tela continua utilizável para
      // buscar destino e solicitar a corrida; operações críticas continuam
      // responsáveis por validar a autenticação.
      _nearbyDriversTimer?.cancel();
      if (!mounted) return;
      setState(() => _nearbyAuthFailed = true);
    } finally {
      _nearbyDriversLoading = false;
    }
  }

  bool _nearbyDriversEqual(List<NearbyDriver> drivers) {
    if (drivers.length != _nearbyDrivers.length) return false;
    for (var index = 0; index < drivers.length; index++) {
      final next = drivers[index];
      final previous = _nearbyDrivers[index];
      if (next.id != previous.id ||
          next.vehicle != previous.vehicle ||
          next.lat != previous.lat ||
          next.lng != previous.lng) {
        return false;
      }
    }
    return true;
  }

  @override
  Widget build(BuildContext context) {
    if (ApiConfig.requireDatabaseLayouts &&
        (_layoutLoading || !_layout.fromDatabase || _layout.blocks.isEmpty)) {
      return Scaffold(
        backgroundColor: BrandColors.background,
        body: Center(
          child: _layoutLoading
              ? const CircularProgressIndicator()
              : Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    const Text(
                      'A Home do passageiro exige um layout publicado no banco.',
                    ),
                    TextButton(
                      onPressed: _loadLayout,
                      child: const Text('Tentar novamente'),
                    ),
                  ],
                ),
        ),
      );
    }
    final service = context.watch<ServiceProvider>();
    ServiceRequest? trackingRequest;
    if (_trackingRequestId != null) {
      trackingRequest = service.currentRequest?.id == _trackingRequestId
          ? service.currentRequest
          : _findRequest(service.requests, _trackingRequestId!);
    }
    final tracking = _trackingRequestId != null;
    final currentLocation = GoRouter.of(
      context,
    ).routerDelegate.currentConfiguration.uri.toString();
    final currentUri = GoRouter.of(
      context,
    ).routerDelegate.currentConfiguration.uri;
    if (currentUri.queryParameters['ratingDone'] == '1' &&
        _trackingRequestId != null) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (!mounted) return;
        _trackingTimer?.cancel();
        setState(() => _trackingRequestId = null);
        context.go('/client/home');
      });
    }
    final selectedIndex = switch (currentLocation) {
      '/client/history' => 1,
      '/client/profile' => 2,
      _ => 0,
    };
    final showBottomNavigation =
        currentLocation == '/client/home' &&
        !_destinationSearchOpen &&
        !_pickingDestinationOnMap &&
        !tracking &&
        _destination == null;

    return Scaffold(
      backgroundColor: BrandColors.background,
      body: Stack(
        children: [
          SafeArea(
            bottom: false,
            child: SingleChildScrollView(
              controller: _pageScrollController,
              padding: const EdgeInsets.only(bottom: 24),
              child: Column(
                children: [
                  if (!_destinationSearchOpen || tracking) _buildMap(),
                  if (tracking && trackingRequest?.status == 'ARRIVED')
                    _pickupPhotoBelowMap(trackingRequest!),
                  if (_destinationSearchOpen && !tracking)
                    _buildDestinationSearch()
                  else if (!tracking)
                    Container(
                      decoration: const BoxDecoration(
                        color: BrandColors.surface,
                        borderRadius: BorderRadius.vertical(
                          top: Radius.circular(28),
                        ),
                      ),
                      padding: const EdgeInsets.fromLTRB(20, 0, 20, 16),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.stretch,
                        children: [
                          if (_layout.blocks.isNotEmpty)
                            BlockRenderer(
                              layout: _layout,
                              builders: _homeBlockBuilders,
                              hasDestination: _destination != null,
                            )
                          else ...[
                            _buildRouteSummary(),
                            const SizedBox(height: 16),
                            if (_destination != null && !_editingLocations) ...[
                              const SizedBox(height: 4),
                              _buildRideOptions(),
                              const SizedBox(height: 4),
                              if (_selectedRide != null)
                                _buildPaymentMethodSelector(),
                            ],
                          ],
                          if (_destination != null && !_editingLocations) ...[
                            if (service.error != null) ...[
                              const SizedBox(height: 14),
                              Text(
                                service.error!,
                                style: const TextStyle(
                                  color: BrandColors.error,
                                ),
                              ),
                            ],
                            const SizedBox(height: 12),
                            service.loading
                                ? const Center(
                                    child: CircularProgressIndicator(),
                                  )
                                : ElevatedButton.icon(
                                    // Só libera depois que o cliente escolhe
                                    // Carro ou Moto nos cards acima.
                                    onPressed:
                                        _selectedRide == null ||
                                            (_blockOfType('payment_selector') !=
                                                    null &&
                                                _paymentMethods().isEmpty)
                                        ? null
                                        : () => _submit(service),
                                    icon: const Icon(
                                      Icons.arrow_forward_rounded,
                                    ),
                                    label: Text(
                                      'Procurar motorista de ${_categoryCtrl.text == 'moto' ? 'moto' : 'carro'}',
                                    ),
                                    style: ElevatedButton.styleFrom(
                                      backgroundColor: BrandColors.primary,
                                      foregroundColor: Colors.white,
                                      disabledBackgroundColor: const Color(
                                        0xFFD8E2F4,
                                      ),
                                      disabledForegroundColor:
                                          BrandColors.muted,
                                      minimumSize: const Size.fromHeight(56),
                                      shape: RoundedRectangleBorder(
                                        borderRadius: BorderRadius.circular(18),
                                      ),
                                    ),
                                  ),
                            if (_destination != null) ...[
                              const SizedBox(height: 12),
                              TextButton.icon(
                                onPressed: service.loading
                                    ? null
                                    : _cancelRideSelection,
                                icon: const Icon(Icons.close_rounded),
                                label: const Text('Cancelar viagem'),
                                style: TextButton.styleFrom(
                                  foregroundColor: BrandColors.error,
                                  backgroundColor: Colors.transparent,
                                  minimumSize: const Size.fromHeight(40),
                                  padding: EdgeInsets.zero,
                                ),
                              ),
                            ],
                          ],
                        ],
                      ),
                    )
                  else
                    _trackingLayout(trackingRequest),
                ],
              ),
            ),
          ),
          if (!_destinationSearchOpen && !tracking)
            Positioned(
              top: 12,
              right: 16,
              child: SizedBox(
                width: 44,
                height: 44,
                child: IconButton(
                  tooltip: 'Notificações',
                  onPressed: _showNotifications,
                  icon: Stack(
                    children: [
                      const Icon(
                        Icons.notifications_none_rounded,
                        size: 24,
                        color: BrandColors.primary,
                      ),
                      if (_notificationsUnread > 0)
                        Positioned(
                          right: 0,
                          child: Container(
                            width: 18,
                            height: 18,
                            decoration: const BoxDecoration(
                              color: BrandColors.error,
                              shape: BoxShape.circle,
                            ),
                            child: Center(
                              child: Text(
                                '$_notificationsUnread',
                                style: const TextStyle(
                                  color: Colors.white,
                                  fontSize: 10,
                                  fontWeight: FontWeight.w900,
                                ),
                              ),
                            ),
                          ),
                        ),
                    ],
                  ),
                  style: IconButton.styleFrom(
                    backgroundColor: Colors.white,
                    elevation: 2,
                    fixedSize: const Size(44, 44),
                    shape: const CircleBorder(),
                  ),
                ),
              ),
            ),
        ],
      ),
      bottomNavigationBar: showBottomNavigation
          ? Container(
              decoration: BoxDecoration(
                color: Colors.white,
                border: Border(
                  top: BorderSide(color: Colors.grey.shade200, width: 1.0),
                ),
              ),
              child: SafeArea(
                top: false,
                child: Padding(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 12,
                    vertical: 12,
                  ),
                  child: Row(
                    mainAxisAlignment: MainAxisAlignment.spaceEvenly,
                    children: [
                      _buildNavItem(
                        icon: Icons.home_outlined,
                        activeIcon: Icons.home,
                        label: 'Início',
                        index: 0,
                        selectedIndex: selectedIndex,
                        onTap: (index) => context.go('/client/home'),
                      ),
                      _buildNavItem(
                        icon: Icons.receipt_long_outlined,
                        activeIcon: Icons.receipt_long,
                        label: 'Atividade',
                        index: 1,
                        selectedIndex: selectedIndex,
                        onTap: (index) => context.go('/client/history'),
                      ),
                      _buildNavItem(
                        icon: Icons.person_outline,
                        activeIcon: Icons.person,
                        label: 'Conta',
                        index: 2,
                        selectedIndex: selectedIndex,
                        onTap: (index) => context.go('/client/profile'),
                      ),
                    ],
                  ),
                ),
              ),
            )
          : null,
    );
  }

  // Item de navegacao no estilo "pilula": fundo preto, texto/icone brancos e
  // icone maior quando selecionado, com animacao suave.
  Widget _buildNavItem({
    required IconData icon,
    required IconData activeIcon,
    required String label,
    required int index,
    required int selectedIndex,
    required Function(int) onTap,
  }) {
    final isSelected = selectedIndex == index;

    return GestureDetector(
      onTap: () => onTap(index),
      behavior: HitTestBehavior.opaque,
      child: AnimatedContainer(
        duration: const Duration(milliseconds: 250),
        curve: Curves.easeInOut,
        padding: EdgeInsets.symmetric(
          horizontal: isSelected ? 20 : 16,
          vertical: 10,
        ),
        decoration: BoxDecoration(
          color: isSelected ? Colors.black : Colors.transparent,
          borderRadius: BorderRadius.circular(25), // Formato de pilula/circular
        ),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            AnimatedSwitcher(
              duration: const Duration(milliseconds: 250),
              child: Icon(
                isSelected ? activeIcon : icon,
                key: ValueKey(isSelected),
                color: isSelected ? Colors.white : Colors.grey.shade600,
                size: isSelected ? 26 : 24, // Icone MAIOR quando selecionado
              ),
            ),
            if (isSelected) const SizedBox(width: 8),
            AnimatedSwitcher(
              duration: const Duration(milliseconds: 250),
              child: Text(
                label,
                key: ValueKey(isSelected),
                style: TextStyle(
                  color: isSelected ? Colors.white : Colors.grey.shade600,
                  fontSize: isSelected ? 14 : 12,
                  fontWeight: isSelected ? FontWeight.w700 : FontWeight.w500,
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildMap() {
    final trackedDriver =
        context.read<ServiceProvider>().currentRequest?.id == _trackingRequestId
        ? context.read<ServiceProvider>().currentRequest?.assignedDriver
        : null;
    final markers = <Marker>[
      if (_origin != null)
        osmPin(
          point: LatLng(_origin!.lat, _origin!.lng),
          icon: _mapAppearance.originIcon,
          color: _mapAppearance.originColor,
        ),
      if (_destination != null)
        osmPin(
          point: LatLng(_destination!.lat, _destination!.lng),
          icon: _mapAppearance.destinationIcon,
          color: _mapAppearance.destinationColor,
        ),
    ];
    final routePoints = _trackingRequestId != null
        ? _pickupRoute
        : _route.map((point) => LatLng(point.lat, point.lng)).toList();
    final vehicleMarkers = <MapboxVehicleMarker>[
      // Ícones de motoristas próximos somem ao traçar a rota (destino
      // escolhido) para não poluir a visualização do trajeto.
      if (_trackingRequestId == null && _destination == null)
        ..._nearbyDrivers.map(
          (driver) => MapboxVehicleMarker(
            id: 'driver-${driver.id}',
            position: LatLng(driver.lat, driver.lng),
            assetPath: driver.vehicle == 'moto'
                ? 'assets/map_markers/motorcycle.png'
                : 'assets/map_markers/car.png',
            title: driver.vehicle == 'moto' ? 'Moto' : 'Carro',
          ),
        ),
      if (trackedDriver?.lat != null && trackedDriver?.lng != null)
        MapboxVehicleMarker(
          id: 'assigned-driver',
          position: LatLng(trackedDriver!.lat!, trackedDriver.lng!),
          assetPath: trackedDriver.vehicleType == 'moto'
              ? 'assets/map_markers/motorcycle.png'
              : 'assets/map_markers/car.png',
          title: trackedDriver.vehicleType == 'moto' ? 'Moto' : 'Carro',
          pulsing: true,
        ),
    ];

    final mapHeight =
        (MediaQuery.sizeOf(context).height *
                (_trackingRequestId != null
                    ? .38
                    : (_selectedRide == null ? .52 : .43)))
            .clamp(_trackingRequestId != null ? 280.0 : 320.0, 620.0)
            .toDouble();
    return SizedBox(
      height: mapHeight,
      child: ClipRRect(
        borderRadius: const BorderRadius.vertical(bottom: Radius.circular(28)),
        child: Stack(
          children: [
            Positioned.fill(
              child: OsmMap(
                controller: _mapController,
                initialCenter:
                    _currentLatLng ?? const LatLng(-5.5058, -47.4537),
                initialZoom: 15,
                pitch: _mapTilted ? 30 : 0,
                markers: markers,
                vehicleMarkers: vehicleMarkers,
                routePoints: routePoints,
                routeColor: _mapAppearance.routeColor,
                routeStrokeWidth: _mapAppearance.routeWidth,
                onTap: _pickingDestinationOnMap
                    ? _selectDestinationOnMap
                    : null,
                myLocationEnabled: _locationReady,
                myLocation: _currentLatLng,
              ),
            ),
            if (_destination == null)
              Positioned(
                top: 16,
                left: 16,
                right: 16,
                child: Row(
                  children: [
                    _mapHeaderButton(
                      icon: Icons.menu_rounded,
                      tooltip: 'Perfil',
                      onPressed: () => context.push('/client/profile'),
                    ),
                    const SizedBox(width: 8),
                    const Spacer(),
                    Container(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 13,
                        vertical: 9,
                      ),
                      decoration: BoxDecoration(
                        color: Colors.white.withValues(alpha: .96),
                        borderRadius: BorderRadius.circular(18),
                        boxShadow: const [
                          BoxShadow(
                            color: Color(0x18000000),
                            blurRadius: 12,
                            offset: Offset(0, 4),
                          ),
                        ],
                      ),
                      child: const Row(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          Icon(
                            Icons.location_on_rounded,
                            size: 16,
                            color: BrandColors.primary,
                          ),
                          SizedBox(width: 5),
                          Text(
                            'Sua localização',
                            style: TextStyle(
                              fontSize: 12,
                              fontWeight: FontWeight.w800,
                            ),
                          ),
                        ],
                      ),
                    ),
                  ],
                ),
              ),
            if (_destination == null)
              Positioned(
                right: 16,
                bottom: 76,
                child: SizedBox(
                  width: 48,
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      _mapControlButton(
                        icon: Icons.add_rounded,
                        tooltip: 'Aumentar zoom',
                        onPressed: () => _changeMapZoom(1),
                      ),
                      const SizedBox(height: 8),
                      _mapControlButton(
                        icon: Icons.remove_rounded,
                        tooltip: 'Diminuir zoom',
                        onPressed: () => _changeMapZoom(-1),
                      ),
                      const SizedBox(height: 8),
                      _mapControlButton(
                        icon: _mapTilted
                            ? Icons.explore_rounded
                            : Icons.threed_rotation_rounded,
                        tooltip: _mapTilted
                            ? 'Voltar para a visão 2D'
                            : 'Inclinar o mapa (3D)',
                        onPressed: _toggleMapInclination,
                      ),
                    ],
                  ),
                ),
              ),
            if (_destination == null)
              Positioned(
                right: 16,
                bottom: 80,
                child: FloatingActionButton.small(
                  heroTag: 'follow_mode',
                  onPressed: _toggleFollowMode,
                  backgroundColor:
                      _followModeEnabled ? BrandColors.primary : Colors.white,
                  foregroundColor:
                      _followModeEnabled ? Colors.white : BrandColors.primary,
                  child: Icon(
                    _followModeEnabled ? Icons.navigation_rounded : Icons.explore_off_rounded,
                  ),
                ),
              ),
            if (_destination == null)
              Positioned(
                right: 16,
                bottom: 16,
                child: FloatingActionButton.small(
                  heroTag: 'recenter',
                  onPressed: _locationLoading ? null : _useCurrentLocation,
                  backgroundColor: Colors.white,
                  foregroundColor: BrandColors.primary,
                  child: _locationLoading
                      ? const SizedBox(
                          width: 18,
                          height: 18,
                          child: CircularProgressIndicator(strokeWidth: 2),
                        )
                      : const Icon(Icons.my_location_rounded),
                ),
              ),
            if (_pickingDestinationOnMap)
              Positioned(
                top: 18,
                left: 18,
                right: 18,
                child: Material(
                  color: Colors.white,
                  borderRadius: BorderRadius.circular(16),
                  elevation: 3,
                  child: const Padding(
                    padding: EdgeInsets.symmetric(horizontal: 16, vertical: 13),
                    child: Text(
                      'Toque no mapa para escolher o destino',
                      textAlign: TextAlign.center,
                      style: TextStyle(fontWeight: FontWeight.w800),
                    ),
                  ),
                ),
              ),
            if (_routeLoading) const Center(child: CircularProgressIndicator()),
          ],
        ),
      ),
    );
  }

  Widget _pickupPhotoBelowMap(ServiceRequest request) {
    final mapHeight = (MediaQuery.sizeOf(context).height * .38)
        .clamp(280.0, 620.0)
        .toDouble();
    return Padding(
      padding: const EdgeInsets.fromLTRB(20, 0, 20, 12),
      child: SizedBox(
        height: (mapHeight * .5).clamp(120.0, 190.0).toDouble(),
        width: double.infinity,
        child: ClipRRect(
          borderRadius: BorderRadius.circular(18),
          child: _pickupStreetPhoto(request.originLat, request.originLng),
        ),
      ),
    );
  }

  Widget _mapControlButton({
    required IconData icon,
    required String tooltip,
    required VoidCallback onPressed,
  }) => Material(
    color: Colors.white.withValues(alpha: .96),
    borderRadius: BorderRadius.circular(14),
    elevation: 2,
    child: IconButton(
      tooltip: tooltip,
      onPressed: onPressed,
      icon: Icon(icon, color: BrandColors.ink, size: 22),
      constraints: const BoxConstraints.tightFor(width: 44, height: 44),
      padding: EdgeInsets.zero,
    ),
  );

  void _changeMapZoom(double delta) {
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      try {
        final camera = _mapController.camera;
        final zoom = (camera.zoom + delta).clamp(3.0, 19.0).toDouble();
        _mapController.moveAndRotate(camera.center, zoom, _mapRotation);
      } catch (_) {
        // O mapa ainda pode estar montando no primeiro frame.
      }
    });
  }

  // ignore: unused_element
  Widget _buildMapRouteInfo() {
    final distance = _fareEstimate?.distanceKm ?? 0;
    final routeText = distance > 0
        ? '${distance.toStringAsFixed(1)} km'
        : 'Calculando rota...';
    final minutes = _tripMinutes();

    Widget vehicleCard({
      required IconData icon,
      required Color color,
      required String label,
      required String category,
    }) => Expanded(
      child: GestureDetector(
        onTap: () => _chooseRide(category == 'moto' ? 1 : 0, category),
        child: Container(
          padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
          decoration: BoxDecoration(
            color: Colors.white.withValues(alpha: .97),
            borderRadius: BorderRadius.circular(14),
            boxShadow: const [
              BoxShadow(
                color: Color(0x22000000),
                blurRadius: 8,
                offset: Offset(0, 3),
              ),
            ],
          ),
          child: Row(
            children: [
              Icon(icon, size: 20, color: color),
              const SizedBox(width: 7),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      label,
                      style: const TextStyle(
                        fontSize: 11,
                        fontWeight: FontWeight.w800,
                      ),
                    ),
                    Text(
                      _fareLabel(category),
                      style: TextStyle(
                        fontSize: 14,
                        fontWeight: FontWeight.w900,
                        color: color,
                      ),
                    ),
                    const SizedBox(height: 2),
                    Row(
                      children: [
                        Icon(
                          Icons.route_rounded,
                          size: 11,
                          color: BrandColors.muted,
                        ),
                        const SizedBox(width: 3),
                        Flexible(
                          child: Text(
                            routeText,
                            overflow: TextOverflow.ellipsis,
                            style: const TextStyle(
                              fontSize: 10,
                              color: BrandColors.muted,
                            ),
                          ),
                        ),
                        const SizedBox(width: 7),
                        Icon(
                          Icons.schedule_rounded,
                          size: 11,
                          color: BrandColors.muted,
                        ),
                        const SizedBox(width: 3),
                        Flexible(
                          child: Text(
                            '$minutes min',
                            overflow: TextOverflow.ellipsis,
                            style: const TextStyle(
                              fontSize: 10,
                              color: BrandColors.muted,
                            ),
                          ),
                        ),
                      ],
                    ),
                  ],
                ),
              ),
            ],
          ),
        ),
      ),
    );

    return Column(
      children: [
        Row(
          children: [
            vehicleCard(
              icon: Icons.directions_car_rounded,
              color: const Color(0xFF1565C0),
              label: 'Carro',
              category: 'carro',
            ),
            const SizedBox(width: 7),
            vehicleCard(
              icon: Icons.two_wheeler_rounded,
              color: const Color(0xFF0B8F72),
              label: 'Moto',
              category: 'moto',
            ),
          ],
        ),
      ],
    );
  }

  double _normalizeCompassHeading(double heading) {
    var normalized = heading % 360;
    if (normalized < 0) normalized += 360;
    return normalized;
  }

  void _applyMapRotation() {
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      try {
        final camera = _mapController.camera;
        _mapController.moveAndRotate(camera.center, camera.zoom, _mapRotation);
      } catch (_) {
        // O mapa ainda pode estar montando no primeiro frame.
      }
    });
  }

  void _startCompassTracking() {
    if (!_followModeEnabled) return;
    _compassSubscription?.cancel();
    try {
      _compassSubscription = magnetometerEventStream().listen((event) {
        if (!mounted) return;
        final heading = _normalizeCompassHeading(
          math.atan2(event.y, event.x) * 180 / math.pi,
        );
        final smoothed = (_currentCompassHeading * 0.8) + (heading * 0.2);
        final nextHeading = _normalizeCompassHeading(smoothed);
        if ((_currentCompassHeading - heading).abs() > 180) {
          setState(() {
            _currentCompassHeading = heading;
            _mapRotation = nextHeading;
          });
        } else {
          setState(() {
            _currentCompassHeading = nextHeading;
            _mapRotation = nextHeading;
          });
        }
        _applyMapRotation();
      }, onError: (_) {
        // O sensor pode não estar disponível em alguns dispositivos ou ambientes.
      });
    } catch (_) {
      // Alguns aparelhos e emuladores não expõem o magnetômetro.
    }
  }

  void _stopCompassTracking() {
    _compassSubscription?.cancel();
    _compassSubscription = null;
  }

  void _toggleFollowMode() {
    setState(() {
      _followModeEnabled = !_followModeEnabled;
    });

    if (_followModeEnabled) {
      _startCompassTracking();
      return;
    }

    _stopCompassTracking();
    _mapRotation = 0;
    _applyMapRotation();
  }

  void _toggleMapInclination() {
    setState(() => _mapTilted = !_mapTilted);
    // Uma rotação leve acompanha o 3D (como no app do Uber); o pitch em si é
    // aplicado pelo OsmMap.
    _mapRotation = _mapTilted ? -18 : 0;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      try {
        final camera = _mapController.camera;
        _mapController.moveAndRotate(camera.center, camera.zoom, _mapRotation);
      } catch (_) {
        // O mapa ainda pode estar montando no primeiro frame.
      }
    });
  }

  Widget _mapHeaderButton({
    required IconData icon,
    required VoidCallback onPressed,
    String? tooltip,
  }) => Tooltip(
    message: tooltip ?? '',
    child: Material(
      color: Colors.white.withValues(alpha: .96),
      borderRadius: BorderRadius.circular(18),
      elevation: 1,
      child: InkWell(
        onTap: onPressed,
        borderRadius: BorderRadius.circular(18),
        child: SizedBox(
          width: 44,
          height: 44,
          child: Icon(icon, color: BrandColors.ink, size: 21),
        ),
      ),
    ),
  );

  Widget _buildRouteSummary({
    LayoutBlock? destinationBlock,
    LayoutBlock? routeBlock,
  }) {
    if (_destinationSearchOpen) return _buildDestinationSearch();
    if (_editingLocations) return _buildEditLocations();
    if (_destination != null) return _buildTripSummary(routeBlock);
    return _buildDestinationHome(destinationBlock);
  }

  Widget _buildDestinationHome([LayoutBlock? block]) => Column(
    key: _destinationHomeKey,
    crossAxisAlignment: CrossAxisAlignment.start,
    children: [
      Text(
        block?.title ?? 'Para onde vamos hoje ?',
        style: TextStyle(
          fontSize: 20,
          fontWeight: FontWeight.w900,
          color: BrandColors.ink,
          letterSpacing: -.7,
        ),
      ),

      const SizedBox(height: 10),
      _destinationField(
        hint:
            block?.textOr(
              ' Seviço Produto ou destino   rua, número ou local',
              'placeholder',
            ) ??
            ' Seviço Produto ou destino   rua, número ou local',
      ),
      const SizedBox(height: 10),
      LayoutBuilder(
        builder: (context, constraints) {
          const gap = 10.0;
          final cardWidth = (constraints.maxWidth - gap * 2) / 3;
          return Wrap(
            spacing: gap,
            runSpacing: gap,
            children: [
              _placeShortcut(
                Icons.local_pharmacy_rounded,
                'Farmácias',
                'farmácia',
                width: cardWidth,
              ),
              _placeShortcut(
                Icons.local_hospital_rounded,
                'Hospitais',
                'hospital',
                width: cardWidth,
              ),
              _placeShortcut(
                Icons.local_grocery_store_rounded,
                'Mercados',
                'supermercado',
                width: cardWidth,
              ),
              _placeShortcut(
                Icons.restaurant_rounded,
                'Restaurantes',
                'restaurante',
                width: cardWidth,
              ),
              _placeShortcut(
                Icons.storefront_rounded,
                'Comércios',
                'comércio',
                width: cardWidth,
              ),
              _placeShortcut(
                Icons.local_gas_station_rounded,
                'Postos',
                'posto',
                width: cardWidth,
              ),
            ],
          );
        },
      ),
    ],
  );

  Widget _destinationField({
    bool autofocus = false,
    String hint = ' Seviço Produto ou destino   rua, número ou local',
  }) => AddressAutocompleteField(
    label: '',
    hint: hint,
    controller: _destCtrl,
    autofocus: autofocus,
    tokenProvider: () => context.read<AuthProvider>().token,
    biasLat: _currentLatLng?.latitude,
    biasLng: _currentLatLng?.longitude,
    onTap: () => setState(() => _destinationSearchOpen = true),
    onChanged: (_) {
      if (mounted) setState(() {});
    },
    onLocateOnMap: _startMapDestinationPicker,
    onPlaceSelected: _onDestinationSelected,
  );

  Widget _buildDestinationSearch() => Container(
    color: BrandColors.surface,
    constraints: const BoxConstraints(minHeight: 620),
    padding: const EdgeInsets.fromLTRB(20, 28, 20, 32),
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Row(
          children: [
            IconButton(
              onPressed: () => setState(() => _destinationSearchOpen = false),
              icon: const Icon(Icons.arrow_back_rounded),
            ),
            const Expanded(
              child: Text(
                'Destino, serviço ou produto desejado',
                style: TextStyle(
                  fontSize: 22,
                  fontWeight: FontWeight.w900,
                  color: BrandColors.ink,
                ),
              ),
            ),
          ],
        ),
        const SizedBox(height: 12),
        _destinationField(autofocus: true),
        if (_destCtrl.text.trim().length < 3) ...[
          Wrap(
            spacing: 10,
            runSpacing: 10,
            children: [
              _placeShortcut(
                Icons.local_pharmacy_rounded,
                'Farmácias',
                'farmácia',
              ),
              _placeShortcut(
                Icons.local_hospital_rounded,
                'Hospitais',
                'hospital',
              ),
              _placeShortcut(
                Icons.local_grocery_store_rounded,
                'Mercados',
                'supermercado',
              ),
              _placeShortcut(
                Icons.restaurant_rounded,
                'Restaurantes',
                'restaurante',
              ),
              _placeShortcut(Icons.storefront_rounded, 'Comércios', 'comércio'),
              _placeShortcut(
                Icons.local_gas_station_rounded,
                'Postos',
                'posto',
              ),
            ],
          ),
        ],
      ],
    ),
  );

  // Cor da borda/sombra dos cards de atalho de destino (grid "Para onde vamos hoje ?").
  static const Color _shortcutBorder = Color(0xFFD1D5DB); // cinza claro

  Widget _placeShortcut(
    IconData icon,
    String label,
    String searchTerm, {
    double width = 104,
  }) => InkWell(
    borderRadius: BorderRadius.circular(16),
    onTap: () {
      _destCtrl.text = searchTerm;
      setState(() => _destinationSearchOpen = true);
    },
    child: Container(
      width: width,
      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 12),
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(16),
        border: Border.all(color: _shortcutBorder),
        boxShadow: [
          BoxShadow(
            color: _shortcutBorder,
            blurRadius: 6,
            offset: const Offset(0, 2),
          ),
        ],
      ),
      child: Column(
        children: [
          Icon(icon, size: 23, color: Colors.black),
          const SizedBox(height: 6),
          Text(
            label,
            textAlign: TextAlign.center,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: const TextStyle(
              fontSize: 11,
              fontWeight: FontWeight.w700,
              color: Colors.black,
            ),
          ),
        ],
      ),
    ),
  );

  Widget _buildTripSummary([LayoutBlock? block]) => Column(
    crossAxisAlignment: CrossAxisAlignment.start,
    children: [
      Row(
        children: [
          Expanded(
            child: Text(
              block?.title ?? 'Confirme sua viagem',
              style: TextStyle(
                fontSize: 16,
                fontWeight: FontWeight.w900,
                color: BrandColors.ink,
                letterSpacing: -.7,
              ),
            ),
          ),
          if (_fareEstimate != null && (block?.flagOr('showDistance') ?? true))
            _tripMetricInline(
              Icons.route_rounded,
              '${_fareEstimate!.distanceKm.toStringAsFixed(1)} km',
            ),
          if (_fareEstimate != null &&
              (block?.flagOr('showDuration') ?? true)) ...[
            const SizedBox(width: 12),
            _tripMetricInline(Icons.schedule_rounded, '${_tripMinutes()} min'),
          ],
          PopupMenuButton<String>(
            tooltip: 'Editar viagem',
            icon: const Icon(Icons.more_horiz_rounded),
            onSelected: (value) {
              if (value == 'edit') setState(() => _editingLocations = true);
              if (value == 'cancel') _cancelRideSelection();
            },
            itemBuilder: (context) => const [
              PopupMenuItem(value: 'edit', child: Text('Editar locais')),
              PopupMenuItem(value: 'cancel', child: Text('Cancelar viagem')),
            ],
          ),
        ],
      ),
      const SizedBox(height: 5),
      _routeAddressTile(
        icon: Icons.my_location_rounded,
        label: 'Origem',
        address: _originCtrl.text.isEmpty
            ? 'Obtendo sua localização...'
            : _originCtrl.text,
      ),
      const SizedBox(height: 10),
      _routeAddressTile(
        icon: Icons.location_on_rounded,
        label: 'Destino',
        address: _destCtrl.text,
        onTap: () => setState(() => _destinationSearchOpen = true),
      ),
    ],
  );

  Widget _buildEditLocations() => Column(
    crossAxisAlignment: CrossAxisAlignment.stretch,
    children: [
      Row(
        children: [
          const Expanded(
            child: Text(
              'Editar locais',
              style: TextStyle(
                fontSize: 20,
                fontWeight: FontWeight.w900,
                color: BrandColors.ink,
              ),
            ),
          ),
          IconButton(
            tooltip: 'Fechar edição',
            onPressed: () => setState(() => _editingLocations = false),
            icon: const Icon(Icons.close_rounded),
          ),
        ],
      ),
      const SizedBox(height: 12),
      AddressAutocompleteField(
        label: 'Origem',
        hint: 'Informe o ponto de partida',
        controller: _originCtrl,
        tokenProvider: () => context.read<AuthProvider>().token,
        biasLat: _currentLatLng?.latitude,
        biasLng: _currentLatLng?.longitude,
        onPlaceSelected: _onOriginSelected,
      ),
      const SizedBox(height: 12),
      AddressAutocompleteField(
        label: 'Destino',
        hint: 'Informe para onde você vai',
        controller: _destCtrl,
        tokenProvider: () => context.read<AuthProvider>().token,
        biasLat: _currentLatLng?.latitude,
        biasLng: _currentLatLng?.longitude,
        onPlaceSelected: _onDestinationSelected,
      ),
      const SizedBox(height: 14),
      Row(
        children: [
          Expanded(
            child: OutlinedButton(
              onPressed: () => setState(() => _editingLocations = false),
              child: const Text('Cancelar'),
            ),
          ),
          const SizedBox(width: 10),
          Expanded(
            child: FilledButton.icon(
              onPressed: () {
                setState(() => _editingLocations = false);
                _updateRoute();
              },
              icon: const Icon(Icons.check_rounded),
              label: const Text('Salvar locais'),
            ),
          ),
        ],
      ),
    ],
  );

  Widget _routeAddressTile({
    required IconData icon,
    required String label,
    required String address,
    VoidCallback? onTap,
  }) => InkWell(
    onTap: onTap,
    borderRadius: BorderRadius.circular(16),
    child: Padding(
      padding: const EdgeInsets.symmetric(vertical: 3),
      child: Row(
        children: [
          Icon(icon, size: 21, color: BrandColors.primary),
          const SizedBox(width: 9),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  label,
                  style: const TextStyle(
                    fontSize: 11,
                    color: BrandColors.muted,
                  ),
                ),
                Text(
                  address,
                  maxLines: 2,
                  overflow: TextOverflow.ellipsis,
                  style: const TextStyle(fontSize: 13),
                ),
              ],
            ),
          ),
        ],
      ),
    ),
  );

  Widget _tripMetricInline(IconData icon, String text) => Row(
    mainAxisSize: MainAxisSize.min,
    children: [
      Icon(icon, size: 15, color: BrandColors.primary),
      const SizedBox(width: 4),
      Text(
        text,
        style: const TextStyle(
          fontSize: 11,
          fontWeight: FontWeight.w800,
          color: BrandColors.ink,
        ),
      ),
    ],
  );

  int _tripMinutes() {
    final km = _fareEstimate?.distanceKm ?? 0;
    final speed = _categoryCtrl.text == 'moto' ? 35 : 28;
    return math.max(1, (km / speed * 60).ceil());
  }

  /// Cards de categoria. Nenhum vem selecionado: o cliente precisa tocar em
  /// Carro ou Moto para habilitar o botão de buscar motorista.
  Widget _buildRideOptions() {
    if (_destination == null) return const SizedBox.shrink();
    final distance = _fareEstimate?.distanceKm ?? 0;
    final minutes = _tripMinutes();
    // Vem do servidor; sem layout carregado, mantém Carro e Moto.
    final optionsBlock = _blockOfType('ride_options');
    final options = optionsBlock == null
        ? const [
            RideOption(
              key: 'carro',
              label: 'Carro',
              icon: 'directions_car',
              color: Color(0xFF1565C0),
            ),
            RideOption(
              key: 'moto',
              label: 'Moto',
              icon: 'two_wheeler',
              color: Color(0xFF0B8F72),
            ),
          ]
        : _rideOptions();
    if (options.isEmpty) {
      return const Text('Nenhum meio de transporte disponível.');
    }
    Widget card(RideOption option) {
      final category = option.key;
      final color = option.color;
      final selected =
          _selectedRide != null &&
          _categoryCtrl.text.isNotEmpty &&
          _categoryCtrl.text == category;
      return Expanded(
        child: GestureDetector(
          onTap: () => _chooseRide(category == 'moto' ? 1 : 0, category),
          child: Container(
            padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
            decoration: BoxDecoration(
              color: Colors.white,
              borderRadius: BorderRadius.circular(16),
              border: Border.all(
                color: selected ? color : const Color(0xFFD9DEE7),
                width: selected ? 2 : 1,
              ),
            ),
            child: Row(
              children: [
                Icon(option.iconData, color: color, size: 20),
                const SizedBox(width: 7),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        option.label,
                        style: const TextStyle(
                          fontSize: 11,
                          fontWeight: FontWeight.w800,
                        ),
                      ),
                      Text(
                        _fareLabel(category),
                        style: TextStyle(
                          color: color,
                          fontWeight: FontWeight.w900,
                        ),
                      ),
                      Text(
                        '${distance.toStringAsFixed(1)} km · $minutes min',
                        style: const TextStyle(
                          fontSize: 10,
                          color: BrandColors.muted,
                        ),
                      ),
                    ],
                  ),
                ),
                Icon(
                  selected ? Icons.check_circle : Icons.radio_button_unchecked,
                  color: selected ? color : BrandColors.muted,
                  size: 18,
                ),
              ],
            ),
          ),
        ),
      );
    }

    if (_selectedRide != null) {
      // Resumo da escolha com rótulo e cor vindos do servidor.
      final category = _categoryCtrl.text;
      final selected = options.firstWhere(
        (o) => o.key == category,
        orElse: () => options.first,
      );
      final color = selected.color;
      return Container(
        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
        decoration: BoxDecoration(
          color: Colors.white,
          borderRadius: BorderRadius.circular(16),
          border: Border.all(color: color, width: 1.5),
        ),
        child: Row(
          children: [
            Icon(selected.iconData, color: color, size: 21),
            const SizedBox(width: 8),
            Expanded(
              child: Text(
                '${selected.label} · ${_fareLabel(category)} · $minutes min',
                style: const TextStyle(fontWeight: FontWeight.w900),
              ),
            ),
            TextButton(
              onPressed: () => setState(() => _selectedRide = null),
              child: const Text('Trocar'),
            ),
          ],
        ),
      );
    }
    return Row(
      children: [
        for (var index = 0; index < options.length; index++) ...[
          if (index > 0) const SizedBox(width: 10),
          card(options[index]),
        ],
      ],
    );
  }

  void _chooseRide(int index, String category) {
    setState(() {
      _selectedRide = index;
      _categoryCtrl.text = category;
      if (_origin != null && _destination != null) {
        _fareEstimate = FareCalculator.calculate(
          origin: _origin!,
          destination: _destination!,
          category: category,
          route: _route,
        );
      }
    });
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted || !_pageScrollController.hasClients) return;
      _pageScrollController.animateTo(
        _pageScrollController.position.maxScrollExtent,
        duration: const Duration(milliseconds: 450),
        curve: Curves.easeOut,
      );
    });
  }

  String _fareLabel(String category) {
    final estimate = _estimateFor(category);
    if (estimate == null) return 'Preço após rota';
    return 'R\$ ${estimate.price.toStringAsFixed(2).replaceAll('.', ',')}';
  }

  FareEstimate? _estimateFor(String category) {
    final origin = _origin;
    final destination = _destination;
    if (origin == null || destination == null) return null;
    return FareCalculator.calculate(
      origin: origin,
      destination: destination,
      category: category,
      route: _route,
    );
  }

  Widget _buildPaymentMethodSelector({String? title}) => Container(
    padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 11),
    decoration: BoxDecoration(
      color: Colors.white,
      borderRadius: BorderRadius.circular(20),
      border: Border.all(color: const Color(0xFFB7DCCF)),
    ),
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          title ?? 'Forma de pagamento',
          style: TextStyle(fontWeight: FontWeight.w800, color: BrandColors.ink),
        ),
        const SizedBox(height: 8),
        Builder(
          builder: (context) {
            final category = _categoryCtrl.text.isEmpty
                ? 'carro'
                : _categoryCtrl.text;
            final base = _estimateFor(category)?.price ?? 0.0;
            final direct = base * .975;
            // Multiplicadores por método; a lista e a ordem vêm do servidor.
            const factors = {
              'DIRECT': .975,
              'PIX': 1.025,
              'CARD': 1.05,
              'CASH': 1.0,
            };
            const labels = {
              'DIRECT': 'Direto',
              'PIX': 'Pix',
              'CARD': 'Cartão',
              'CASH': 'Dinheiro',
            };
            final methodsBlock = _blockOfType('payment_selector');
            final methods = methodsBlock == null
                ? const [
                    RideOption(
                      key: 'DIRECT',
                      label: 'Direto',
                      icon: 'cash',
                      color: Color(0xFF1565C0),
                    ),
                    RideOption(
                      key: 'PIX',
                      label: 'Pix',
                      icon: 'pix',
                      color: Color(0xFF1565C0),
                    ),
                    RideOption(
                      key: 'CARD',
                      label: 'Cartão',
                      icon: 'credit_card',
                      color: Color(0xFF1565C0),
                    ),
                    RideOption(
                      key: 'CASH',
                      label: 'Dinheiro',
                      icon: 'cash',
                      color: Color(0xFF1565C0),
                    ),
                  ]
                : _paymentMethods();
            if (methods.isEmpty) {
              return const Text('Nenhuma forma de pagamento disponível.');
            }
            return SingleChildScrollView(
              scrollDirection: Axis.horizontal,
              child: Row(
                children: [
                  for (var index = 0; index < methods.length; index++) ...[
                    if (index > 0) const SizedBox(width: 8),
                    _paymentOptionCard(
                      value: methods[index].key,
                      label: methods[index].label.isEmpty
                          ? (labels[methods[index].key] ?? methods[index].key)
                          : methods[index].label,
                      icon: RideOption.paymentIcon(methods[index].icon),
                      amount: base * (factors[methods[index].key] ?? 1.0),
                      directAmount: direct,
                    ),
                  ],
                ],
              ),
            );
          },
        ),
        if (_checkingCardSetup) ...[
          const SizedBox(height: 10),
          const LinearProgressIndicator(),
        ],
      ],
    ),
  );

  Widget _paymentOptionCard({
    required String value,
    required String label,
    required IconData icon,
    required double amount,
    required double directAmount,
  }) {
    final selected = _paymentMethod == value;
    final difference = amount - directAmount;
    final differenceLabel = difference.abs() < .005
        ? 'Menor valor'
        : difference > 0
        ? '+ R\$ ${difference.toStringAsFixed(2).replaceAll('.', ',')}'
        : '- R\$ ${difference.abs().toStringAsFixed(2).replaceAll('.', ',')}';
    final cardColor = selected ? Colors.black : Colors.white;
    final foregroundColor = selected ? Colors.white : Colors.black;
    return InkWell(
      onTap: _checkingCardSetup ? null : () => _changePaymentMethod(value),
      borderRadius: BorderRadius.circular(14),
      child: AnimatedContainer(
        duration: const Duration(milliseconds: 180),
        width: 108,
        height: 104,
        padding: const EdgeInsets.all(9),
        decoration: BoxDecoration(
          color: cardColor,
          borderRadius: BorderRadius.circular(14),
          border: Border.all(
            color: selected ? Colors.black : Colors.black26,
            width: selected ? 2 : 1,
          ),
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Icon(icon, size: 18, color: foregroundColor),
            const SizedBox(height: 3),
            Text(
              label,
              style: TextStyle(
                color: foregroundColor,
                fontWeight: FontWeight.w800,
              ),
            ),
            Text(
              'R\$ ${amount.toStringAsFixed(2).replaceAll('.', ',')}',
              style: TextStyle(
                color: foregroundColor,
                fontSize: 14,
                fontWeight: FontWeight.w900,
              ),
            ),
            Text(
              differenceLabel,
              style: TextStyle(
                fontSize: 10,
                color: selected ? Colors.white70 : Colors.black54,
                fontWeight: FontWeight.w700,
              ),
            ),
          ],
        ),
      ),
    );
  }

  Future<void> _changePaymentMethod(String method) async {
    if (method != 'CARD') {
      setState(() => _paymentMethod = method);
      return;
    }
    setState(() => _checkingCardSetup = true);
    try {
      final cards = await context
          .read<ServiceProvider>()
          .getSavedPaymentCards();
      if (!mounted) return;
      if (cards.isEmpty) {
        final card = await context.push<Map<String, dynamic>>(
          '/client/card-registration',
        );
        if (!mounted || card == null) return;
      }
      setState(() => _paymentMethod = 'CARD');
    } catch (error) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(error.toString().replaceFirst('Exception: ', '')),
        ),
      );
    } finally {
      if (mounted) setState(() => _checkingCardSetup = false);
    }
  }

  ServiceRequest? _findRequest(List<ServiceRequest> requests, String id) {
    for (final request in requests) {
      if (request.id == id) return request;
    }
    return null;
  }

  void _startTracking(String requestId) {
    if (!mounted) return;
    _trackingTimer?.cancel();
    _trackingRequestId = requestId;
    _refreshTracking();
    _trackingTimer = Timer.periodic(
      const Duration(seconds: 3),
      (_) => _refreshTracking(),
    );
    if (mounted) setState(() {});
  }

  Future<void> _refreshTracking() async {
    final id = _trackingRequestId;
    if (!mounted || id == null || _trackingRefreshing) return;
    _trackingRefreshing = true;
    try {
      final request = await context.read<ServiceProvider>().refreshService(id);
      if (!mounted || _trackingRequestId != id || request == null) return;
      final driver = request.assignedDriver;
      if (![
            'ACCEPTED',
            'MISSED_PICKUP',
            'ARRIVED',
            'IN_PROGRESS',
          ].contains(request.status) ||
          driver?.lat == null ||
          driver?.lng == null) {
        setState(() {
          _pickupRoute = [];
          _pickupRouteKey = null;
        });
        return;
      }
      final lat = request.status == 'IN_PROGRESS'
          ? request.destLat
          : request.originLat;
      final lng = request.status == 'IN_PROGRESS'
          ? request.destLng
          : request.originLng;
      if (lat == null || lng == null) return;
      final key =
          '$id:${request.status}:${driver!.lat!.toStringAsFixed(4)}:${driver.lng!.toStringAsFixed(4)}:$lat:$lng';
      if (_pickupRouteKey == key) return;
      final route = await _maps.getRoute(
        originLat: driver.lat!,
        originLng: driver.lng!,
        destLat: lat,
        destLng: lng,
      );
      if (!mounted || _trackingRequestId != id) return;
      setState(() {
        _pickupRoute = route.map((p) => LatLng(p.lat, p.lng)).toList();
        _pickupRouteKey = route.length >= 2 ? key : null;
      });
      fitMapToPoints(_mapController, [
        LatLng(driver.lat!, driver.lng!),
        LatLng(lat, lng),
        ..._pickupRoute,
      ]);
    } catch (_) {
      // A próxima atualização tenta novamente sem interromper o acompanhamento.
    } finally {
      _trackingRefreshing = false;
    }
  }

  Widget _buildTrackingPanel(ServiceRequest? request) {
    if (request == null) {
      return const Padding(
        padding: EdgeInsets.all(4),
        child: CircularProgressIndicator(),
      );
    }
    final driver = request.assignedDriver;
    final status = switch (request.status) {
      'PENDING' => 'Notificando motoristas',
      'OFFERED' => 'Aguardando resposta',
      'ACCEPTED' => 'Motorista a caminho',
      'MISSED_PICKUP' => 'Motorista passou do ponto — aguardando retorno',
      'ARRIVED' => 'Motorista chegou',
      'IN_PROGRESS' => 'Viagem em andamento',
      'COMPLETED' => 'Viagem concluída',
      _ => 'Acompanhando viagem',
    };
    return Transform.translate(
      offset: const Offset(0, -18),
      child: Container(
        width: double.infinity,
        padding: const EdgeInsets.fromLTRB(20, 22, 20, 30),
        decoration: const BoxDecoration(
          color: BrandColors.surface,
          borderRadius: BorderRadius.vertical(top: Radius.circular(28)),
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            const Text(
              'SUA VIAGEM',
              style: TextStyle(
                fontSize: 11,
                fontWeight: FontWeight.w800,
                letterSpacing: 1.2,
                color: BrandColors.primary,
              ),
            ),
            if (request.startPin != null &&
                request.startPin!.isNotEmpty &&
                [
                  'ACCEPTED',
                  'MISSED_PICKUP',
                  'ARRIVED',
                ].contains(request.status)) ...[
              const SizedBox(height: 8),
              Container(
                width: double.infinity,
                padding: const EdgeInsets.symmetric(
                  horizontal: 14,
                  vertical: 10,
                ),
                decoration: BoxDecoration(
                  color: Colors.black,
                  borderRadius: BorderRadius.circular(14),
                  border: Border.all(color: Colors.black),
                ),
                child: Row(
                  children: [
                    const Icon(Icons.lock_rounded, color: Colors.white),
                    const SizedBox(width: 8),
                    const Expanded(
                      child: Text(
                        'PIN do embarque',
                        style: TextStyle(
                          fontWeight: FontWeight.w800,
                          color: Colors.white,
                        ),
                      ),
                    ),
                    Text(
                      request.startPin!,
                      style: const TextStyle(
                        color: Colors.white,
                        fontSize: 22,
                        fontWeight: FontWeight.w900,
                        letterSpacing: 3,
                      ),
                    ),
                  ],
                ),
              ),
            ],

            const SizedBox(height: 10),
            Container(
              width: double.infinity,
              padding: const EdgeInsets.fromLTRB(14, 10, 14, 14),
              decoration: BoxDecoration(
                color: Colors.white,
                borderRadius: BorderRadius.circular(24),
              ),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    children: [
                      Icon(
                        driver == null
                            ? Icons.radar_rounded
                            : Icons.directions_car_filled_rounded,
                        color: driver == null
                            ? BrandColors.secondary
                            : BrandColors.primary,
                      ),
                      const SizedBox(width: 10),
                      Expanded(
                        child: Text(
                          status,
                          style: const TextStyle(
                            fontSize: 16,
                            fontWeight: FontWeight.w800,
                            color: BrandColors.ink,
                          ),
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 10),
                  _routeAddressTile(
                    icon: Icons.radio_button_checked,
                    label: 'Origem',
                    address: request.originAddress,
                  ),
                  const SizedBox(height: 10),
                  _routeAddressTile(
                    icon: Icons.location_on_rounded,
                    label: 'Destino',
                    address: request.destAddress ?? 'Destino não informado',
                  ),
                  if (driver != null) ...[
                    const Divider(height: 28),
                    Row(
                      children: [
                        CircleAvatar(
                          radius: 23,
                          backgroundColor: const Color(0xFFEAF0FF),
                          child: Icon(
                            driver.vehicleType == 'moto'
                                ? Icons.two_wheeler_rounded
                                : Icons.directions_car_filled_rounded,
                            color: BrandColors.primary,
                          ),
                        ),
                        const SizedBox(width: 12),
                        Expanded(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text(
                                driver.vehicleType == 'moto' ? 'Moto' : 'Carro',
                                style: const TextStyle(
                                  fontWeight: FontWeight.w800,
                                  fontSize: 16,
                                ),
                              ),
                              Text(
                                '${driver.vehicleColor ?? 'Veículo'} ${driver.vehicleModel ?? ''}',
                                style: const TextStyle(
                                  color: BrandColors.muted,
                                ),
                              ),
                            ],
                          ),
                        ),
                        if (driver.vehiclePlate != null)
                          Text(
                            driver.vehiclePlate!,
                            style: const TextStyle(fontWeight: FontWeight.w900),
                          ),
                      ],
                    ),
                  ],
                  if (request.suggestedPrice != null) ...[
                    const SizedBox(height: 18),
                    Text(
                      'Preço estimado  R\$ ${request.suggestedPrice!.toStringAsFixed(2).replaceAll('.', ',')}',
                      style: const TextStyle(
                        fontWeight: FontWeight.w900,
                        color: BrandColors.primary,
                      ),
                    ),
                  ],
                  if (request.paymentStatus == 'PAID') ...[
                    const SizedBox(height: 10),
                    const Row(
                      children: [
                        Icon(Icons.payments_rounded, color: Color(0xFF168A55)),
                        SizedBox(width: 8),
                        Text(
                          'Pagamento em dinheiro recebido',
                          style: TextStyle(
                            fontWeight: FontWeight.w800,
                            color: Color(0xFF168A55),
                          ),
                        ),
                      ],
                    ),
                  ],
                  const SizedBox(height: 16),
                  _trackingProgressBar(request.status),
                ],
              ),
            ),
            if ([
              'PENDING',
              'OFFERED',
              'ACCEPTED',
            ].contains(request.status)) ...[
              const SizedBox(height: 12),
              OutlinedButton.icon(
                onPressed: () => _cancelTracking(request.id),
                icon: const Icon(Icons.close_rounded),
                label: const Text('Cancelar corrida'),
                style: OutlinedButton.styleFrom(
                  minimumSize: const Size.fromHeight(48),
                  foregroundColor: const Color(0xFFB42318),
                  side: const BorderSide(color: Color(0xFFF0B5B0)),
                ),
              ),
            ],
            if (request.status == 'COMPLETED') ...[
              if (request.paymentStatus != 'PAID' &&
                  request.paymentMethod == 'PIX') ...[
                const SizedBox(height: 14),
                FilledButton.icon(
                  onPressed: () => _payCompletedRideWithPix(request),
                  icon: const Icon(Icons.pix_rounded),
                  label: const Text('Pagar corrida com Pix'),
                  style: FilledButton.styleFrom(
                    backgroundColor: const Color(0xFF168A55),
                    foregroundColor: Colors.white,
                    minimumSize: const Size.fromHeight(52),
                  ),
                ),
              ],
              const SizedBox(height: 18),
              ElevatedButton.icon(
                onPressed: () => context.push('/client/rating/${request.id}'),
                icon: const Icon(Icons.star_rounded),
                label: const Text('Avaliar viagem'),
                style: ElevatedButton.styleFrom(
                  minimumSize: const Size.fromHeight(54),
                  backgroundColor: BrandColors.primary,
                  foregroundColor: Colors.white,
                ),
              ),
              const SizedBox(height: 8),
              TextButton(
                onPressed: _skipRating,
                child: const Text('Pular avaliação'),
              ),
            ],
          ],
        ),
      ),
    );
  }

  Widget _trackingLayout(ServiceRequest? request) => ScreenLayoutBody(
    screenKey: 'client_ride_status',
    tokenProvider: () => context.read<AuthProvider>().token,
    expandNativeContent: false,
    useChildWhenUnconfigured: true,
    actions: {
      'ride.cancel': (_) async {
        if (request != null) await _cancelTracking(request.id);
      },
      'ride.pay': (_) async {
        if (request != null) await _payCompletedRideWithPix(request);
      },
      'ride.review': (_) async {
        if (request != null) await context.push('/client/rating/${request.id}');
      },
      'navigation.client.home': (_) async => context.go('/client/home'),
    },
    child: _buildTrackingPanel(request),
  );

  Widget _pickupStreetPhoto(double lat, double lng) {
    // Foto real do ponto de embarque (Google Street View via backend).
    final token = context.read<AuthProvider>().token;
    final uri =
        '${ApiConfig.baseUrl}/geo/streetview/photo?lat=$lat&lng=$lng&width=640&height=360';
    return Image.network(
      uri,
      fit: BoxFit.cover,
      headers: token == null ? null : {'Authorization': 'Bearer $token'},
      loadingBuilder: (context, child, progress) => progress == null
          ? child
          : const Center(child: CircularProgressIndicator()),
      errorBuilder: (_, _, _) => Container(
        color: const Color(0xFFE8EDF5),
        alignment: Alignment.center,
        padding: const EdgeInsets.all(16),
        child: const Text(
          'Foto do local indisponível para este ponto.',
          textAlign: TextAlign.center,
        ),
      ),
    );
  }

  Widget _trackingProgressBar(String status) {
    final progress = switch (status) {
      'PENDING' || 'OFFERED' => 0.25,
      'ACCEPTED' => 0.50,
      'ARRIVED' => 0.75,
      'IN_PROGRESS' => 0.90,
      'COMPLETED' => 1.0,
      _ => 0.1,
    };
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Row(
          mainAxisAlignment: MainAxisAlignment.spaceBetween,
          children: [
            Text(
              'Etapa da corrida',
              style: TextStyle(
                fontSize: 12,
                fontWeight: FontWeight.bold,
                color: Colors.grey.shade700,
              ),
            ),
            Text(
              switch (status) {
                'PENDING' || 'OFFERED' => 'Buscando motorista',
                'ACCEPTED' => 'A caminho',
                'MISSED_PICKUP' => 'Aguardando retorno',
                'ARRIVED' => 'Aguardando embarque',
                'IN_PROGRESS' => 'Em viagem',
                'COMPLETED' => 'Concluída',
                _ => 'Encerrada',
              },
              style: const TextStyle(
                fontSize: 12,
                fontWeight: FontWeight.w900,
                color: BrandColors.primary,
              ),
            ),
          ],
        ),
        const SizedBox(height: 6),
        ClipRRect(
          borderRadius: BorderRadius.circular(8),
          child: LinearProgressIndicator(
            value: progress,
            minHeight: 8,
            backgroundColor: Colors.grey.shade200,
            valueColor: const AlwaysStoppedAnimation<Color>(
              BrandColors.primary,
            ),
          ),
        ),
      ],
    );
  }

  Future<void> _cancelTracking(String requestId) async {
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        backgroundColor: Colors.white,
        title: const Text('Cancelar corrida?'),
        content: const Text(
          'Se o motorista ainda não saiu, você não paga nada. Após a partida, '
          'a taxa é proporcional ao tempo, distância e valor da corrida e entra '
          'na sua próxima viagem. Se o motorista cancelar, você não paga.',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context, false),
            child: const Text('Voltar'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(context, true),
            child: const Text('Cancelar corrida'),
          ),
        ],
      ),
    );
    if (confirmed != true || !mounted) return;
    try {
      await context.read<ServiceProvider>().updateStatus(
        requestId,
        'CANCELLED',
        reason: 'Cancelamento solicitado pelo passageiro',
      );
      _trackingTimer?.cancel();
      if (mounted) setState(() => _trackingRequestId = null);
    } catch (error) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text('Não foi possível cancelar: $error')),
        );
      }
    }
  }

  void _skipRating() {
    _trackingTimer?.cancel();
    if (!mounted) return;
    setState(() => _trackingRequestId = null);
    ScaffoldMessenger.of(
      context,
    ).showSnackBar(const SnackBar(content: Text('Avaliação ignorada.')));
  }

  Future<void> _payCompletedRideWithPix(ServiceRequest request) async {
    try {
      final checkout = await context
          .read<ServiceProvider>()
          .createPaymentCheckout(request.id);
      if (!mounted) return;
      final pix = checkout['pix'] as Map<String, dynamic>?;
      final code = pix?['qrCode'] as String?;
      if (code == null || code.isEmpty) {
        throw Exception('O Mercado Pago não retornou o código Pix');
      }
      await showDialog<void>(
        context: context,
        builder: (_) => PixPaymentDialog(
          qrCodeBase64: pix?['qrCodeBase64'] as String?,
          qrCodeText: code,
          amount:
              (checkout['amount'] as num?)?.toDouble() ?? request.finalAmount,
          onPaymentConfirmed: () =>
              context.read<ServiceProvider>().refreshService(request.id),
        ),
      );
    } catch (error) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(error.toString().replaceFirst('Exception: ', '')),
        ),
      );
    }
  }

  Future<void> _submit(ServiceProvider service) async {
    var origin = _origin;
    var destination = _destination;
    if (!_maps.isConfigured) {
      origin ??= _manualLocation(_originLatCtrl, _originLngCtrl, _originCtrl);
      destination ??= _manualLocation(_destLatCtrl, _destLngCtrl, _destCtrl);
    }
    if (origin == null || destination == null) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text(
            'Selecione origem e destino ou informe as coordenadas nos detalhes.',
          ),
        ),
      );
      return;
    }
    if (_categoryCtrl.text.trim().isEmpty) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Escolha Carro ou Moto para continuar.')),
      );
      return;
    }
    try {
      _requestIdempotencyKey ??=
          'ride:${DateTime.now().microsecondsSinceEpoch}';
      final request = await service.createService(
        title: _titleCtrl.text.trim(),
        category: _categoryCtrl.text.trim(),
        originAddress: origin.formattedAddress ?? _originCtrl.text,
        originLat: origin.lat,
        originLng: origin.lng,
        destAddress: destination.formattedAddress ?? _destCtrl.text,
        destLat: destination.lat,
        destLng: destination.lng,
        paymentMethod: _paymentMethod,
        idempotencyKey: _requestIdempotencyKey,
      );
      _requestIdempotencyKey = null;
      if (mounted) _startTracking(request.id);
    } catch (error) {
      if (mounted) {
        ScaffoldMessenger.of(
          context,
        ).showSnackBar(SnackBar(content: Text(error.toString())));
      }
    }
  }

  PlaceLocation? _manualLocation(
    TextEditingController lat,
    TextEditingController lng,
    TextEditingController address,
  ) {
    final latitude = double.tryParse(lat.text.replaceAll(',', '.'));
    final longitude = double.tryParse(lng.text.replaceAll(',', '.'));
    if (latitude == null ||
        longitude == null ||
        latitude == 0 ||
        longitude == 0) {
      return null;
    }
    return PlaceLocation(
      lat: latitude,
      lng: longitude,
      formattedAddress: address.text,
    );
  }
}
```

## File: lib/screens/client/client_profile.dart
```dart
import 'package:flutter/material.dart';
import 'package:go_router/go_router.dart';
import 'package:provider/provider.dart';

import '../../providers/auth_provider.dart';
import '../../providers/service_provider.dart';
import '../../models/service_model.dart';
import '../../theme/brand_theme.dart';
import '../../widgets/account_deletion_button.dart';
import '../../services/support_service.dart';
import '../../widgets/screen_layout_body.dart';

class ClientProfileScreen extends StatefulWidget {
  const ClientProfileScreen({super.key});

  @override
  State<ClientProfileScreen> createState() => _ClientProfileScreenState();
}

class _ClientProfileScreenState extends State<ClientProfileScreen> {
  String _screenTitle = 'Perfil';

  Future<void> _openSupport() async {
    final subject = TextEditingController();
    final message = TextEditingController();
    final send = await showDialog<bool>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        title: const Text('Falar com suporte'),
        content: SingleChildScrollView(
          child: Column(
            children: [
              TextField(
                controller: subject,
                decoration: const InputDecoration(labelText: 'Assunto'),
              ),
              TextField(
                controller: message,
                minLines: 4,
                maxLines: 7,
                decoration: const InputDecoration(
                  labelText: 'Como podemos ajudar?',
                ),
              ),
            ],
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(dialogContext, false),
            child: const Text('Cancelar'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(dialogContext, true),
            child: const Text('Enviar'),
          ),
        ],
      ),
    );
    if (send != true || !mounted) return;
    try {
      await SupportService(
        () => context.read<AuthProvider>().token,
      ).createTicket(
        subject: subject.text.trim(),
        message: message.text.trim(),
      );
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(content: Text('Solicitação enviada ao suporte.')),
        );
      }
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text(e.toString().replaceFirst('Exception: ', ''))),
        );
      }
    }
  }

  Future<void> _editPersonalData() async {
    final user = context.read<AuthProvider>().user;
    final name = TextEditingController(text: user?.name ?? '');
    final phone = TextEditingController(text: user?.phone ?? '');
    final email = TextEditingController(text: user?.email ?? '');
    final save = await showDialog<bool>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        title: const Text('Dados pessoais'),
        content: SingleChildScrollView(
          child: Column(
            children: [
              TextField(
                controller: name,
                decoration: const InputDecoration(labelText: 'Nome'),
              ),
              TextField(
                controller: phone,
                keyboardType: TextInputType.phone,
                decoration: const InputDecoration(labelText: 'Telefone'),
              ),
              TextField(
                controller: email,
                keyboardType: TextInputType.emailAddress,
                decoration: const InputDecoration(labelText: 'E-mail'),
              ),
            ],
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(dialogContext, false),
            child: const Text('Cancelar'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(dialogContext, true),
            child: const Text('Salvar'),
          ),
        ],
      ),
    );
    if (save != true || !mounted) return;
    try {
      await context.read<AuthProvider>().updateProfile(
        name: name.text.trim(),
        phone: phone.text.trim(),
        email: email.text.trim(),
      );
      if (mounted) {
        ScaffoldMessenger.of(
          context,
        ).showSnackBar(const SnackBar(content: Text('Perfil atualizado.')));
      }
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text(e.toString().replaceFirst('Exception: ', ''))),
        );
      }
    }
  }

  Future<void> _changePassword() async {
    final current = TextEditingController();
    final next = TextEditingController();
    final save = await showDialog<bool>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        title: const Text('Alterar senha'),
        content: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            TextField(
              controller: current,
              obscureText: true,
              decoration: const InputDecoration(labelText: 'Senha atual'),
            ),
            TextField(
              controller: next,
              obscureText: true,
              decoration: const InputDecoration(
                labelText: 'Nova senha (mínimo 8 caracteres)',
              ),
            ),
          ],
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(dialogContext, false),
            child: const Text('Cancelar'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(dialogContext, true),
            child: const Text('Alterar'),
          ),
        ],
      ),
    );
    if (save != true || !mounted) return;
    try {
      await context.read<AuthProvider>().changePassword(
        currentPassword: current.text,
        newPassword: next.text,
      );
      if (mounted) context.go('/login');
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text(e.toString().replaceFirst('Exception: ', ''))),
        );
      }
    }
  }

  Future<void> _logout() async {
    await context.read<AuthProvider>().logout();
    if (mounted) context.go('/login');
  }

  @override
  Widget build(BuildContext context) {
    final user = context.watch<AuthProvider>().user;
    return Scaffold(
      backgroundColor: BrandColors.background,
      appBar: AppBar(
        title: Text(_screenTitle),
        leading: IconButton(
          onPressed: () {
            if (context.canPop()) {
              context.pop();
            } else {
              context.go('/client/home');
            }
          },
          icon: const Icon(Icons.arrow_back_rounded),
        ),
      ),
      body: ScreenLayoutBody(
        screenKey: 'client_profile',
        tokenProvider: () => context.read<AuthProvider>().token,
        renderScreenTitle: false,
        onLayoutLoaded: (layout) {
          final title = layout.screenTitle;
          if (mounted && title != null && title != _screenTitle) {
            setState(() => _screenTitle = title);
          }
        },
        actions: {
          'client.profile.update': (values) async {
            await context.read<AuthProvider>().updateProfile(
              name: values['name']?.toString() ?? '',
              phone: values['phone']?.toString() ?? '',
              email: values['email']?.toString() ?? '',
            );
          },
          'client.password.change': (values) async {
            await context.read<AuthProvider>().changePassword(
              currentPassword: values['currentPassword']?.toString() ?? '',
              newPassword: values['newPassword']?.toString() ?? '',
            );
            if (context.mounted) context.go('/login');
          },
          'client.support.create': (values) async {
            await SupportService(
              () => context.read<AuthProvider>().token,
            ).createTicket(
              subject: values['subject']?.toString() ?? '',
              message: values['message']?.toString() ?? '',
            );
          },
          'auth.logout': (_) => _logout(),
          'navigation.client.history': (_) async {
            await context.push('/client/history');
          },
          'navigation.client.notifications': (_) async {
            await context.push('/client/notifications');
          },
          'navigation.client.home': (_) async {
            context.go('/client/home');
          },
        },
        child: ListView(
          padding: const EdgeInsets.fromLTRB(20, 12, 20, 32),
          children: [
            _ProfileHeader(
              name: user?.name ?? 'Cliente',
              email: user?.email,
              phone: user?.phone,
            ),
            const SizedBox(height: 18),
            _SectionCard(
              title: 'Sua conta',
              children: [
                _ProfileTile(
                  Icons.person_outline_rounded,
                  'Dados pessoais',
                  'Nome, telefone e e-mail',
                  onTap: _editPersonalData,
                ),
                _ProfileTile(
                  Icons.lock_outline_rounded,
                  'Segurança',
                  'Senha e acesso à conta',
                  onTap: _changePassword,
                ),
                _ProfileTile(
                  Icons.notifications_none_rounded,
                  'Notificações',
                  'Preferências de avisos',
                  onTap: () => context.push('/client/notifications'),
                ),
                _ProfileTile(
                  Icons.logout_rounded,
                  'Sair',
                  'Encerrar sessão atual',
                  onTap: _logout,
                ),
              ],
            ),
            const SizedBox(height: 14),
            _SectionCard(
              title: 'Sua experiência',
              children: [
                _ProfileTile(
                  Icons.credit_card_rounded,
                  'Pagamentos',
                  'Formas de pagamento',
                ),
                _ProfileTile(
                  Icons.receipt_long_outlined,
                  'Histórico de viagens',
                  'Veja suas corridas anteriores',
                  onTap: () => context.push('/client/history'),
                ),
                _ProfileTile(
                  Icons.help_outline_rounded,
                  'Ajuda e suporte',
                  'Fale com o VeloDireto',
                  onTap: _openSupport,
                ),
              ],
            ),
            const SizedBox(height: 22),
            const Text(
              'Zona de segurança',
              style: TextStyle(fontSize: 14, fontWeight: FontWeight.w900),
            ),
            const SizedBox(height: 6),
            const Text(
              'Para excluir sua conta, será necessário confirmar sua senha.',
              style: TextStyle(color: BrandColors.muted),
            ),
            const SizedBox(height: 8),
            const AccountDeletionButton(),
          ],
        ),
      ),
    );
  }
}

class ClientHistoryScreen extends StatefulWidget {
  const ClientHistoryScreen({super.key});

  @override
  State<ClientHistoryScreen> createState() => _ClientHistoryScreenState();
}

class _ClientHistoryScreenState extends State<ClientHistoryScreen> {
  bool _loading = true;
  String? _error;
  String _screenTitle = 'Histórico de viagens';

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) async {
      try {
        await context.read<ServiceProvider>().loadServices();
      } catch (e) {
        _error = e.toString().replaceFirst('Exception: ', '');
      }
      if (mounted) setState(() => _loading = false);
    });
  }

  @override
  Widget build(BuildContext context) {
    final requests = context.watch<ServiceProvider>().requests;
    return Scaffold(
      backgroundColor: BrandColors.background,
      appBar: AppBar(
        title: Text(_screenTitle),
        leading: IconButton(
          tooltip: 'Voltar',
          icon: const Icon(Icons.arrow_back_rounded),
          onPressed: () {
            if (context.canPop()) {
              context.pop();
            } else {
              context.go('/client/profile');
            }
          },
        ),
      ),
      body: ScreenLayoutBody(
        screenKey: 'client_history',
        tokenProvider: () => context.read<AuthProvider>().token,
        renderScreenTitle: false,
        onLayoutLoaded: (layout) {
          final title = layout.screenTitle;
          if (mounted && title != null && title != _screenTitle) {
            setState(() => _screenTitle = title);
          }
        },
        actions: {
          'navigation.client.home': (_) async {
            context.go('/client/home');
          },
        },
        child: _loading
            ? const Center(child: CircularProgressIndicator())
            : _error != null
            ? Center(child: Text(_error!))
            : requests.isEmpty
            ? const Center(child: Text('Você ainda não fez viagens.'))
            : ListView.separated(
                padding: const EdgeInsets.all(16),
                itemCount: requests.length,
                separatorBuilder: (_, _) => const SizedBox(height: 10),
                itemBuilder: (_, index) =>
                    _HistoryTile(request: requests[index]),
              ),
      ),
    );
  }
}

class _HistoryTile extends StatelessWidget {
  final ServiceRequest request;
  const _HistoryTile({required this.request});

  @override
  Widget build(BuildContext context) => Card(
    child: ListTile(
      leading: const CircleAvatar(child: Icon(Icons.route_rounded)),
      title: Text(
        request.destAddress ?? 'Destino não informado',
        maxLines: 2,
        overflow: TextOverflow.ellipsis,
      ),
      subtitle: Text(
        '${request.status} • ${request.createdAt.day.toString().padLeft(2, '0')}/${request.createdAt.month.toString().padLeft(2, '0')}/${request.createdAt.year}',
      ),
      trailing: request.suggestedPrice == null
          ? null
          : Text('R\$ ${request.suggestedPrice!.toStringAsFixed(2)}'),
    ),
  );
}

class _ProfileHeader extends StatelessWidget {
  final String name;
  final String? email;
  final String? phone;

  const _ProfileHeader({required this.name, this.email, this.phone});

  @override
  Widget build(BuildContext context) => Container(
    padding: const EdgeInsets.all(20),
    decoration: BoxDecoration(
      color: Colors.white,
      borderRadius: BorderRadius.circular(24),
      boxShadow: const [
        BoxShadow(
          color: Color(0x14000000),
          blurRadius: 14,
          offset: Offset(0, 5),
        ),
      ],
    ),
    child: Row(
      children: [
        const CircleAvatar(
          radius: 32,
          backgroundColor: Color(0xFFEDE7F6),
          child: Icon(
            Icons.person_rounded,
            size: 34,
            color: BrandColors.primary,
          ),
        ),
        const SizedBox(width: 16),
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                name,
                style: const TextStyle(
                  fontSize: 20,
                  fontWeight: FontWeight.w900,
                ),
              ),
              if (email != null && email!.isNotEmpty)
                Text(email!, style: const TextStyle(color: BrandColors.muted)),
              if (phone != null && phone!.isNotEmpty)
                Text(phone!, style: const TextStyle(color: BrandColors.muted)),
            ],
          ),
        ),
      ],
    ),
  );
}

class _SectionCard extends StatelessWidget {
  final String title;
  final List<Widget> children;
  const _SectionCard({required this.title, required this.children});

  @override
  Widget build(BuildContext context) => Container(
    decoration: BoxDecoration(
      color: Colors.white,
      borderRadius: BorderRadius.circular(20),
    ),
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(18, 16, 18, 4),
          child: Text(
            title,
            style: const TextStyle(fontWeight: FontWeight.w900),
          ),
        ),
        ...children,
      ],
    ),
  );
}

class _ProfileTile extends StatelessWidget {
  final IconData icon;
  final String title;
  final String subtitle;
  final VoidCallback? onTap;
  const _ProfileTile(this.icon, this.title, this.subtitle, {this.onTap});

  @override
  Widget build(BuildContext context) => ListTile(
    leading: Icon(icon, color: BrandColors.primary),
    title: Text(title, style: const TextStyle(fontWeight: FontWeight.w700)),
    subtitle: Text(subtitle),
    trailing: const Icon(Icons.chevron_right_rounded),
    onTap:
        onTap ??
        () => ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text('$title ainda não está disponível.')),
        ),
  );
}
```

## File: lib/screens/client/food_screen.dart
```dart
import 'dart:async';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:go_router/go_router.dart';
import 'package:provider/provider.dart';
import '../../providers/auth_provider.dart';
import '../../providers/location_provider.dart';
import '../../services/food_service.dart';
import '../../theme/brand_theme.dart';
import '../../widgets/screen_layout_body.dart';

class FoodScreen extends StatefulWidget {
  const FoodScreen({super.key});
  @override
  State<FoodScreen> createState() => _FoodScreenState();
}

class _FoodScreenState extends State<FoodScreen> {
  final _search = TextEditingController();
  final _location = LocationProvider();
  late final FoodService _service;
  Timer? _debounce;
  List<FoodPlace> _places = [];
  String _category = '';
  String? _error;
  String _screenTitle = 'Comer em Imperatriz';
  bool _loading = true, _fallback = false, _locating = true;
  int _request = 0;
  double _lat = -5.5266, _lng = -47.4777;

  @override
  void initState() {
    super.initState();
    _service = FoodService(
      tokenProvider: () => context.read<AuthProvider>().token,
    );
    WidgetsBinding.instance.addPostFrameCallback((_) => _locate());
  }

  Future<void> _locate() async {
    try {
      final position = await _location.getCurrentPosition();
      _lat = position.latitude;
      _lng = position.longitude;
    } catch (_) {
      _fallback = true;
    }
    _locating = false;
    if (mounted) await _load();
  }

  Future<void> _load() async {
    if (_locating || !mounted) return;
    final request = ++_request;
    setState(() {
      _loading = true;
      _error = null;
    });
    try {
      final places = await _service.nearby(
        lat: _lat,
        lng: _lng,
        category: _category,
        query: _search.text,
      );
      if (!mounted || request != _request) return;
      setState(() {
        _places = places;
        _loading = false;
      });
    } catch (_) {
      if (!mounted || request != _request) return;
      setState(() {
        _error =
            'Não foi possível carregar. Verifique sua conexão e tente novamente.';
        _loading = false;
      });
    }
  }

  @override
  void dispose() {
    _debounce?.cancel();
    _search.dispose();
    _location.dispose();
    _service.dispose();
    super.dispose();
  }

  Future<void> _copy(String value) async {
    await Clipboard.setData(ClipboardData(text: value));
    if (!mounted) return;
    ScaffoldMessenger.of(
      context,
    ).showSnackBar(const SnackBar(content: Text('Copiado')));
  }

  IconData _icon(FoodPlace place) => switch (place.categoryKey) {
    'pizza' => Icons.local_pizza_rounded,
    'burger' => Icons.lunch_dining_rounded,
    'espetinho' => Icons.outdoor_grill_rounded,
    'acai' => Icons.local_drink_rounded,
    'ice_cream' => Icons.icecream_rounded,
    'fast_food' => Icons.fastfood_rounded,
    'cafe' => Icons.local_cafe_rounded,
    'bakery' => Icons.bakery_dining_rounded,
    'pub' => Icons.local_bar_rounded,
    'food_court' => Icons.storefront_rounded,
    _ => Icons.restaurant_rounded,
  };

  @override
  Widget build(BuildContext context) => Scaffold(
    backgroundColor: BrandColors.background,
    appBar: AppBar(title: Text(_screenTitle)),
    body: ScreenLayoutBody(
      screenKey: 'client_food',
      tokenProvider: () => context.read<AuthProvider>().token,
      renderScreenTitle: false,
      onLayoutLoaded: (layout) {
        final title = layout.screenTitle;
        if (mounted && title != null && title != _screenTitle) {
          setState(() => _screenTitle = title);
        }
      },
      controllers: {'query': _search},
      actions: {
        'food.search': (values) async {
          _search.text = values['query']?.toString() ?? _search.text;
          await _load();
        },
        'food.filter': (values) async {
          final category = values['category']?.toString();
          if (category != null) _category = category;
          await _load();
        },
        'food.open_place': (values) async {
          final id = values['placeId']?.toString();
          final place = id == null
              ? null
              : _places.cast<FoodPlace?>().firstWhere(
                  (candidate) => candidate?.text('id') == id,
                  orElse: () => null,
                );
          if (place != null) _details(place);
        },
        'navigation.client.home': (_) async => context.go('/client/home'),
      },
      child: RefreshIndicator(
        onRefresh: _load,
        child: ListView(
          physics: const AlwaysScrollableScrollPhysics(),
          padding: const EdgeInsets.all(16),
          children: [
            TextField(
              controller: _search,
              maxLength: 100,
              decoration: const InputDecoration(
                labelText: 'Buscar nome, bairro ou culinária',
                prefixIcon: Icon(Icons.search),
                counterText: '',
              ),
              onChanged: (_) {
                _debounce?.cancel();
                ++_request;
                _debounce = Timer(const Duration(milliseconds: 350), _load);
              },
            ),
            const SizedBox(height: 12),
            SingleChildScrollView(
              scrollDirection: Axis.horizontal,
              child: Row(
                children: [
                  for (final category in foodCategories.entries)
                    Padding(
                      padding: const EdgeInsets.only(right: 8),
                      child: ChoiceChip(
                        label: Text(category.value),
                        selected: _category == category.key,
                        onSelected: (_) {
                          _debounce?.cancel();
                          setState(() => _category = category.key);
                          _load();
                        },
                      ),
                    ),
                ],
              ),
            ),
            const SizedBox(height: 12),
            Text(
              _fallback
                  ? 'Sem GPS: distâncias a partir do centro de Imperatriz.'
                  : 'Mais próximos primeiro • distância em linha reta • raio de 30 km',
            ),
            const SizedBox(height: 12),
            if (_loading)
              const Center(child: CircularProgressIndicator())
            else if (_error != null) ...[
              Text(_error!),
              TextButton(
                onPressed: _load,
                child: const Text('Tentar novamente'),
              ),
            ] else if (_places.isEmpty)
              const Text(
                'Nenhum estabelecimento cadastrado corresponde aos filtros nesta região.',
              )
            else
              for (final place in _places) _card(place),
            const SizedBox(height: 16),
            const Text(
              '© Colaboradores do OpenStreetMap • ODbL 1.0\n'
              'Diretório parcial. Cadastro não confirma funcionamento atual nem disponibilidade de produtos.',
              style: TextStyle(fontSize: 12),
            ),
          ],
        ),
      ),
    ),
  );

  Widget _card(FoodPlace place) {
    final image = place.text('logoUrl') ?? place.text('imageUrl');
    return Card(
      child: ListTile(
        leading: image == null
            ? Icon(_icon(place), size: 36)
            : Image.network(
                image,
                width: 48,
                height: 48,
                fit: BoxFit.cover,
                errorBuilder: (_, _, _) => Icon(_icon(place), size: 36),
              ),
        title: Text(place.name),
        subtitle: Text(
          '${place.category}\n${place.text('address') ?? ''}'
          '${place.text('neighborhood') == null ? '' : ' • ${place.text('neighborhood')}'}',
        ),
        trailing: Text(place.distanceLabel),
        isThreeLine: true,
        onTap: () => _details(place),
      ),
    );
  }

  void _details(FoodPlace place) {
    showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      builder: (context) => SafeArea(
        child: SingleChildScrollView(
          padding: const EdgeInsets.all(24),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(place.name, style: Theme.of(context).textTheme.titleLarge),
              Text('${place.category} • ${place.distanceLabel} em linha reta'),
              const SizedBox(height: 16),
              for (final entry in const {
                'address': 'Endereço',
                'neighborhood': 'Bairro',
                'zipCode': 'CEP',
                'phone': 'Telefone',
                'whatsapp': 'WhatsApp',
                'website': 'Site',
                'instagram': 'Instagram',
                'openingHours': 'Horário informado na fonte',
                'sourceUrl': 'Fonte OpenStreetMap',
              }.entries)
                if (place.text(entry.key)?.isNotEmpty == true)
                  ListTile(
                    contentPadding: EdgeInsets.zero,
                    title: Text(entry.value),
                    subtitle: SelectableText(place.text(entry.key)!),
                    trailing: IconButton(
                      tooltip: 'Copiar ${entry.value}',
                      icon: const Icon(Icons.copy),
                      onPressed: () => _copy(place.text(entry.key)!),
                    ),
                  ),
              const Text(
                'Confirme horários, cardápio, preços e atendimento diretamente com o estabelecimento. '
                'Os dados públicos podem estar desatualizados.',
              ),
            ],
          ),
        ),
      ),
    );
  }
}
```

## File: lib/screens/client/notifications_screen.dart
```dart
import 'dart:convert';
import 'package:flutter/material.dart';
import 'package:go_router/go_router.dart';
import 'package:http/http.dart' as http;
import 'package:provider/provider.dart';
import '../../constants/api_config.dart';
import '../../providers/auth_provider.dart';
import '../../theme/brand_theme.dart';
import '../../widgets/screen_layout_body.dart';

class NotificationsScreen extends StatefulWidget {
  const NotificationsScreen({super.key});
  @override
  State<NotificationsScreen> createState() => _NotificationsScreenState();
}

class _NotificationsScreenState extends State<NotificationsScreen> {
  String _filter = 'all';
  String _screenTitle = 'Notificações';
  bool _loading = true;
  List<Map<String, dynamic>> _items = [];
  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    final token = context.read<AuthProvider>().token;
    try {
      final r = await http.get(
        Uri.parse('${ApiConfig.baseUrl}/notifications'),
        headers: {if (token != null) 'Authorization': 'Bearer $token'},
      );
      if (r.statusCode == 200)
        _items = (jsonDecode(r.body) as List).cast<Map<String, dynamic>>();
    } catch (_) {}
    if (mounted) setState(() => _loading = false);
  }

  Future<void> _readAll() async {
    final token = context.read<AuthProvider>().token;
    await http.patch(
      Uri.parse('${ApiConfig.baseUrl}/notifications/read-all'),
      headers: {if (token != null) 'Authorization': 'Bearer $token'},
    );
    if (mounted)
      setState(() {
        for (final item in _items) {
          item['readAt'] = DateTime.now().toIso8601String();
        }
      });
  }

  @override
  Widget build(BuildContext context) {
    final visible = _items
        .where(
          (i) =>
              _filter == 'all' ||
              (_filter == 'ride'
                  ? (i['type']?.toString().contains('RIDE') == true ||
                        i['type'] == 'DISPATCH')
                  : !(i['type']?.toString().contains('RIDE') == true ||
                        i['type'] == 'DISPATCH')),
        )
        .toList();
    return Scaffold(
      backgroundColor: BrandColors.background,
      appBar: AppBar(
        title: Text(_screenTitle),
        actions: [
          IconButton(
            onPressed: _readAll,
            icon: const Icon(Icons.check_rounded),
          ),
        ],
      ),
      body: ScreenLayoutBody(
        screenKey: 'client_notifications',
        tokenProvider: () => context.read<AuthProvider>().token,
        renderScreenTitle: false,
        onLayoutLoaded: (layout) {
          final title = layout.screenTitle;
          if (mounted && title != null && title != _screenTitle) {
            setState(() => _screenTitle = title);
          }
        },
        actions: {
          'notifications.read_all': (_) => _readAll(),
          'notifications.filter': (values) async {
            final nextFilter = values['filter']?.toString();
            if (nextFilter != null &&
                ['all', 'ride', 'system'].contains(nextFilter) &&
                mounted) {
              setState(() => _filter = nextFilter);
            }
          },
          'navigation.client.home': (_) async => context.go('/client/home'),
        },
        child: Column(
          children: [
            _FilterBar(
              filter: _filter,
              onFilter: (v) => setState(() => _filter = v),
            ),
            Expanded(
              child: _loading
                  ? const Center(child: CircularProgressIndicator())
                  : visible.isEmpty
                  ? const Center(child: Text('Nenhuma notificação ainda'))
                  : ListView.builder(
                      padding: const EdgeInsets.fromLTRB(20, 12, 20, 32),
                      itemCount: visible.length,
                      itemBuilder: (_, i) => Padding(
                        padding: const EdgeInsets.only(bottom: 10),
                        child: _NotificationTile(item: visible[i]),
                      ),
                    ),
            ),
          ],
        ),
      ),
    );
  }
}

class _FilterBar extends StatelessWidget {
  final String filter;
  final ValueChanged<String> onFilter;
  const _FilterBar({required this.filter, required this.onFilter});
  @override
  Widget build(BuildContext context) => SingleChildScrollView(
    scrollDirection: Axis.horizontal,
    padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 10),
    child: Row(
      children: ['all', 'ride', 'system']
          .map(
            (v) => Padding(
              padding: const EdgeInsets.only(right: 8),
              child: _FilterChip(
                label: v == 'all'
                    ? 'Todas'
                    : v == 'ride'
                    ? 'Viagens'
                    : 'Sistema',
                active: filter == v,
                onTap: () => onFilter(v),
              ),
            ),
          )
          .toList(),
    ),
  );
}

class _FilterChip extends StatelessWidget {
  final String label;
  final bool active;
  final VoidCallback onTap;
  const _FilterChip({
    required this.label,
    required this.active,
    required this.onTap,
  });
  @override
  Widget build(BuildContext context) => GestureDetector(
    onTap: onTap,
    child: Container(
      padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 8),
      decoration: BoxDecoration(
        color: active ? BrandColors.primary : Colors.white,
        borderRadius: BorderRadius.circular(20),
        border: Border.all(
          color: active ? BrandColors.primary : const Color(0xFFE8ECF4),
        ),
      ),
      child: Text(
        label,
        style: TextStyle(
          fontSize: 12,
          fontWeight: FontWeight.w700,
          color: active ? Colors.white : BrandColors.ink,
        ),
      ),
    ),
  );
}

class _NotificationTile extends StatelessWidget {
  final Map<String, dynamic> item;
  const _NotificationTile({required this.item});
  @override
  Widget build(BuildContext context) {
    final unread = item['readAt'] == null;
    final isMoto = item['vehicleType']?.toString().toLowerCase() == 'moto';
    final amount = item['amount'];
    final details = [
      item['vehicleModel'],
      item['vehicleColor'],
      item['vehiclePlate'],
    ].where((v) => v != null && v.toString().isNotEmpty).join(' • ');
    return Container(
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(16),
        border: Border.all(
          color: unread
              ? BrandColors.primary.withValues(alpha: .2)
              : const Color(0xFFE8ECF4),
        ),
      ),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          CircleAvatar(
            radius: 22,
            backgroundColor: BrandColors.primary.withValues(alpha: .12),
            child: Icon(
              isMoto ? Icons.two_wheeler_rounded : Icons.directions_car_rounded,
              color: BrandColors.primary,
            ),
          ),
          const SizedBox(width: 12),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  item['title']?.toString() ?? 'Atualização',
                  style: TextStyle(
                    fontWeight: unread ? FontWeight.w900 : FontWeight.w700,
                    color: BrandColors.ink,
                  ),
                ),
                const SizedBox(height: 4),
                Text(
                  item['body']?.toString() ?? '',
                  style: const TextStyle(
                    fontSize: 12,
                    color: BrandColors.muted,
                    height: 1.35,
                  ),
                ),
                if (details.isNotEmpty)
                  Padding(
                    padding: const EdgeInsets.only(top: 8),
                    child: Text(
                      details,
                      style: const TextStyle(
                        fontSize: 12,
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                  ),
                if (amount != null)
                  Padding(
                    padding: const EdgeInsets.only(top: 6),
                    child: Text(
                      'Valor da corrida: R\$ ${double.tryParse(amount.toString())?.toStringAsFixed(2) ?? amount}',
                      style: const TextStyle(
                        fontSize: 12,
                        fontWeight: FontWeight.w800,
                        color: BrandColors.primary,
                      ),
                    ),
                  ),
                const SizedBox(height: 5),
                Text(
                  item['createdAt']?.toString() ?? '',
                  style: const TextStyle(fontSize: 10, color: Colors.grey),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}
```

## File: lib/screens/client/pharmacy_screen.dart
```dart
import 'package:flutter/material.dart';
import 'package:font_awesome_flutter/font_awesome_flutter.dart';
import 'package:flutter_svg/flutter_svg.dart';
import 'package:provider/provider.dart';
import 'package:go_router/go_router.dart';
import 'package:url_launcher/url_launcher.dart';

import '../../providers/auth_provider.dart';
import '../../providers/location_provider.dart';
import '../../services/pharmacy_service.dart';
import '../../theme/brand_theme.dart';
import '../../widgets/screen_layout_body.dart';

/// Tela "Remédios / Farmácias": busca o remédio, clica e vê as
/// farmácias de Imperatriz ordenadas por distância (haversine no backend).
class PharmacyScreen extends StatefulWidget {
  const PharmacyScreen({super.key});

  @override
  State<PharmacyScreen> createState() => _PharmacyScreenState();
}

class _PharmacyScreenState extends State<PharmacyScreen> {
  final _searchCtrl = TextEditingController();
  late final PharmacyService _service;
  final LocationProvider _location = LocationProvider();

  List<Medicine> _medicines = const [];
  List<MedicineOffer> _offers = const [];
  List<Pharmacy> _nearby = const [];
  Medicine? _selected;
  bool _loading = false;
  String _screenTitle = 'Farmácias';
  double? _lat;
  double? _lng;

  @override
  void initState() {
    super.initState();
    _service = PharmacyService(
      tokenProvider: () => context.read<AuthProvider>().token,
    );
    WidgetsBinding.instance.addPostFrameCallback((_) => _init());
  }

  @override
  void dispose() {
    _searchCtrl.dispose();
    _service.dispose();
    super.dispose();
  }

  Future<void> _init() async {
    try {
      final pos = await _location.getCurrentPosition();
      _lat = pos.latitude;
      _lng = pos.longitude;
    } catch (_) {
      _lat = -5.5266;
      _lng = -47.4777;
    }
    if (!mounted || _lat == null) return;
    setState(() => _loading = true);
    final nearby = await _service.nearby(lat: _lat!, lng: _lng!);
    if (!mounted) return;
    setState(() {
      _nearby = nearby;
      _loading = false;
    });
  }

  Future<void> _search(String q) async {
    if (q.trim().length < 2) {
      setState(() => _medicines = const []);
      return;
    }
    final results = await _service.searchMedicines(q);
    if (!mounted) return;
    setState(() => _medicines = results);
  }

  Future<void> _selectMedicine(Medicine med) async {
    FocusScope.of(context).unfocus();
    setState(() {
      _selected = med;
      _medicines = const [];
      _searchCtrl.text = med.name;
      _loading = true;
    });
    final offers = await _service.pharmaciesForMedicine(
      medicineId: med.id,
      lat: _lat ?? -5.5266,
      lng: _lng ?? -47.4777,
    );
    if (!mounted) return;
    setState(() {
      _offers = offers;
      _loading = false;
    });
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: BrandColors.background,
      appBar: AppBar(
        title: Text(_screenTitle),
        backgroundColor: BrandColors.surface,
      ),
      body: ScreenLayoutBody(
        screenKey: 'client_pharmacies',
        tokenProvider: () => context.read<AuthProvider>().token,
        renderScreenTitle: false,
        onLayoutLoaded: (layout) {
          final title = layout.screenTitle;
          if (mounted && title != null && title != _screenTitle) {
            setState(() => _screenTitle = title);
          }
        },
        controllers: {'query': _searchCtrl},
        actions: {
          'pharmacy.search_medicine': (values) =>
              _search(values['query']?.toString() ?? _searchCtrl.text),
          'pharmacy.select_medicine': (values) async {
            final id = values['medicineId']?.toString();
            final medicine = _medicines
                .where((item) => item.id == id)
                .firstOrNull;
            if (medicine != null) await _selectMedicine(medicine);
          },
          'pharmacy.order_whatsapp': (values) async {
            final id = values['pharmacyId']?.toString();
            final pharmacy = [
              ..._nearby,
              ..._offers.map((offer) => offer.pharmacy),
            ].where((item) => item.id == id).firstOrNull;
            if (pharmacy != null) await _orderOnWhatsApp(pharmacy);
          },
          'navigation.client.home': (_) async => context.go('/client/home'),
        },
        child: ListView(
          padding: const EdgeInsets.fromLTRB(16, 12, 16, 32),
          children: [
            TextField(
              controller: _searchCtrl,
              decoration: const InputDecoration(
                labelText: 'Buscar remédio',
                hintText: 'Ex: dipirona, paracetamol...',
                prefixIcon: Icon(Icons.medication_rounded),
              ),
              onChanged: _search,
            ),
            if (_medicines.isNotEmpty) ...[
              const SizedBox(height: 8),
              Card(
                child: Column(
                  children: [
                    for (final m in _medicines)
                      ListTile(
                        leading: const Icon(Icons.medication_outlined),
                        title: Text(m.name),
                        subtitle: Text(m.category),
                        onTap: () => _selectMedicine(m),
                      ),
                  ],
                ),
              ),
            ],
            const SizedBox(height: 12),
            if (_loading) const Center(child: CircularProgressIndicator()),
            if (!_loading && _selected != null) ...[
              Text(
                '${_selected!.name} — por distância',
                style: const TextStyle(
                  fontSize: 16,
                  fontWeight: FontWeight.w900,
                  color: BrandColors.ink,
                ),
              ),
              const SizedBox(height: 8),
              for (final offer in _offers)
                _pharmacyCard(offer.pharmacy, trailing: offer.priceLabel),
            ],
            if (!_loading && _selected == null) ...[
              const Text(
                'Farmácias próximas',
                style: TextStyle(
                  fontSize: 16,
                  fontWeight: FontWeight.w900,
                  color: BrandColors.ink,
                ),
              ),
              const SizedBox(height: 8),
              for (final p in _nearby) _pharmacyCard(p),
            ],
          ],
        ),
      ),
    );
  }

  String? _whatsappPhone(Pharmacy pharmacy) {
    var number = (pharmacy.phone ?? '').replaceAll(RegExp(r'\D'), '');
    if (number.length == 10 || number.length == 11) number = '55$number';
    return RegExp(r'^55\d{10,11}$').hasMatch(number) ? number : null;
  }

  Future<void> _orderOnWhatsApp(Pharmacy pharmacy) async {
    final phone = _whatsappPhone(pharmacy);
    if (phone == null) return;
    final medicine = _selected;
    final message = medicine == null
        ? 'Olá! Gostaria de fazer um pedido na ${pharmacy.name}.'
        : 'Olá! Gostaria de consultar o preço e a disponibilidade de '
              '${medicine.name}${medicine.dosage == null ? '' : ' ${medicine.dosage}'}.';
    try {
      final opened = await launchUrl(
        Uri.https('wa.me', '/$phone', {'text': message}),
        mode: LaunchMode.externalApplication,
      );
      if (opened) return;
    } catch (_) {
      // Mostra a mesma orientação se o aplicativo não puder ser aberto.
    }
    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(
      const SnackBar(content: Text('Não foi possível abrir o WhatsApp.')),
    );
  }

  Widget _pharmacyLogo(Pharmacy pharmacy) {
    final url = pharmacy.logoUrl;
    if (url == null || url.isEmpty) return _fallbackIcon();
    final isSvg =
        Uri.tryParse(url)?.path.toLowerCase().endsWith('.svg') ?? false;
    return Container(
      width: 96,
      height: 52,
      padding: const EdgeInsets.all(6),
      color: Colors.white,
      child: isSvg
          ? SvgPicture.network(
              url,
              semanticsLabel: 'Logotipo de ${pharmacy.name}',
              placeholderBuilder: (_) => _fallbackIcon(),
              errorBuilder: (_, _, _) => _fallbackIcon(),
            )
          : Image.network(
              url,
              fit: BoxFit.contain,
              semanticLabel: 'Logotipo de ${pharmacy.name}',
              errorBuilder: (_, _, _) => _fallbackIcon(),
            ),
    );
  }

  Widget _pharmacyCard(Pharmacy p, {String? trailing}) => Card(
    margin: const EdgeInsets.only(bottom: 10),
    shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        if (p.imageUrl != null && p.imageUrl!.isNotEmpty)
          ClipRRect(
            borderRadius: const BorderRadius.vertical(top: Radius.circular(16)),
            child: Image.network(
              p.imageUrl!,
              height: 140,
              width: double.infinity,
              fit: BoxFit.cover,
              semanticLabel: 'Foto de ${p.name}',
              errorBuilder: (_, _, _) => const SizedBox.shrink(),
            ),
          ),
        ListTile(
          leading: ClipRRect(
            borderRadius: BorderRadius.circular(10),
            child: _pharmacyLogo(p),
          ),
          title: Text(
            p.name,
            style: const TextStyle(fontWeight: FontWeight.w800),
          ),
          subtitle: Text(
            '${p.address}${p.neighborhood != null ? ' — ${p.neighborhood}' : ''}\n'
            '${p.distanceLabel}${trailing != null ? '  •  $trailing' : ''}'
            '${p.phone != null ? '\n📞 ${p.phone}' : ''}',
          ),
          isThreeLine: true,
        ),
        Padding(
          padding: const EdgeInsets.fromLTRB(16, 0, 16, 12),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Wrap(
                spacing: 8,
                runSpacing: 8,
                children: [
                  OutlinedButton.icon(
                    onPressed: () =>
                        context.pop((pharmacy: p, category: 'carro')),
                    icon: const Icon(Icons.directions_car_rounded),
                    label: const Text('Ir de carro'),
                  ),
                  OutlinedButton.icon(
                    onPressed: () =>
                        context.pop((pharmacy: p, category: 'moto')),
                    icon: const Icon(Icons.two_wheeler_rounded),
                    label: const Text('Ir de moto'),
                  ),
                  IconButton(
                    tooltip: _whatsappPhone(p) == null
                        ? 'WhatsApp: contato não cadastrado'
                        : 'Pedir pelo WhatsApp',
                    onPressed: _whatsappPhone(p) == null
                        ? null
                        : () => _orderOnWhatsApp(p),
                    style: IconButton.styleFrom(
                      foregroundColor: const Color(0xFF128C7E),
                      disabledForegroundColor: const Color(0xFF128C7E),
                      minimumSize: const Size(48, 48),
                    ),
                    icon: const FaIcon(FontAwesomeIcons.whatsapp, size: 26),
                  ),
                ],
              ),
              if (_whatsappPhone(p) == null)
                const Text(
                  'Contato não cadastrado',
                  textAlign: TextAlign.center,
                ),
            ],
          ),
        ),
      ],
    ),
  );

  Widget _fallbackIcon() => Container(
    width: 72,
    height: 72,
    decoration: BoxDecoration(
      color: Colors.white,
      borderRadius: BorderRadius.circular(12),
    ),
    child: Icon(
      Icons.local_pharmacy_rounded,
      size: 40,
      color: BrandColors.primary,
    ),
  );
}
```

## File: lib/screens/client/ride_rating.dart
```dart
import 'package:flutter/material.dart';
import 'package:provider/provider.dart';
import '../../providers/service_provider.dart';
import 'package:go_router/go_router.dart';
import '../../theme/brand_theme.dart';
import '../../providers/auth_provider.dart';
import '../../widgets/screen_layout_body.dart';

/// Formulário reutilizável de avaliação de viagem.
///
/// Pode ser usado tanto como tela cheia ([RideRatingScreen]) quanto como
/// conteúdo de um modal/dialog dentro da [RideStatusScreen] — quando a
/// viagem termina o modal de avaliação aparece automaticamente.
class RideRatingForm extends StatefulWidget {
  final String serviceId;
  final bool forPassenger;

  /// Callback chamado após a avaliação ser enviada com sucesso.
  /// Quem chamar é responsável por fechar o modal (se aplicável) e/ou
  /// navegar para outra rota.
  final VoidCallback? onRatingSubmitted;

  const RideRatingForm({
    super.key,
    required this.serviceId,
    this.forPassenger = false,
    this.onRatingSubmitted,
  });

  @override
  State<RideRatingForm> createState() => _RideRatingFormState();
}

class _RideRatingFormState extends State<RideRatingForm> {
  int _rating = 5;
  final _commentCtrl = TextEditingController();

  @override
  void dispose() {
    _commentCtrl.dispose();
    super.dispose();
  }

  Future<void> _submit() async {
    final service = context.read<ServiceProvider>();
    final messenger = ScaffoldMessenger.maybeOf(context);
    try {
      await service.submitReview(
        widget.serviceId,
        _rating,
        _commentCtrl.text,
        asProvider: widget.forPassenger,
      );
      if (!mounted) return;
      messenger?.showSnackBar(
        const SnackBar(content: Text('Avaliado com sucesso!')),
      );
      widget.onRatingSubmitted?.call();
    } catch (e) {
      if (!mounted) return;
      messenger?.showSnackBar(
        SnackBar(content: Text(e.toString().replaceFirst('Exception: ', ''))),
      );
    }
  }

  @override
  Widget build(BuildContext context) {
    return Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        const Text(
          'COMO FOI?',
          style: TextStyle(
            fontSize: 11,
            fontWeight: FontWeight.w800,
            letterSpacing: 1.2,
            color: BrandColors.primary,
          ),
        ),
        const SizedBox(height: 12),
        Text(
          widget.forPassenger
              ? 'Como foi o passageiro?'
              : 'Conte como foi sua viagem',
          style: TextStyle(
            fontSize: 28,
            fontWeight: FontWeight.w900,
            color: BrandColors.ink,
            letterSpacing: -0.8,
          ),
        ),
        const SizedBox(height: 8),
        Text(
          widget.forPassenger
              ? 'Sua avaliação ajuda a manter viagens melhores.'
              : 'Sua avaliação ajuda a manter a comunidade em movimento.',
          style: TextStyle(fontSize: 14, color: BrandColors.muted),
        ),
        const SizedBox(height: 22),
        FittedBox(
          fit: BoxFit.scaleDown,
          child: Row(
            mainAxisAlignment: MainAxisAlignment.center,
            children: List.generate(5, (i) {
              final filled = i < _rating;
              return IconButton(
                padding: const EdgeInsets.symmetric(horizontal: 4),
                constraints: const BoxConstraints(),
                icon: Icon(
                  filled ? Icons.star : Icons.star_border,
                  size: 38,
                  color: BrandColors.accent,
                ),
                onPressed: () => setState(() => _rating = i + 1),
              );
            }),
          ),
        ),
        const SizedBox(height: 16),
        TextField(
          controller: _commentCtrl,
          decoration: InputDecoration(
            labelText: 'Comentário (opcional)',
            hintText: widget.forPassenger
                ? 'Como foi a experiência?'
                : 'O que você achou?',
          ),
          maxLines: 3,
        ),
        const SizedBox(height: 24),
        FilledButton.icon(
          onPressed: _submit,
          icon: const Icon(Icons.send_rounded),
          style: FilledButton.styleFrom(
            backgroundColor: BrandColors.primary,
            foregroundColor: Colors.white,
            minimumSize: const Size.fromHeight(54),
            shape: RoundedRectangleBorder(
              borderRadius: BorderRadius.circular(18),
            ),
          ),
          label: const Text('Enviar avaliação'),
        ),
      ],
    );
  }
}

class RideRatingScreen extends StatefulWidget {
  final String serviceId;
  const RideRatingScreen({super.key, required this.serviceId});

  @override
  State<RideRatingScreen> createState() => _RideRatingScreenState();
}

class _RideRatingScreenState extends State<RideRatingScreen> {
  final _comment = TextEditingController();
  String _screenTitle = 'Avaliar serviço';

  @override
  void dispose() {
    _comment.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: Text(_screenTitle)),
      body: ScreenLayoutBody(
        screenKey: 'client_rating',
        tokenProvider: () => context.read<AuthProvider>().token,
        renderScreenTitle: false,
        onLayoutLoaded: (layout) {
          final title = layout.screenTitle;
          if (mounted && title != null && title != _screenTitle) {
            setState(() => _screenTitle = title);
          }
        },
        controllers: {'comment': _comment},
        actions: {
          'ride.rating.submit': (values) async {
            final rating = int.tryParse(values['rating']?.toString() ?? '');
            if (rating == null || rating < 1 || rating > 5) {
              throw Exception('Escolha uma nota de 1 a 5.');
            }
            await context.read<ServiceProvider>().submitReview(
              widget.serviceId,
              rating,
              values['comment']?.toString() ?? '',
            );
            if (context.mounted) context.go('/client/home?ratingDone=1');
          },
          'navigation.client.home': (_) async => context.go('/client/home'),
        },
        child: SingleChildScrollView(
          padding: const EdgeInsets.fromLTRB(20, 20, 20, 32),
          child: RideRatingForm(
            serviceId: widget.serviceId,
            onRatingSubmitted: () => context.go('/client/home?ratingDone=1'),
          ),
        ),
      ),
    );
  }
}
```

## File: lib/screens/client/ride_status.dart
```dart
import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:share_plus/share_plus.dart';
import '../../widgets/osm_map.dart';
import 'package:provider/provider.dart';
import '../../providers/service_provider.dart';
import '../../models/service_model.dart';
import '../../services/ws_service.dart';
import 'package:go_router/go_router.dart';
import '../../theme/brand_theme.dart';
import '../../providers/auth_provider.dart';
import '../../services/maps_service.dart';
import 'ride_rating.dart';
import '../../constants/api_config.dart';
import '../../widgets/pix_payment_dialog.dart';
import '../../widgets/notifying_driver_card.dart';

class RideStatusScreen extends StatefulWidget {
  final String serviceId;
  const RideStatusScreen({super.key, required this.serviceId});

  @override
  State<RideStatusScreen> createState() => _RideStatusScreenState();
}

class _RideStatusScreenState extends State<RideStatusScreen> {
  late WsService _ws;
  Timer? _pollTimer;
  late final MapsService _maps;
  final MapController _mapController = MapController();
  List<LatLng> _driverRoute = const [];
  String? _driverRouteKey;

  /// Garante que o modal de avaliação apareça apenas uma vez por viagem.
  bool _ratingShown = false;
  bool _pixPromptShown = false;
  bool _driverCancellationShown = false;
  String? _driverCancellationReason;

  @override
  void initState() {
    super.initState();
    final auth = context.read<AuthProvider>();
    _maps = MapsService(tokenProvider: () => auth.token);
    _ws = WsService(
      tokenProvider: () => auth.token,
      serviceId: widget.serviceId,
    );
    _ws.connect();
    _ws.listen('service:status', (data) {
      if (data['serviceId'] == widget.serviceId) {
        final status = data['status'] as String? ?? '';
        final message = switch (status) {
          'MISSED_PICKUP' => 'O motorista passou do ponto de embarque.',
          'ARRIVED' => 'O motorista chegou. Aguarde o embarque.',
          'IN_PROGRESS' => 'Embarque confirmado. Boa viagem!',
          _ => 'Status: $status',
        };
        ScaffoldMessenger.of(
          context,
        ).showSnackBar(SnackBar(content: Text(message)));
        _refreshRide();
        // Quando a viagem é concluída, o modal de avaliação do motorista
        // aparece automaticamente — sem o usuário precisar tocar em nada.
        if (status == 'COMPLETED' && !_ratingShown && mounted) {
          _ratingShown = true;
          WidgetsBinding.instance.addPostFrameCallback((_) {
            if (mounted) {
              _showRatingModal();
            }
          });
        }
      }
    });
    _ws.listen('service:requeued', (data) {
      if (data['serviceId'] == widget.serviceId && mounted) {
        final reason = (data['reason'] as String?) ??
            'O motorista cancelou. Estamos procurando outro motorista.';
        _driverCancellationShown = true;
        _driverCancellationReason = reason;
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text(reason),
            backgroundColor: const Color(0xFFB42318),
          ),
        );
        _refreshRide();
      }
    });
    _ws.listen('service:accepted', (data) {
      if (data['serviceId'] == widget.serviceId && mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(content: Text('Motorista aceitou sua corrida.')),
        );
        _refreshRide();
      }
    });
    // Sessão morta (close 1008): limpa credenciais e volta ao login.
    _ws.listen('session:invalid', (_) => _forceLogout());
    _ws.listen('location:update', (data) {
      if (data['serviceId'] == widget.serviceId && mounted) {
        context.read<ServiceProvider>().updateDriverLocationLocally(
          widget.serviceId,
          (data['lat'] as num).toDouble(),
          (data['lng'] as num).toDouble(),
          speedKmh: (data['speedKmh'] as num?)?.toDouble(),
        );
      }
    });
    _ws.listen('service:waiting', (data) {
      if (data['serviceId'] == widget.serviceId && mounted) _refreshRide();
    });
    WidgetsBinding.instance.addPostFrameCallback((_) => _refreshRide());
    _pollTimer = Timer.periodic(
      const Duration(seconds: 3),
      (_) => _refreshRide(),
    );
  }

  Future<void> _refreshRide() async {
    if (!mounted) return;
    try {
      final request = await context.read<ServiceProvider>().refreshService(
        widget.serviceId,
      );
      if (request != null) {
        if (request.status == 'COMPLETED' || request.status == 'CANCELLED') {
          _driverCancellationShown = false;
          _driverCancellationReason = null;
        }
        await _refreshDriverRoute(request);
      }
      if (request != null) _maybeStartPixPayment(request);
      // Se a corrida já estava concluída (ex.: o app foi aberto direto na
      // tela de corrida concluída) ou foi concluída sem o evento WS chegar,
      // mostra o modal de avaliação automaticamente.
      if (request?.status == 'COMPLETED' && !_ratingShown && mounted) {
        _ratingShown = true;
        WidgetsBinding.instance.addPostFrameCallback((_) {
          if (mounted) {
            _showRatingModal();
          }
        });
      }
    } catch (_) {
      // The WebSocket remains available if a temporary poll fails.
    }
  }

  void _maybeStartPixPayment(ServiceRequest request) {
    if (_pixPromptShown ||
        request.paymentMethod != 'PIX' ||
        request.paymentStatus == 'PAID' ||
        request.destLat == null ||
        request.destLng == null ||
        request.assignedDriver?.lat == null ||
        request.assignedDriver?.lng == null) {
      return;
    }
    final distanceKm = _haversineKm(
      LatLng(request.destLat!, request.destLng!),
      LatLng(request.assignedDriver!.lat!, request.assignedDriver!.lng!),
    );
    if (distanceKm > 0.5) return;

    _pixPromptShown = true;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text(
            'Você está a 500 m do destino. Gere o Pix para concluir o pagamento.',
          ),
        ),
      );
      _startPixPayment(request);
    });
  }

  Future<void> _startPixPayment(ServiceRequest request) async {
    try {
      final checkout = await context
          .read<ServiceProvider>()
          .createPaymentCheckout(request.id);
      if (!mounted) return;
      final pix = checkout['pix'] as Map<String, dynamic>?;
      if (pix == null || (pix['qrCode'] as String?)?.isEmpty != false) {
        throw Exception('O Mercado Pago não retornou o QR Code Pix');
      }
      await showDialog<void>(
        context: context,
        builder: (_) => PixPaymentDialog(
          qrCodeBase64: pix['qrCodeBase64'] as String?,
          qrCodeText: pix['qrCode'] as String,
          amount:
              (checkout['amount'] as num?)?.toDouble() ?? request.finalAmount,
          onPaymentConfirmed: () => _refreshRide(),
        ),
      );
    } catch (error) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(error.toString().replaceFirst('Exception: ', '')),
        ),
      );
    }
  }

  /// Exibe o modal de avaliação do motorista de forma automática.
  /// É chamado quando o status da viagem muda para COMPLETED — seja via
  /// evento WebSocket (`service:status`) ou via polling no [_refreshRide].
  Future<void> _showRatingModal() async {
    if (!mounted) return;
    await showDialog(
      context: context,
      barrierDismissible: true,
      builder: (dialogContext) => AlertDialog(
        content: SizedBox(
          width: double.maxFinite,
          child: RideRatingForm(
            serviceId: widget.serviceId,
            onRatingSubmitted: () {
              Navigator.pop(dialogContext);
            },
          ),
        ),
      ),
    );
    if (mounted) {
      GoRouter.of(context).go('/client/home');
    }
  }

  Future<void> _refreshDriverRoute(ServiceRequest request) async {
    final driver = request.assignedDriver;
    if (driver?.lat == null ||
        driver?.lng == null ||
        ![
          'ACCEPTED',
          'MISSED_PICKUP',
          'ARRIVED',
          'IN_PROGRESS',
        ].contains(request.status)) {
      return;
    }
    final targetLat = request.status == 'IN_PROGRESS'
        ? request.destLat
        : request.originLat;
    final targetLng = request.status == 'IN_PROGRESS'
        ? request.destLng
        : request.originLng;
    if (targetLat == null || targetLng == null) return;
    final key =
        '${driver!.lat!.toStringAsFixed(4)}:${driver.lng!.toStringAsFixed(4)}:${request.status}:$targetLat:$targetLng';
    if (key == _driverRouteKey) return;
    _driverRouteKey = key;
    final points = await _maps.getRoute(
      originLat: driver.lat!,
      originLng: driver.lng!,
      destLat: targetLat,
      destLng: targetLng,
    );
    if (!mounted || key != _driverRouteKey) return;
    final calculatedRoute = points
        .map((point) => LatLng(point.lat, point.lng))
        .toList();
    if (calculatedRoute.length < 2) {
      calculatedRoute
        ..clear()
        ..add(LatLng(driver.lat!, driver.lng!))
        ..add(LatLng(targetLat, targetLng));
    }

    final trimmedRoute = _trimRouteFromDriver(
      calculatedRoute,
      LatLng(driver.lat!, driver.lng!),
    );

    setState(() => _driverRoute = trimmedRoute);
    fitMapToPoints(_mapController, [
      LatLng(driver.lat!, driver.lng!),
      LatLng(targetLat, targetLng),
      if (request.status != 'IN_PROGRESS')
        LatLng(request.originLat, request.originLng),
      if (request.status != 'IN_PROGRESS' &&
          request.destLat != null &&
          request.destLng != null)
        LatLng(request.destLat!, request.destLng!),
      ..._driverRoute,
    ]);
  }

  List<LatLng> _trimRouteFromDriver(List<LatLng> route, LatLng driverPosition) {
    if (route.length < 2) return route;

    var bestIndex = 0;
    var bestDistance = double.infinity;

    for (var i = 0; i < route.length; i++) {
      final distance = _haversineKm(route[i], driverPosition);
      if (distance < bestDistance) {
        bestDistance = distance;
        bestIndex = i;
      }
    }

    final trimmed = route.sublist(bestIndex);
    if (trimmed.isEmpty) return route;

    final firstDistance = _haversineKm(trimmed.first, driverPosition);
    if (firstDistance > 0.02) {
      return [driverPosition, ...trimmed];
    }
    return trimmed;
  }

  /// Chamado quando o servidor fecha o WS com 1008 (sessão inválida):
  /// faz logout local e redireciona para o login.
  Future<void> _forceLogout() async {
    if (!mounted) return;
    await context.read<AuthProvider>().logout();
    if (!mounted) return;
    if (context.mounted) context.go('/login');
  }

  @override
  void dispose() {
    _ws.dispose();
    _pollTimer?.cancel();
    _maps.dispose();
    _mapController.dispose();
    super.dispose();
  }

  /// Mostra o diálogo de confirmação de cancelamento da viagem.
  ///
  /// Devolve o motivo informado (possivelmente vazio) ao confirmar e `null`
  /// quando o passageiro decide manter a viagem.
  Future<void> _showCancelDialog(ServiceRequest request) async {
    final reason = await showDialog<String>(
      context: context,
      builder: (_) => _CancelRideDialog(request: request),
    );
    if (reason == null || !mounted) return;
    await _cancelRide(reason.trim());
  }

  /// Cancela a viagem atual através da API.
  Future<void> _cancelRide([String? reason]) async {
    final provider = context.read<ServiceProvider>();
    final before = provider.currentRequest;
    final wasInProgress = before != null && before.status == 'IN_PROGRESS';
    final rideTotal = before == null
        ? 0.0
        : (before.finalAmount > 0
              ? before.finalAmount
              : (before.suggestedPrice ?? before.baseFare ?? 0.0));
    try {
      await provider.updateStatus(
        widget.serviceId,
        'CANCELLED',
        // O backend exige motivo com no mínimo 3 caracteres quando presente.
        reason: (reason == null || reason.isEmpty) ? null : reason,
      );
      if (!mounted) return;
      final cancelled = provider.currentRequest;
      final compensation = cancelled?.cancellationFee ?? 0.0;
      final messages = <String>['Viagem cancelada com sucesso.'];
      if (wasInProgress && rideTotal > 0) {
        messages.add(
          'Taxa de cancelamento: R\$ ${rideTotal.toStringAsFixed(2)} '
          '(valor total da viagem).',
        );
      }
      if (compensation > 0) {
        messages.add(
          'O motorista recebeu R\$ ${compensation.toStringAsFixed(2)} '
          'como compensacao.',
        );
      }
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(messages.join(' ')),
          backgroundColor: BrandColors.success,
        ),
      );
      GoRouter.of(context).go('/client/home');
    } catch (e) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text('Não foi possível cancelar: ${e.toString()}'),
          backgroundColor: BrandColors.error,
        ),
      );
    }
  }

  void _showSos() {
    showModalBottomSheet(
      context: context,
      isScrollControlled: true,
      backgroundColor: const Color(0xFFB42318),
      builder: (sheetContext) => SafeArea(
        child: Padding(
          padding: const EdgeInsets.all(24),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              const Icon(
                Icons.emergency_rounded,
                size: 48,
                color: Colors.white,
              ),
              const SizedBox(height: 12),
              const Text(
                'Botão SOS',
                style: TextStyle(
                  color: Colors.white,
                  fontSize: 22,
                  fontWeight: FontWeight.w900,
                ),
              ),
              const SizedBox(height: 8),
              const Text(
                'Em caso de emergência, toque para compartilhar sua localização em tempo real com seus contatos de confiança.',
                textAlign: TextAlign.center,
                style: TextStyle(color: Colors.white70, fontSize: 14),
              ),
              const SizedBox(height: 20),
              ElevatedButton(
                onPressed: () {
                  Navigator.pop(sheetContext);
                  Future<void>.delayed(const Duration(milliseconds: 350), () {
                    if (!mounted) return;
                    ScaffoldMessenger.of(context)
                      ..hideCurrentSnackBar()
                      ..showSnackBar(
                        const SnackBar(
                          content: Text(
                            'SOS acionado — localização compartilhada com contatos de confiança',
                          ),
                          backgroundColor: Color(0xFFB42318),
                          duration: Duration(seconds: 5),
                        ),
                      );
                  });
                },
                style: ElevatedButton.styleFrom(
                  backgroundColor: Colors.white,
                  foregroundColor: const Color(0xFFB42318),
                  minimumSize: const Size.fromHeight(52),
                  shape: RoundedRectangleBorder(
                    borderRadius: BorderRadius.circular(14),
                  ),
                ),
                child: const Text(
                  'Compartilhar localização',
                  style: TextStyle(fontWeight: FontWeight.w900, fontSize: 15),
                ),
              ),
              const SizedBox(height: 10),
              OutlinedButton(
                onPressed: () => Navigator.pop(sheetContext),
                style: OutlinedButton.styleFrom(
                  foregroundColor: Colors.white70,
                  side: const BorderSide(color: Colors.white54),
                  minimumSize: const Size.fromHeight(48),
                  shape: RoundedRectangleBorder(
                    borderRadius: BorderRadius.circular(14),
                  ),
                ),
                child: const Text('Cancelar'),
              ),
            ],
          ),
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final service = context.watch<ServiceProvider>();
    final request = service.requests
        .where((r) => r.id == widget.serviceId)
        .firstOrNull;
    if (request == null) {
      return Scaffold(
        appBar: AppBar(title: const Text('Acompanhamento')),
        body: const Center(child: CircularProgressIndicator()),
      );
    }

    return Scaffold(
      appBar: AppBar(
        title: const Text('Acompanhamento'),
        actions: [
          IconButton(
            icon: const Icon(Icons.share_rounded),
            tooltip: 'Compartilhar viagem',
            onPressed: () {
              final driver = request.assignedDriver;
              String status = _statusLabel(request.status);
              String shareText = driver != null
                  ? 'Estou numa viagem do VeloDireto: $status\nVeículo: ${driver.vehicleType == 'moto' ? 'Moto' : 'Carro'} ${driver.vehicleColor ?? ''} ${driver.vehicleModel ?? ''}\nPlaca: ${driver.vehiclePlate ?? 'N/A'}\nDe: ${request.originAddress} até ${request.destAddress ?? 'N/A'}'
                  : 'Estou numa viagem do VeloDireto: $status\nDe: ${request.originAddress} até ${request.destAddress ?? 'N/A'}';
              SharePlus.instance.share(ShareParams(text: shareText));
            },
          ),
        ],
      ),
      floatingActionButton:
          request.status != 'COMPLETED' && request.status != 'CANCELLED'
          ? FloatingActionButton(
              backgroundColor: const Color(0xFFB42318),
              heroTag: 'rideSosButton',
              onPressed: _showSos,
              child: const Icon(
                Icons.emergency_rounded,
                color: Colors.white,
                size: 28,
              ),
            )
          : null,
      body: SingleChildScrollView(
        padding: const EdgeInsets.fromLTRB(20, 8, 20, 28),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            const Text(
              'SUA VIAGEM',
              style: TextStyle(
                fontSize: 11,
                fontWeight: FontWeight.w800,
                letterSpacing: 1.2,
                color: BrandColors.primary,
              ),
            ),
            const SizedBox(height: 8),
            Text(
              request.title,
              style: const TextStyle(
                fontSize: 28,
                fontWeight: FontWeight.w900,
                color: BrandColors.ink,
                letterSpacing: -0.8,
              ),
            ),
            const SizedBox(height: 16),
            if (_driverCancellationShown ||
                (request.status == 'PENDING' &&
                    _driverCancellationReason != null)) ...[
              _driverCancelledCard(request),
              const SizedBox(height: 16),
            ],
            SoftCard(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  _rideSummaryCard(request),
                  const SizedBox(height: 18),
                  if (request.startPin != null &&
                      request.startPin!.isNotEmpty &&
                      ['ACCEPTED', 'ARRIVED'].contains(request.status)) ...[
                    _startPinCard(request.startPin!),
                    const SizedBox(height: 14),
                  ],
                  _addressRow(
                    Icons.radio_button_checked,
                    'Origem',
                    request.originAddress,
                    BrandColors.primary,
                  ),
                  const Padding(
                    padding: EdgeInsets.only(left: 11),
                    child: SizedBox(
                      height: 20,
                      child: VerticalDivider(color: BrandColors.surfaceHigh),
                    ),
                  ),
                  _addressRow(
                    Icons.location_on,
                    'Destino',
                    request.destAddress,
                    BrandColors.secondary,
                  ),
                  if (request.assignedDriver != null) ...[
                    const SizedBox(height: 18),
                    _driverProgress(request, request.assignedDriver!),
                    const SizedBox(height: 14),
                    if (request.assignedDriver!.lat != null &&
                        request.assignedDriver!.lng != null)
                      _driverMap(request, request.assignedDriver!),
                    const SizedBox(height: 14),
                    _driverCard(request.assignedDriver!),
                  ],
                  // Antes do aceite não existe `assignedDriver`: mostramos quem
                  // já foi notificado, com o veículo e o círculo pulsante.
                  if (request.assignedDriver == null &&
                      request.notifiedDrivers.isNotEmpty &&
                      (request.status == 'PENDING' ||
                          request.status == 'OFFERED')) ...[
                    const SizedBox(height: 18),
                    NotifyingDriverCard(
                      drivers: request.notifiedDrivers,
                      statusLabel: _statusLabel(request.status),
                    ),
                  ],
                  if ((request.baseFare ?? request.suggestedPrice) != null) ...[
                    const SizedBox(height: 16),
                    Text(
                      'Tarifa-base',
                      style: TextStyle(
                        fontSize: 11,
                        fontWeight: FontWeight.w800,
                        letterSpacing: 1,
                        color: BrandColors.muted,
                      ),
                    ),
                    Text(
                      'R\$ ${(request.baseFare ?? request.suggestedPrice!).toStringAsFixed(2)}',
                      style: const TextStyle(
                        fontSize: 24,
                        fontWeight: FontWeight.w900,
                        color: BrandColors.primary,
                      ),
                    ),
                  ],
                  if (request.fareAdjustments.isNotEmpty) ...[
                    const SizedBox(height: 12),
                    const Text(
                      'Adicionais',
                      style: TextStyle(fontWeight: FontWeight.w800),
                    ),
                    ...request.fareAdjustments.map(
                      (adjustment) => Padding(
                        padding: const EdgeInsets.only(top: 4),
                        child: Text(
                          '${adjustment.reason}: R\$ ${adjustment.amount.toStringAsFixed(2)}',
                        ),
                      ),
                    ),
                  ],
                  if (request.status == 'COMPLETED') ...[
                    const SizedBox(height: 12),
                    Text(
                      'Total final: R\$ ${request.finalAmount.toStringAsFixed(2)}',
                      style: const TextStyle(
                        fontSize: 18,
                        fontWeight: FontWeight.w900,
                        color: BrandColors.primary,
                      ),
                    ),
                    if (request.paymentStatus != 'PAID' &&
                        request.paymentMethod == 'PIX') ...[
                      const SizedBox(height: 14),
                      FilledButton.icon(
                        onPressed: () => _startPixPayment(request),
                        icon: const Icon(Icons.pix_rounded),
                        label: const Text('Pagar com Pix'),
                        style: FilledButton.styleFrom(
                          backgroundColor: const Color(0xFF168A55),
                          foregroundColor: Colors.white,
                          minimumSize: const Size.fromHeight(52),
                        ),
                      ),
                    ],
                    if (request.paymentStatus != 'PAID' &&
                        request.paymentMethod == 'CARD') ...[
                      const SizedBox(height: 14),
                      const Text(
                        'O pagamento com cartão será aberto após a tokenização segura do cartão.',
                        style: TextStyle(color: BrandColors.muted),
                      ),
                    ],
                  ],
                  if (request.status == 'ARRIVED') ...[
                    const SizedBox(height: 16),
                    _pickupPreview(request),
                    const SizedBox(height: 12),
                    _waitingPanel(request),
                  ],
                ],
              ),
            ),
            const SizedBox(height: 24),
            if (request.status != 'COMPLETED' && request.status != 'CANCELLED')
              OutlinedButton.icon(
                onPressed: () => _showCancelDialog(request),
                icon: const Icon(Icons.cancel_rounded),
                label: const Text('Cancelar viagem'),
                style: OutlinedButton.styleFrom(
                  foregroundColor: Colors.white,
                  backgroundColor: Colors.black,
                  minimumSize: const Size.fromHeight(54),
                  side: const BorderSide(color: Colors.black, width: 1.5),
                  shape: RoundedRectangleBorder(
                    borderRadius: BorderRadius.circular(18),
                  ),
                ),
              ),
            if (request.status == 'COMPLETED')
              FilledButton.icon(
                onPressed: () => context.push('/client/rating/${request.id}'),
                icon: const Icon(Icons.star_rounded),
                style: FilledButton.styleFrom(
                  backgroundColor: BrandColors.primary,
                  foregroundColor: Colors.white,
                  minimumSize: const Size.fromHeight(54),
                  shape: RoundedRectangleBorder(
                    borderRadius: BorderRadius.circular(18),
                  ),
                ),
                label: const Text('Avaliar serviço'),
              ),
          ],
        ),
      ),
    );
  }

  Widget _driverCancelledCard(ServiceRequest request) {
    final reason = _driverCancellationReason ??
        'O motorista cancelou a viagem. Estamos procurando outro motorista.';
    return Container(
      width: double.infinity,
      padding: const EdgeInsets.all(18),
      decoration: BoxDecoration(
        color: const Color(0xFFFFF1F1),
        borderRadius: BorderRadius.circular(18),
        border: Border.all(color: const Color(0xFFEBC3C3)),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: const [
              Icon(Icons.error_outline_rounded, color: Color(0xFFB42318)),
              SizedBox(width: 8),
              Text(
                'Corrida cancelada pelo motorista',
                style: TextStyle(
                  fontSize: 17,
                  fontWeight: FontWeight.w900,
                  color: Color(0xFFB42318),
                ),
              ),
            ],
          ),
          const SizedBox(height: 10),
          Text(
            reason,
            style: const TextStyle(
              fontSize: 14,
              color: Color(0xFF7A1F1F),
              fontWeight: FontWeight.w600,
            ),
          ),
          const SizedBox(height: 16),
          Row(
            children: [
              Expanded(
                child: FilledButton.icon(
                  onPressed: () {
                    _driverCancellationShown = false;
                    _driverCancellationReason = null;
                    ScaffoldMessenger.of(context).showSnackBar(
                      const SnackBar(
                        content: Text('Buscando outro motorista para você...'),
                        backgroundColor: BrandColors.primary,
                      ),
                    );
                    _refreshRide();
                  },
                  icon: const Icon(Icons.refresh_rounded),
                  label: const Text('Buscar outro motorista'),
                  style: FilledButton.styleFrom(
                    backgroundColor: BrandColors.primary,
                    foregroundColor: Colors.white,
                    minimumSize: const Size.fromHeight(48),
                    shape: RoundedRectangleBorder(
                      borderRadius: BorderRadius.circular(14),
                    ),
                  ),
                ),
              ),
            ],
          ),
          const SizedBox(height: 10),
          SizedBox(
            width: double.infinity,
            child: OutlinedButton.icon(
              onPressed: () => _showCancelDialog(request),
              icon: const Icon(Icons.cancel_rounded),
              label: const Text('Cancelar viagem'),
              style: OutlinedButton.styleFrom(
                foregroundColor: Colors.black,
                side: const BorderSide(color: Colors.black, width: 1.2),
                minimumSize: const Size.fromHeight(48),
                shape: RoundedRectangleBorder(
                  borderRadius: BorderRadius.circular(14),
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }

  Widget _waitingPanel(ServiceRequest request) {
    final remaining = request.waitingFreeUntil == null
        ? Duration.zero
        : request.waitingFreeUntil!.difference(DateTime.now());
    final freeSeconds = remaining.inSeconds.clamp(0, 120);
    final fee = request.waitingFee;
    return Container(
      width: double.infinity,
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(
        color: fee > 0 ? const Color(0xFFFFF4E5) : const Color(0xFFEAF7F0),
        borderRadius: BorderRadius.circular(14),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            fee > 0
                ? 'Motorista aguardando com cobrança'
                : 'Motorista aguardando',
            style: const TextStyle(fontWeight: FontWeight.w800),
          ),
          const SizedBox(height: 6),
          Text(
            freeSeconds > 0
                ? 'Tempo gratuito restante: ${freeSeconds ~/ 60}:${(freeSeconds % 60).toString().padLeft(2, '0')}'
                : 'A espera já começou a ser cobrada.',
          ),
          if (fee > 0)
            Text(
              'Valor da espera: R\$ ${fee.toStringAsFixed(2).replaceAll('.', ',')}',
            ),
        ],
      ),
    );
  }

  Widget _pickupPreview(ServiceRequest request) {
    final token = context.read<AuthProvider>().token;
    final uri =
        '${ApiConfig.baseUrl}/geo/streetview/photo?lat=${request.originLat}&lng=${request.originLng}&width=640&height=320';
    return ClipRRect(
      borderRadius: BorderRadius.circular(14),
      child: AspectRatio(
        aspectRatio: 2,
        child: Image.network(
          uri,
          fit: BoxFit.cover,
          headers: token == null ? null : {'Authorization': 'Bearer $token'},
          errorBuilder: (_, _, _) => Container(
            color: const Color(0xFFE8EDF5),
            alignment: Alignment.center,
            child: const Text('Foto do local indisponível; veja o mapa.'),
          ),
        ),
      ),
    );
  }

  Widget _rideSummaryCard(ServiceRequest request) {
    final isMoto = request.category.toLowerCase().contains('moto');
    final progress = switch (request.status) {
      'PENDING' || 'OFFERED' => .12,
      'ACCEPTED' || 'MISSED_PICKUP' => .35,
      'ARRIVED' => .55,
      'IN_PROGRESS' => .78,
      'COMPLETED' => 1.0,
      _ => .08,
    };
    final status = _statusLabel(request.status);
    return Container(
      width: double.infinity,
      padding: const EdgeInsets.fromLTRB(12, 10, 14, 12),
      decoration: BoxDecoration(
        color: const Color(0xFFF0F4FA),
        borderRadius: BorderRadius.circular(16),
      ),
      child: Column(
        children: [
          Row(
            children: [
              Container(
                width: 58,
                height: 48,
                padding: const EdgeInsets.all(5),
                decoration: BoxDecoration(
                  color: Colors.white,
                  borderRadius: BorderRadius.circular(12),
                ),
                child: Image.asset(
                  isMoto
                      ? 'assets/map_markers/motorcycle.png'
                      : 'assets/map_markers/car.png',
                  fit: BoxFit.contain,
                ),
              ),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      isMoto ? 'Moto' : 'Carro',
                      style: const TextStyle(
                        fontSize: 15,
                        fontWeight: FontWeight.w800,
                        color: BrandColors.ink,
                      ),
                    ),
                    Text(
                      status,
                      style: const TextStyle(
                        fontSize: 12,
                        color: BrandColors.muted,
                      ),
                    ),
                  ],
                ),
              ),
              Text(
                'R\$ ${request.finalAmount.toStringAsFixed(2)}',
                style: const TextStyle(
                  fontSize: 18,
                  fontWeight: FontWeight.w900,
                  color: BrandColors.ink,
                ),
              ),
            ],
          ),
          const SizedBox(height: 10),
          Row(
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            children: [
              const Text(
                'Etapa da corrida',
                style: TextStyle(
                  fontSize: 12,
                  fontWeight: FontWeight.w700,
                  color: BrandColors.muted,
                ),
              ),
              Text(
                status,
                style: const TextStyle(
                  fontSize: 12,
                  fontWeight: FontWeight.w800,
                  color: BrandColors.ink,
                ),
              ),
            ],
          ),
          const SizedBox(height: 6),
          ClipRRect(
            borderRadius: BorderRadius.circular(99),
            child: LinearProgressIndicator(
              value: progress,
              minHeight: 7,
              backgroundColor: Colors.white,
              valueColor: const AlwaysStoppedAnimation<Color>(Colors.black),
            ),
          ),
        ],
      ),
    );
  }

  String _statusLabel(String status) => switch (status) {
    'PENDING' => 'Notificando motoristas',
    'OFFERED' => 'Aguardando resposta',
    'ACCEPTED' => 'Motorista a caminho',
    'MISSED_PICKUP' => 'Motorista passou do ponto de embarque',
    'ARRIVED' => 'MOTORISTA NO LOCAL — AGUARDANDO VOCÊ',
    'IN_PROGRESS' => 'Em andamento',
    'COMPLETED' => 'Serviço concluído',
    _ => status,
  };

  Widget _driverCard(AssignedDriver driver) {
    final isMoto = driver.vehicleType == 'moto';
    final color = isMoto ? BrandColors.success : BrandColors.warning;
    final vehicleLabel = isMoto ? 'Moto' : 'Carro';
    final vehicleDescription = [
      driver.vehicleColor,
      driver.vehicleModel,
    ].whereType<String>().where((value) => value.isNotEmpty).join(' • ');

    return Container(
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(
        color: const Color(0xFFF7F9FD),
        borderRadius: BorderRadius.circular(18),
        border: Border.all(color: const Color(0xFFDCE5F4)),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              CircleAvatar(
                radius: 28,
                backgroundColor: color.withValues(alpha: .14),
                backgroundImage: driver.avatarUrl?.isNotEmpty == true
                    ? NetworkImage(driver.avatarUrl!)
                    : null,
                child: driver.avatarUrl?.isNotEmpty == true
                    ? null
                    : Icon(
                        isMoto
                            ? Icons.two_wheeler_rounded
                            : Icons.directions_car_filled_rounded,
                        color: color,
                        size: 25,
                      ),
              ),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      driver.name,
                      style: const TextStyle(
                        fontSize: 16,
                        fontWeight: FontWeight.w900,
                      ),
                    ),
                    Text(
                      '$vehicleLabel${vehicleDescription.isEmpty ? '' : ' • $vehicleDescription'}',
                      style: const TextStyle(
                        fontSize: 13,
                        color: BrandColors.muted,
                      ),
                    ),
                  ],
                ),
              ),
              const Icon(Icons.verified_rounded, color: BrandColors.success),
            ],
          ),
          const SizedBox(height: 12),
          Row(
            children: [
              const Icon(
                Icons.star_rounded,
                color: Color(0xFFF2A900),
                size: 20,
              ),
              const SizedBox(width: 4),
              Text(
                driver.ratingCount > 0
                    ? driver.ratingAvg.toStringAsFixed(1)
                    : 'Novo',
                style: const TextStyle(fontWeight: FontWeight.w900),
              ),
              const SizedBox(width: 14),
              const Icon(
                Icons.route_rounded,
                color: BrandColors.primary,
                size: 19,
              ),
              const SizedBox(width: 4),
              Text(
                '${driver.completedTrips} corridas',
                style: const TextStyle(fontWeight: FontWeight.w700),
              ),
            ],
          ),
          if (driver.vehiclePlate != null) ...[
            const SizedBox(height: 13),
            Row(
              children: [
                const Icon(
                  Icons.confirmation_number_outlined,
                  size: 19,
                  color: BrandColors.muted,
                ),
                const SizedBox(width: 8),
                const Text(
                  'Placa',
                  style: TextStyle(fontSize: 12, color: BrandColors.muted),
                ),
                const Spacer(),
                Text(
                  driver.vehiclePlate!,
                  style: const TextStyle(
                    fontSize: 14,
                    fontWeight: FontWeight.w900,
                    letterSpacing: 1.2,
                  ),
                ),
              ],
            ),
          ],
        ],
      ),
    );
  }

  Widget _startPinCard(String pin) => Container(
    width: double.infinity,
    padding: const EdgeInsets.all(14),
    decoration: BoxDecoration(
      color: const Color(0xFFFFF4D6),
      borderRadius: BorderRadius.circular(16),
      border: Border.all(color: const Color(0xFFF1C75B)),
    ),
    child: Row(
      children: [
        const Icon(Icons.lock_rounded, color: Color(0xFF9A6A00)),
        const SizedBox(width: 10),
        const Expanded(
          child: Text(
            'Informe este código ao motorista antes de entrar',
            style: TextStyle(fontWeight: FontWeight.w700),
          ),
        ),
        Text(
          pin,
          style: const TextStyle(
            fontSize: 25,
            fontWeight: FontWeight.w900,
            letterSpacing: 4,
          ),
        ),
      ],
    ),
  );

  double _distanceKm(List<LatLng> points) {
    var total = 0.0;
    for (var index = 1; index < points.length; index++) {
      total += _haversineKm(points[index - 1], points[index]);
    }
    return total;
  }

  double _haversineKm(LatLng a, LatLng b) {
    const earthRadiusKm = 6371.0;
    final lat1 = a.latitude * math.pi / 180;
    final lat2 = b.latitude * math.pi / 180;
    final dLat = (b.latitude - a.latitude) * math.pi / 180;
    final dLng = (b.longitude - a.longitude) * math.pi / 180;
    final h =
        math.sin(dLat / 2) * math.sin(dLat / 2) +
        math.cos(lat1) *
            math.cos(lat2) *
            math.sin(dLng / 2) *
            math.sin(dLng / 2);
    return 2 * earthRadiusKm * math.asin(math.sqrt(h));
  }

  Widget _driverProgress(ServiceRequest request, AssignedDriver driver) {
    final speed = (driver.speedKmh ?? (driver.vehicleType == 'moto' ? 32 : 25))
        .clamp(5, 120)
        .toDouble();
    final distance = _driverRoute.length >= 2
        ? _distanceKm(_driverRoute)
        : (driver.lat != null && driver.lng != null
              ? _haversineKm(
                  LatLng(driver.lat!, driver.lng!),
                  LatLng(request.originLat, request.originLng),
                )
              : 0.0);
    final minutes = math.max(1, (distance / speed * 60).ceil());
    return Row(
      children: [
        _progressMetric(
          Icons.speed_rounded,
          '${speed.toStringAsFixed(0)} km/h',
          'Velocidade atual',
        ),
        _progressMetric(
          Icons.social_distance_rounded,
          '${distance.toStringAsFixed(1)} km',
          'Distância restante',
        ),
        _progressMetric(
          Icons.schedule_rounded,
          '$minutes min',
          'Tempo restante',
        ),
      ],
    );
  }

  Widget _progressMetric(IconData icon, String value, String label) => Expanded(
    child: Column(
      children: [
        Icon(icon, color: BrandColors.primary, size: 20),
        const SizedBox(height: 3),
        Text(
          value,
          style: const TextStyle(fontWeight: FontWeight.w900, fontSize: 13),
        ),
        Text(
          label,
          textAlign: TextAlign.center,
          style: const TextStyle(color: BrandColors.muted, fontSize: 10),
        ),
      ],
    ),
  );

  Widget _driverMap(ServiceRequest request, AssignedDriver driver) {
    final point = LatLng(driver.lat!, driver.lng!);
    return ClipRRect(
      borderRadius: BorderRadius.circular(18),
      child: SizedBox(
        height: 220,
        child: OsmMap(
          controller: _mapController,
          initialCenter: point,
          initialZoom: 15,
          // Inclinação suave: no cartão pequeno o pitch forte cortaria a rota.
          pitch: 22,
          routePoints: _driverRoute,
          // Rota restante em verde para mostrar claramente o trajeto do motorista.
          routeColor: BrandColors.success,
          routeStrokeWidth: 7,
          markers: [
            osmPin(
              point:
                  request.status == 'IN_PROGRESS' &&
                      request.destLat != null &&
                      request.destLng != null
                  ? LatLng(request.destLat!, request.destLng!)
                  : LatLng(request.originLat, request.originLng),
              icon: request.status == 'IN_PROGRESS'
                  ? Icons.location_on_rounded
                  : Icons.person_pin_circle_rounded,
              color: BrandColors.secondary,
            ),
          ],
          vehicleMarkers: [
            MapboxVehicleMarker(
              id: 'assigned-driver',
              position: point,
              assetPath: driver.vehicleType == 'moto'
                  ? 'assets/map_markers/motorcycle.png'
                  : 'assets/map_markers/car.png',
              title: driver.vehicleType == 'moto' ? 'Moto' : 'Carro',
            ),
          ],
        ),
      ),
    );
  }

  Widget _addressRow(
    IconData icon,
    String label,
    String? address,
    Color color,
  ) {
    return Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Icon(icon, size: 22, color: color),
        const SizedBox(width: 12),
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                label,
                style: const TextStyle(
                  fontSize: 11,
                  fontWeight: FontWeight.w800,
                  letterSpacing: 1,
                  color: BrandColors.muted,
                ),
              ),
              const SizedBox(height: 3),
              Text(
                address ?? 'Não informado',
                style: const TextStyle(
                  fontSize: 15,
                  fontWeight: FontWeight.w700,
                  color: BrandColors.ink,
                ),
              ),
            ],
          ),
        ),
      ],
    );
  }
}

/// Diálogo de confirmação de cancelamento da viagem.
///
/// Mostra a aviso da taxa conforme a etapa da corrida — em `IN_PROGRESS`
/// (passageiro embarcado) a taxa é igual ao valor total da viagem.
/// Devolve o motivo (possivelmente vazio) ao confirmar e `null` ao manter.
class _CancelRideDialog extends StatefulWidget {
  final ServiceRequest request;
  const _CancelRideDialog({required this.request});

  @override
  State<_CancelRideDialog> createState() => _CancelRideDialogState();
}

class _CancelRideDialogState extends State<_CancelRideDialog> {
  final _reasonCtrl = TextEditingController();

  @override
  void dispose() {
    _reasonCtrl.dispose();
    super.dispose();
  }

  double get _rideTotal {
    final r = widget.request;
    if (r.finalAmount > 0) return r.finalAmount;
    return r.suggestedPrice ?? r.baseFare ?? 0.0;
  }

  String get _warning => switch (widget.request.status) {
    'IN_PROGRESS' =>
      'O passageiro já embarcou. Cancelar agora gera taxa de cancelamento '
          'igual ao valor total da viagem: R\$ ${_rideTotal.toStringAsFixed(2)}.',
    'ACCEPTED' || 'MISSED_PICKUP' || 'ARRIVED' =>
      'O motorista já está a caminho. Esta ação pode gerar uma taxa de '
          'cancelamento.',
    _ =>
      'Tem a certeza que quer cancelar esta viagem? '
          'Nenhuma taxa será cobrada.',
  };

  @override
  Widget build(BuildContext context) => AlertDialog(
    title: const Text('Cancelar viagem'),
    content: Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(_warning, style: const TextStyle(fontSize: 14)),
        const SizedBox(height: 16),
        TextField(
          controller: _reasonCtrl,
          decoration: const InputDecoration(
            labelText: 'Motivo (opcional)',
            border: OutlineInputBorder(),
          ),
          maxLength: 300,
          maxLines: 2,
        ),
      ],
    ),
    actions: [
      TextButton(
        onPressed: () => Navigator.of(context).pop(),
        child: const Text('Manter viagem'),
      ),
      FilledButton(
        onPressed: () => Navigator.of(context).pop(_reasonCtrl.text.trim()),
        style: FilledButton.styleFrom(
          backgroundColor: BrandColors.error,
          foregroundColor: Colors.white,
        ),
        child: const Text('Cancelar viagem'),
      ),
    ],
  );
}
```

## File: lib/screens/client/wallet_screen.dart
```dart
import 'package:flutter/material.dart';
import 'package:go_router/go_router.dart';
import 'package:provider/provider.dart';

import '../../providers/auth_provider.dart';
import '../../providers/service_provider.dart';
import '../../theme/brand_theme.dart';
import '../../widgets/screen_layout_body.dart';

class WalletScreen extends StatefulWidget {
  const WalletScreen({super.key});

  @override
  State<WalletScreen> createState() => _WalletScreenState();
}

class _WalletScreenState extends State<WalletScreen> {
  late Future<List<Map<String, dynamic>>> _cards;
  String _screenTitle = 'Carteira';

  @override
  void initState() {
    super.initState();
    _cards = context.read<ServiceProvider>().getSavedPaymentCards();
  }

  @override
  Widget build(BuildContext context) {
    final auth = context.watch<AuthProvider>();
    final user = auth.user;
    return Scaffold(
      backgroundColor: BrandColors.background,
      appBar: AppBar(title: Text(_screenTitle), centerTitle: false),
      body: ScreenLayoutBody(
        screenKey: 'client_wallet',
        tokenProvider: () => context.read<AuthProvider>().token,
        renderScreenTitle: false,
        onLayoutLoaded: (layout) {
          final title = layout.screenTitle;
          if (mounted && title != null && title != _screenTitle) {
            setState(() => _screenTitle = title);
          }
        },
        actions: {
          'wallet.card.add': (_) async {
            final card = await context.push<Map<String, dynamic>>(
              '/client/card-registration',
            );
            if (!mounted || card == null) return;
            setState(
              () => _cards = context
                  .read<ServiceProvider>()
                  .getSavedPaymentCards(),
            );
          },
          'wallet.pix.pay': (_) async {
            ScaffoldMessenger.of(context).showSnackBar(
              const SnackBar(
                content: Text(
                  'Inicie o pagamento Pix a partir de uma corrida.',
                ),
              ),
            );
          },
          'navigation.client.home': (_) async => context.go('/client/home'),
        },
        child: ListView(
          padding: const EdgeInsets.fromLTRB(20, 16, 20, 32),
          children: [
            _BalanceCard(),
            const SizedBox(height: 22),
            _SectionTitle('Meios de pagamento'),
            const SizedBox(height: 10),
            FutureBuilder<List<Map<String, dynamic>>>(
              future: _cards,
              builder: (context, snapshot) {
                if (snapshot.connectionState == ConnectionState.waiting) {
                  return const Padding(
                    padding: EdgeInsets.symmetric(vertical: 18),
                    child: Center(child: CircularProgressIndicator()),
                  );
                }
                if (snapshot.hasError) {
                  return TextButton.icon(
                    onPressed: () => setState(() {
                      _cards = context
                          .read<ServiceProvider>()
                          .getSavedPaymentCards();
                    }),
                    icon: const Icon(Icons.refresh),
                    label: const Text(
                      'Não foi possível carregar cartões. Tentar novamente',
                    ),
                  );
                }
                final cards = snapshot.data ?? const [];
                if (cards.isEmpty) {
                  return const Padding(
                    padding: EdgeInsets.symmetric(vertical: 12),
                    child: Text('Nenhum cartão cadastrado.'),
                  );
                }
                return Column(
                  children: [
                    for (var index = 0; index < cards.length; index++) ...[
                      if (index > 0) const SizedBox(height: 10),
                      _PaymentMethodCard(
                        icon: Icons.credit_card_rounded,
                        brand: cards[index]['brand'] as String? ?? 'Cartão',
                        last4: cards[index]['last4'] as String? ?? '',
                        isDefault: index == 0,
                      ),
                    ],
                  ],
                );
              },
            ),
            const SizedBox(height: 10),
            OutlinedButton.icon(
              onPressed: () async {
                final card = await context.push<Map<String, dynamic>>(
                  '/client/card-registration',
                );
                if (!mounted || card == null) return;
                setState(() {
                  _cards = context
                      .read<ServiceProvider>()
                      .getSavedPaymentCards();
                });
              },
              icon: const Icon(Icons.add_rounded),
              label: const Text('Cadastrar cartão'),
              style: OutlinedButton.styleFrom(
                minimumSize: const Size.fromHeight(50),
                shape: RoundedRectangleBorder(
                  borderRadius: BorderRadius.circular(BrandColors.radiusButton),
                ),
              ),
            ),
            const SizedBox(height: 22),
            _SectionTitle('Saldo e créditos'),
            const SizedBox(height: 10),
            _CreditRow(
              icon: Icons.local_offer_rounded,
              label: 'Cupons de desconto',
              value: '2 ativos',
              color: BrandColors.primary,
            ),
            const SizedBox(height: 8),
            _CreditRow(
              icon: Icons.account_balance_wallet_rounded,
              label: 'Saldo Pix',
              value: 'R\$ 0,00',
              color: BrandColors.success,
            ),
            const SizedBox(height: 8),
            _CreditRow(
              icon: Icons.savings_rounded,
              label: 'Créditos promocionais',
              value: 'R\$ 0,00',
              color: const Color(0xFFFF9800),
            ),
            const SizedBox(height: 22),
            _SectionTitle('Histórico de transações'),
            const SizedBox(height: 10),
            ..._buildTransactions(),
            const SizedBox(height: 16),
            Center(
              child: TextButton(
                onPressed: () {
                  ScaffoldMessenger.of(context).showSnackBar(
                    const SnackBar(
                      content: Text('Histórico completo em desenvolvimento'),
                      backgroundColor: BrandColors.muted,
                    ),
                  );
                },
                child: const Text(
                  'Ver todas as transações',
                  style: TextStyle(color: BrandColors.primary),
                ),
              ),
            ),
          ],
        ),
      ),
      floatingActionButton: user != null
          ? FloatingActionButton.extended(
              backgroundColor: BrandColors.primary,
              onPressed: () {
                ScaffoldMessenger.of(context).showSnackBar(
                  const SnackBar(
                    content: Text('Pix Copia e Cola — pagamento instantâneo'),
                    backgroundColor: BrandColors.primary,
                  ),
                );
              },
              icon: const Icon(Icons.pix_rounded, color: Colors.white),
              label: const Text(
                'Pagar com Pix',
                style: TextStyle(color: Colors.white),
              ),
            )
          : null,
    );
  }

  List<Widget> _buildTransactions() {
    return [
      _TransactionTile(
        icon: Icons.directions_car_rounded,
        title: 'Corrida Centro → Aeroporto',
        date: '21/09/2026',
        amount: '- R\$ 24,50',
        isDebit: true,
      ),
      const SizedBox(height: 8),
      _TransactionTile(
        icon: Icons.local_offer_rounded,
        title: 'Cupom de desconto',
        date: '18/09/2026',
        amount: '+ R\$ 5,00',
        isDebit: false,
      ),
      const SizedBox(height: 8),
      _TransactionTile(
        icon: Icons.directions_car_rounded,
        title: 'Corrida Praia → Shopping',
        date: '15/09/2026',
        amount: '- R\$ 18,30',
        isDebit: true,
      ),
    ];
  }
}

class _BalanceCard extends StatelessWidget {
  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.all(20),
      decoration: BoxDecoration(
        gradient: const LinearGradient(
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
          colors: [Color(0xFF32BCAD), Color(0xFF18A66A)],
        ),
        borderRadius: BorderRadius.circular(24),
        boxShadow: [
          BoxShadow(
            color: BrandColors.primary.withValues(alpha: 0.3),
            blurRadius: 20,
            offset: const Offset(0, 8),
          ),
        ],
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          const Text(
            'Saldo disponível',
            style: TextStyle(
              fontSize: 13,
              color: Colors.white70,
              fontWeight: FontWeight.w600,
            ),
          ),
          const SizedBox(height: 4),
          const Text(
            'R\$ 12,80',
            style: TextStyle(
              fontSize: 36,
              fontWeight: FontWeight.w900,
              color: Colors.white,
              letterSpacing: -1.5,
            ),
          ),
          const SizedBox(height: 14),
          Row(
            children: [
              Expanded(
                child: FilledButton(
                  onPressed: () {
                    ScaffoldMessenger.of(context).showSnackBar(
                      const SnackBar(
                        content: Text('Pix — abrir pagamento'),
                        backgroundColor: Colors.white,
                      ),
                    );
                  },
                  style: FilledButton.styleFrom(
                    backgroundColor: Colors.white,
                    foregroundColor: BrandColors.primary,
                    minimumSize: const Size.fromHeight(46),
                    shape: RoundedRectangleBorder(
                      borderRadius: BorderRadius.circular(14),
                    ),
                  ),
                  child: const Text(
                    'Adicionar saldo',
                    style: TextStyle(fontWeight: FontWeight.w800),
                  ),
                ),
              ),
              const SizedBox(width: 10),
              Expanded(
                child: OutlinedButton(
                  onPressed: () {
                    ScaffoldMessenger.of(context).showSnackBar(
                      const SnackBar(
                        content: Text('Pix — copiar chave'),
                        backgroundColor: BrandColors.primary,
                      ),
                    );
                  },
                  style: OutlinedButton.styleFrom(
                    foregroundColor: Colors.white,
                    side: const BorderSide(color: Colors.white70),
                    minimumSize: const Size.fromHeight(46),
                    shape: RoundedRectangleBorder(
                      borderRadius: BorderRadius.circular(14),
                    ),
                  ),
                  child: const Text(
                    'Pix',
                    style: TextStyle(fontWeight: FontWeight.w800),
                  ),
                ),
              ),
            ],
          ),
        ],
      ),
    );
  }
}

class _PaymentMethodCard extends StatelessWidget {
  final IconData icon;
  final String brand;
  final String last4;
  final bool isDefault;

  const _PaymentMethodCard({
    required this.icon,
    required this.brand,
    required this.last4,
    required this.isDefault,
  });

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(16),
        border: Border.all(
          color: isDefault
              ? BrandColors.primary.withValues(alpha: 0.3)
              : const Color(0xFFE8ECF4),
        ),
        boxShadow: isDefault
            ? [
                BoxShadow(
                  color: BrandColors.primary.withValues(alpha: 0.08),
                  blurRadius: 10,
                  offset: const Offset(0, 3),
                ),
              ]
            : [],
      ),
      child: Row(
        children: [
          CircleAvatar(
            radius: 18,
            backgroundColor: isDefault
                ? BrandColors.primary.withValues(alpha: 0.12)
                : Colors.grey.shade100,
            child: Icon(
              icon,
              color: isDefault ? BrandColors.primary : Colors.grey,
              size: 24,
            ),
          ),
          const SizedBox(width: 12),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  '$brand •••• $last4',
                  style: const TextStyle(
                    fontSize: 14,
                    fontWeight: FontWeight.w800,
                  ),
                ),
                if (isDefault)
                  const Text(
                    'Padrão',
                    style: TextStyle(
                      fontSize: 11,
                      color: BrandColors.primary,
                      fontWeight: FontWeight.w600,
                    ),
                  ),
              ],
            ),
          ),
          if (!isDefault)
            IconButton(
              icon: const Icon(Icons.flag_outlined, size: 18),
              onPressed: () {
                ScaffoldMessenger.of(context).showSnackBar(
                  const SnackBar(
                    content: Text('Definir como padrão'),
                    backgroundColor: BrandColors.primary,
                  ),
                );
              },
            ),
        ],
      ),
    );
  }
}

class _SectionTitle extends StatelessWidget {
  final String title;
  const _SectionTitle(this.title);

  @override
  Widget build(BuildContext context) {
    return Text(
      title,
      style: const TextStyle(
        fontSize: 14,
        fontWeight: FontWeight.w900,
        color: BrandColors.ink,
      ),
    );
  }
}

class _CreditRow extends StatelessWidget {
  final IconData icon;
  final String label;
  final String value;
  final Color color;
  const _CreditRow({
    required this.icon,
    required this.label,
    required this.value,
    required this.color,
  });

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(14),
        border: Border.all(color: const Color(0xFFE8ECF4)),
      ),
      child: Row(
        children: [
          CircleAvatar(
            radius: 16,
            backgroundColor: color.withValues(alpha: 0.12),
            child: Icon(icon, color: color, size: 18),
          ),
          const SizedBox(width: 10),
          Expanded(
            child: Text(
              label,
              style: const TextStyle(fontSize: 13, fontWeight: FontWeight.w600),
            ),
          ),
          Text(
            value,
            style: TextStyle(
              fontSize: 13,
              fontWeight: FontWeight.w800,
              color: color,
            ),
          ),
        ],
      ),
    );
  }
}

class _TransactionTile extends StatelessWidget {
  final IconData icon;
  final String title;
  final String date;
  final String amount;
  final bool isDebit;

  const _TransactionTile({
    required this.icon,
    required this.title,
    required this.date,
    required this.amount,
    required this.isDebit,
  });

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(14),
        border: Border.all(color: const Color(0xFFE8ECF4)),
      ),
      child: Row(
        children: [
          CircleAvatar(
            radius: 16,
            backgroundColor: isDebit
                ? BrandColors.error.withValues(alpha: 0.1)
                : BrandColors.success.withValues(alpha: 0.1),
            child: Icon(
              icon,
              size: 18,
              color: isDebit ? BrandColors.error : BrandColors.success,
            ),
          ),
          const SizedBox(width: 10),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  title,
                  style: const TextStyle(
                    fontSize: 13,
                    fontWeight: FontWeight.w700,
                  ),
                ),
                Text(
                  date,
                  style: const TextStyle(
                    fontSize: 11,
                    color: BrandColors.muted,
                  ),
                ),
              ],
            ),
          ),
          Text(
            amount,
            style: TextStyle(
              fontSize: 14,
              fontWeight: FontWeight.w900,
              color: isDebit ? BrandColors.error : BrandColors.success,
            ),
          ),
        ],
      ),
    );
  }
}
```

## File: lib/screens/provider/provider_home.dart
```dart
import 'dart:async';
import 'dart:math' as math;
import 'package:flutter/material.dart';
import 'package:flutter/foundation.dart' show kDebugMode;
import 'package:flutter/services.dart';
import 'package:http/http.dart' as http;

import 'package:go_router/go_router.dart';
import 'package:provider/provider.dart';
import '../../providers/auth_provider.dart';
import '../../providers/location_provider.dart';
import '../../services/provider_api.dart';
import '../../services/maps_service.dart';
import '../../services/ws_service.dart';
import '../../services/layout_service.dart';
import '../../models/home_layout.dart';
import '../../constants/api_config.dart';
import '../../widgets/block_renderer.dart';
import '../../widgets/screen_layout_body.dart';
import '../../widgets/osm_map.dart';
import '../../theme/brand_theme.dart';
import '../client/ride_rating.dart';

class ProviderHomeScreen extends StatefulWidget {
  final int tab;
  final ProviderApi? api;
  const ProviderHomeScreen({super.key, this.tab = 0, this.api});
  @override
  State<ProviderHomeScreen> createState() => _ProviderHomeScreenState();
}

class _ProviderHomeScreenState extends State<ProviderHomeScreen>
    with WidgetsBindingObserver {
  late final ProviderApi _api;
  late final LocationProvider _location;
  late final MapsService _maps;
  final _mapController = MapController();
  WsService? _ws;
  WsService? _rideWs;
  String? _rideWsServiceId;
  Timer? _timer;
  Timer? _offerSoundTimer;
  String? _offerSoundOfferId;
  bool _loading = true,
      _refreshing = false,
      _refreshQueued = false,
      _busy = false,
      _locating = false;
  String? _error, _locationError;
  String? _screenTitle;
  Map<String, dynamic>? _profile;
  Map<String, dynamic> _earnings = {};
  List<Map<String, dynamic>> _offers = [], _history = [];
  LatLng? _position;
  List<LatLng> _route = [];
  String? _routeKey;
  bool _simulatingGps = false;
  bool _externalNavigationPending = false;
  bool _showTripDetails = false;
  List<LatLng> _offerRouteToPassenger = [];
  List<LatLng> _offerRouteTrip = [];
  String? _offerRoutesLoaded;
  static const double _pickupArrivalRadiusKm = 0.08;
  String? _pickupProgressServiceId;
  double? _lastPickupDistanceKm;
  bool _enteredPickupRadius = false;
  bool _passedPickupOrigin = false;
  Timer? _simTimer;
  double _simBearing = 0.0; // direção atual do veículo (graus)
  /// Radar inclinado em 3D (pitch) — alternado pelo botão da barra superior.
  final bool _mapTilted = true;
  bool _dynamicIslandExpanded = false;
  final Set<String> _providerRatingShown = <String>{};
  final Set<String> _providerRatingSubmitted = <String>{};

  // Server-Driven UI: o backend decide quais blocos aparecem na Home do
  // motorista (toggle de disponibilidade, ganhos, feed de chamadas). Sem
  // layout, o app se comporta como antes. O token vem do AuthProvider.
  late final LayoutService _layoutService;
  bool _layoutLoading = true;
  HomeLayout _layout = const HomeLayout(
    key: 'provider_home',
    title: 'Home do motorista',
    version: 0,
    source: 'default',
    blocks: [],
  );

  /// Primeiro bloco habilitado do tipo [type] no layout atual.
  LayoutBlock? _blockOfType(String type) {
    for (final block in _layout.blocks) {
      if (block.type == type) return block;
    }
    return null;
  }

  /// true quando o bloco existe e está visível no contexto atual. Bloco ausente
  /// em layout de banco significa desativado; layout padrão mantém o fallback.
  bool _blockVisible(String type) {
    return _layout.isBlockVisible(
      type,
      hasDestination: true,
      isAvailable: _available,
    );
  }

  /// O modal de oferta cobre a tela inteira. Desligado no painel, a oferta
  /// volta a aparecer no radar em vez de abrir sobre o mapa.
  bool get _showOfferModal => _blockVisible('offer_modal');

  /// Carrega o layout da Home do motorista; falha não quebra a tela.
  Future<void> _loadLayout() async {
    if (mounted) setState(() => _layoutLoading = true);
    final layout = await _layoutService.loadHome('PROVIDER');
    if (!mounted) return;
    setState(() {
      _layout = layout;
      _layoutLoading = false;
    });
  }

  /// Inicia o simulador GPS seguindo a rota OSRM real a ~35 km/h.
  /// Calcula o bearing entre pontos para rotacionar o mapa como um GPS real.
  Future<void> _startGpsSimulation(
    double targetLat,
    double targetLng,
    String tripId,
    String? nextStatus,
  ) async {
    if (_position == null) return;
    _simTimer?.cancel();
    setState(() => _simulatingGps = true);

    // 1. Busca rota OSRM real (ou cria lista linear como fallback)
    List<LatLng> route;
    if (_maps.isConfigured) {
      try {
        final pts = await _maps.getRoute(
          originLat: _position!.latitude,
          originLng: _position!.longitude,
          destLat: targetLat,
          destLng: targetLng,
        );
        route = pts.map((p) => LatLng(p.lat, p.lng)).toList();
      } catch (_) {
        route = [];
      }
    } else {
      route = [];
    }

    // Fallback: rota linear direta
    if (route.length < 2) {
      route = [_position!, LatLng(targetLat, targetLng)];
    }

    if (!mounted) return;

    // 2. Percorre a rota ponto a ponto.
    // Em debug aceleramos a simulação para validar o fluxo completo em
    // segundos, sem alterar a velocidade do GPS real em produção.
    final speedKmH = kDebugMode ? 240.0 : 35.0;
    const intervalMs = 300;
    final speedMs = speedKmH / 3.6; // m/s
    final advanceM = speedMs * (intervalMs / 1000.0); // metros por tick

    int segIdx = 0; // índice do segmento atual
    double traveled = 0.0; // metros percorridos no segmento atual
    bool sending = false;

    _simTimer = Timer.periodic(const Duration(milliseconds: intervalMs), (
      timer,
    ) async {
      if (sending) return;
      if (!mounted) {
        timer.cancel();
        return;
      }
      final active = _activeTrip;
      if (active == null ||
          active['id'] != tripId ||
          (nextStatus == 'ARRIVED' &&
              !['ACCEPTED', 'MISSED_PICKUP'].contains(active['status'])) ||
          (nextStatus == 'COMPLETED' && active['status'] != 'IN_PROGRESS')) {
        timer.cancel();
        setState(() => _simulatingGps = false);
        return;
      }

      final from = route[segIdx];
      final to = route[segIdx + 1];
      final segLen =
          _haversineDistance(
            from.latitude,
            from.longitude,
            to.latitude,
            to.longitude,
          ) *
          1000.0; // em metros

      traveled += advanceM;

      // Avança de segmento enquanto tiver excesso de distância
      double excess = traveled - segLen;
      while (excess >= 0 && segIdx < route.length - 2) {
        segIdx++;
        traveled = excess;
        final next = route[segIdx + 1];
        final nextLen =
            _haversineDistance(
              route[segIdx].latitude,
              route[segIdx].longitude,
              next.latitude,
              next.longitude,
            ) *
            1000.0;
        excess = traveled - nextLen;
      }

      // Interpola posição dentro do segmento atual
      final curFrom = route[segIdx];
      final curTo = (segIdx + 1 < route.length)
          ? route[segIdx + 1]
          : route.last;
      final curSegLen =
          _haversineDistance(
            curFrom.latitude,
            curFrom.longitude,
            curTo.latitude,
            curTo.longitude,
          ) *
          1000.0;
      final t = curSegLen > 0 ? (traveled / curSegLen).clamp(0.0, 1.0) : 1.0;
      final lat = curFrom.latitude + (curTo.latitude - curFrom.latitude) * t;
      final lng = curFrom.longitude + (curTo.longitude - curFrom.longitude) * t;

      // Calcula bearing (direção) para rotacionar o mapa
      final bearing = _bearingBetween(
        curFrom.latitude,
        curFrom.longitude,
        curTo.latitude,
        curTo.longitude,
      );

      setState(() {
        _position = LatLng(lat, lng);
        _simBearing = bearing;
        _trackPickupProgress(_position);
      });

      // Move e rotaciona o mapa estilo GPS depois do layout atual.
      _scheduleMapMove(LatLng(lat, lng), 16.5, -bearing);

      final reached = segIdx == route.length - 2 && t >= 1;
      if (reached) timer.cancel();
      sending = true;
      try {
        await _api.request('POST', '/providers/location', {
          'lat': lat,
          'lng': lng,
          'heading': bearing,
          'speedKmh': reached ? 0 : speedKmH,
        });
        if (reached && mounted && nextStatus == 'ARRIVED') {
          await _action(() async {
            await _api.request('POST', '/services/$tripId/status', {
              'status': 'ARRIVED',
            });
          });
        }
      } catch (error) {
        timer.cancel();
        if (mounted) setState(() => _error = _message(error));
      } finally {
        sending = false;
        if (mounted && !timer.isActive) {
          setState(() => _simulatingGps = false);
        }
      }
    });
  }

  /// Calcula o azimute/bearing de (lat1,lng1) → (lat2,lng2) em graus [0..360).
  double _bearingBetween(double lat1, double lng1, double lat2, double lng2) {
    final dLng = (lng2 - lng1) * math.pi / 180.0;
    final phi1 = lat1 * math.pi / 180.0;
    final phi2 = lat2 * math.pi / 180.0;
    final y = math.sin(dLng) * math.cos(phi2);
    final x =
        math.cos(phi1) * math.sin(phi2) -
        math.sin(phi1) * math.cos(phi2) * math.cos(dLng);
    return (math.atan2(y, x) * 180.0 / math.pi + 360.0) % 360.0;
  }

  void _scheduleMapMove(LatLng center, double zoom, [double? rotation]) {
    WidgetsBinding.instance.addPostFrameCallback((_) {
      Future<void>.delayed(Duration.zero, () {
        if (!mounted) return;
        try {
          if (rotation == null) {
            _mapController.move(center, zoom);
          } else {
            _mapController.moveAndRotate(center, zoom, rotation);
          }
        } catch (_) {
          // O mapa pode ainda estar montando ou sendo desmontado.
        }
      });
    });
  }

  bool get _available => _profile?['available'] == true;
  Map<String, dynamic>? get _pendingOffer {
    final list = _offers
        .where((o) => o['status'] == 'PENDING' && o['service'] is Map)
        .toList();
    return list.isNotEmpty ? list.first : null;
  }

  List<Map<String, dynamic>> get _acceptedOffers => _offers
      .where((o) => o['status'] != 'PENDING' && o['service'] is Map)
      .toList();

  static const _paths = [
    '/provider/home',
    '/provider/wallet',
    '/provider/activity',
    '/provider/settings',
  ];
  static const _titles = [
    'Radar do motorista',
    'Carteira',
    'Atividade',
    'Ajustes',
  ];

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    final auth = context.read<AuthProvider>();
    _layoutService = LayoutService(
      http.Client(),
      tokenProvider: () => auth.token,
    );
    _api = widget.api ?? ProviderApi(token: () => auth.token);
    _location = LocationProvider(tokenProvider: () => auth.token);
    _maps = MapsService(tokenProvider: () => auth.token);
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      _refresh();
      _loadLayout();
      if (widget.api == null && ApiConfig.wsUrl.contains('workers.dev')) {
        _ws = WsService(tokenProvider: () => auth.token, dispatchChannel: true)
          ..connect();
        _ws!.listen('service:dispatch', (_) => _refresh());
        _ws!.listen('service:status', (_) => _refresh());
        _ws!.listen('session:invalid', (_) => _forceLogout());
      } else if (widget.api == null) {
        _ws = WsService(tokenProvider: () => auth.token)..connect();
        for (final event in [
          'service:dispatch',
          'service:accepted',
          'service:status',
          'service:payment',
        ]) {
          _ws!.listen(event, (_) => _refresh());
        }
        _ws!.listen('session:invalid', (_) => _forceLogout());
      }
    });
    _timer = Timer.periodic(const Duration(seconds: 15), (_) {
      _refresh();
      if (_available) _updateLocation();
    });
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    _layoutService.dispose();
    _timer?.cancel();
    _offerSoundTimer?.cancel();
    _ws?.dispose();
    _rideWs?.dispose();
    _api.dispose();
    _location.dispose();
    _maps.dispose();
    _mapController.dispose();
    super.dispose();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state != AppLifecycleState.resumed || !_externalNavigationPending) {
      return;
    }
    _externalNavigationPending = false;
    unawaited(_resumeAfterExternalNavigation());
  }

  Future<void> _resumeAfterExternalNavigation() async {
    final locationUpdated = await _updateLocation();
    await _refresh();
    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Text(
          locationUpdated
              ? 'Viagem atualizada. Confirme a chegada quando estiver no ponto.'
              : 'Você voltou da navegação. Confira o GPS antes de continuar.',
        ),
      ),
    );
  }

  List<Map<String, dynamic>> _list(dynamic value) =>
      (value as List).map((e) => Map<String, dynamic>.from(e as Map)).toList();

  Future<dynamic> _loadActiveRequests() async {
    try {
      return await _api.request('GET', '/providers/active-requests');
    } catch (_) {
      // A falha momentânea nessa consulta não deve transformar o motorista
      // online em offline nem esconder o estado da conta.
      return <dynamic>[];
    }
  }

  Map<String, dynamic> _normalizeProviderProfile(dynamic value) {
    final profile = Map<String, dynamic>.from(value as Map);
    final available = profile['available'];
    if (available is num) profile['available'] = available != 0;
    if (available is String) {
      profile['available'] =
          available.toLowerCase() == 'true' || available == '1';
    }
    return profile;
  }

  Future<void> _refresh() async {
    if (!mounted) return;
    if (_refreshing) {
      _refreshQueued = true;
      return;
    }
    _refreshing = true;
    try {
      final values = await Future.wait([
        _api.request('GET', '/providers/me'),
        _loadActiveRequests(),
        if (widget.tab == 1) _api.request('GET', '/providers/earnings'),
        if (widget.tab == 2) _api.request('GET', '/providers/history'),
      ]);
      if (!mounted) return;
      setState(() {
        final serverProfile = _normalizeProviderProfile(values[0]);
        // Um refresh iniciado antes do toggle pode terminar depois dele e
        // devolver o valor antigo de `available`. Preserve a confirmação
        // local enquanto a alteração ainda está em andamento.
        if (_busy && _profile != null && _profile!.containsKey('available')) {
          serverProfile['available'] = _profile!['available'];
        }
        _profile = serverProfile;
        _offers = _list(values[1]);
        final loc = _profile?['locations'];
        if (_position == null && loc is Map) {
          _position = LatLng(
            (loc['lat'] as num).toDouble(),
            (loc['lng'] as num).toDouble(),
          );
        }
        if (widget.tab == 1) {
          _earnings = Map<String, dynamic>.from(values[2] as Map);
        }
        if (widget.tab == 2) _history = _list(values[2]);
        _error = null;
      });
      _trackPickupProgress(_position);
      _syncRideSocket();
      _syncOfferSound();
      await _updateRoute();
      await _updateOfferRoutes();
      _showPendingProviderRating();
    } catch (e) {
      if (mounted) setState(() => _error = _message(e));
    } finally {
      _refreshing = false;
      if (mounted) setState(() => _loading = false);
      if (mounted && _refreshQueued) {
        _refreshQueued = false;
        unawaited(_refresh());
      }
    }
  }

  Future<void> _updateOfferRoutes() async {
    final offer = _pendingOffer;
    final offerId = offer?['offerId'] as String?;
    if (offer == null || offerId == null) {
      _offerRoutesLoaded = null;
      _offerRouteToPassenger = [];
      _offerRouteTrip = [];
      return;
    }
    if (_offerRoutesLoaded == offerId) return;
    final trip = Map<String, dynamic>.from(offer['service'] as Map);
    final originLat = (trip['originLat'] as num).toDouble();
    final originLng = (trip['originLng'] as num).toDouble();
    final destLat = trip['destLat'] is num
        ? (trip['destLat'] as num).toDouble()
        : null;
    final destLng = trip['destLng'] is num
        ? (trip['destLng'] as num).toDouble()
        : null;

    var toPassenger = <LatLng>[];
    var tripRoute = <LatLng>[];
    if (_position != null && _maps.isConfigured) {
      final route = await _maps.getRoute(
        originLat: _position!.latitude,
        originLng: _position!.longitude,
        destLat: originLat,
        destLng: originLng,
      );
      toPassenger = route.map((p) => LatLng(p.lat, p.lng)).toList();
    }
    if (destLat != null && destLng != null && _maps.isConfigured) {
      final route = await _maps.getRoute(
        originLat: originLat,
        originLng: originLng,
        destLat: destLat,
        destLng: destLng,
      );
      tripRoute = route.map((p) => LatLng(p.lat, p.lng)).toList();
    }
    if (!mounted || _pendingOffer?['offerId'] != offerId) return;
    setState(() {
      _offerRoutesLoaded = offerId;
      _offerRouteToPassenger = toPassenger;
      _offerRouteTrip = tripRoute;
    });

    final points = <LatLng?>[
      _position,
      LatLng(originLat, originLng),
      if (destLat != null && destLng != null) LatLng(destLat, destLng),
      ...toPassenger,
      ...tripRoute,
    ].whereType<LatLng>().toList();
    fitMapToPoints(
      _mapController,
      points,
      padding: const EdgeInsets.fromLTRB(42, 72, 42, 42),
      maxZoom: 15,
    );
  }

  void _syncRideSocket() {
    if (widget.api != null || !ApiConfig.wsUrl.contains('workers.dev')) return;
    Map<String, dynamic>? activeRide;
    for (final offer in _offers) {
      if (offer['status'] != 'ACCEPTED' || offer['service'] is! Map) continue;
      final service = Map<String, dynamic>.from(offer['service'] as Map);
      if (const [
        'ACCEPTED',
        'MISSED_PICKUP',
        'ARRIVED',
        'IN_PROGRESS',
      ].contains(service['status'])) {
        activeRide = service;
        break;
      }
    }
    final serviceId = activeRide?['id'] as String?;
    if (serviceId == _rideWsServiceId) return;

    _rideWs?.dispose();
    _rideWs = null;
    _rideWsServiceId = serviceId;
    if (serviceId == null) return;

    final auth = context.read<AuthProvider>();
    final socket = WsService(
      tokenProvider: () => auth.token,
      serviceId: serviceId,
    );
    _rideWs = socket;
    for (final event in [
      'service:status',
      'service:payment',
      'service:waiting',
    ]) {
      socket.listen(event, (data) {
        if (data['serviceId'] == serviceId) unawaited(_refresh());
      });
    }
    socket.listen('session:invalid', (_) => _forceLogout());
    socket.connect();
  }

  void _showPendingProviderRating() {
    if (!mounted) return;
    Map<String, dynamic>? completed;
    for (final offer in _acceptedOffers) {
      final service = Map<String, dynamic>.from(offer['service'] as Map);
      if (service['status'] == 'COMPLETED' &&
          !_providerRatingShown.contains(service['id']) &&
          !_providerRatingSubmitted.contains(service['id'])) {
        completed = service;
        break;
      }
    }
    if (completed == null) return;
    final serviceId = completed['id'] as String;
    _providerRatingShown.add(serviceId);
    WidgetsBinding.instance.addPostFrameCallback((_) async {
      if (!mounted) return;
      await showDialog<void>(
        context: context,
        barrierDismissible: true,
        builder: (dialogContext) => AlertDialog(
          content: SizedBox(
            width: double.maxFinite,
            child: RideRatingForm(
              serviceId: serviceId,
              forPassenger: true,
              onRatingSubmitted: () {
                _providerRatingSubmitted.add(serviceId);
                Navigator.pop(dialogContext);
                if (mounted) _refresh();
              },
            ),
          ),
        ),
      );
      if (!_providerRatingSubmitted.contains(serviceId)) {
        _providerRatingShown.remove(serviceId);
      }
      if (mounted) _refresh();
    });
  }

  String _message(Object e) => e.toString().replaceFirst('Exception: ', '');

  /// Chamado quando o servidor fecha o WS com 1008 (sessão inválida):
  /// faz logout local e redireciona para o login.
  Future<void> _forceLogout() async {
    if (!mounted) return;
    await context.read<AuthProvider>().logout();
    if (!mounted) return;
    if (context.mounted) context.go('/login');
  }

  String _money(dynamic value) =>
      'R\$ ${(num.tryParse('$value') ?? 0).toStringAsFixed(2).replaceAll('.', ',')}';
  String _status(dynamic value) =>
      const {
        'PENDING': 'Aguardando motorista',
        'OFFERED': 'Procurando motorista',
        'ACCEPTED': 'A caminho do passageiro',
        'MISSED_PICKUP': 'Passou do ponto — retornando ao passageiro',
        'ARRIVED': 'Aguardando embarque',
        'IN_PROGRESS': 'Viagem em andamento',
        'COMPLETED': 'Viagem concluída',
        'CANCELLED': 'Viagem cancelada',
      }[value] ??
      '$value';

  Marker _ownVehicleMarker(LatLng point) {
    final vehicleType = (_profile?['vehicleType'] as String?)?.toLowerCase() ?? '';
    final assetPath = vehicleType.contains('moto')
        ? 'assets/map_markers/motorcycle.png'
        : 'assets/map_markers/car.png';
    return Marker(
      point: point,
      width: 52,
      height: 52,
      child: Transform.rotate(
        angle: _simulatingGps ? _simBearing * math.pi / 180.0 : 0,
        child: Image.asset(assetPath, fit: BoxFit.contain),
      ),
    );
  }

  Future<void> _action(Future<void> Function() run) async {
    if (_busy) return;
    setState(() => _busy = true);
    try {
      await run();
      await _refresh();
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(
          context,
        ).showSnackBar(SnackBar(content: Text(_message(e))));
      }
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<String?> _requestStartPin() {
    return showDialog<String>(
      context: context,
      builder: (dialogContext) => const _StartPinDialog(),
    );
  }

  Future<void> _advanceActiveTrip(Map<String, dynamic> trip) async {
    final status = trip['status'] as String? ?? '';
    final nextStatus = switch (status) {
      'ACCEPTED' || 'MISSED_PICKUP' => 'ARRIVED',
      'ARRIVED' => 'IN_PROGRESS',
      'IN_PROGRESS' => 'COMPLETED',
      _ => null,
    };
    if (nextStatus == null) return;

    final pin = status == 'ARRIVED' ? await _requestStartPin() : null;
    if (!mounted || (status == 'ARRIVED' && pin == null)) return;
    await _action(() async {
      final payload = <String, dynamic>{'status': nextStatus};
      if (pin != null) {
        payload['pin'] = pin;
      }
      await _api.request('POST', '/services/${trip['id']}/status', payload);
    });
  }

  Future<void> _markMissedPickup(Map<String, dynamic> trip) async {
    await _action(() async {
      await _api.request('POST', '/services/${trip['id']}/status', {
        'status': 'MISSED_PICKUP',
      });
    });
  }

  Widget _activeTripTopPanel(Map<String, dynamic> trip) {
    final status = trip['status'] as String? ?? '';
    final isInTrip = status == 'IN_PROGRESS';
    final toPickup = status == 'ACCEPTED' || status == 'MISSED_PICKUP';
    final targetLat = trip[isInTrip ? 'destLat' : 'originLat'] as num?;
    final targetLng = trip[isInTrip ? 'destLng' : 'originLng'] as num?;
    final remainingKm =
        _position != null && targetLat != null && targetLng != null
        ? _haversineDistance(
            _position!.latitude,
            _position!.longitude,
            targetLat.toDouble(),
            targetLng.toDouble(),
          )
        : null;
    final tripDistanceKm = trip['destLat'] is num && trip['destLng'] is num
        ? _haversineDistance(
            (trip['originLat'] as num).toDouble(),
            (trip['originLng'] as num).toDouble(),
            (trip['destLat'] as num).toDouble(),
            (trip['destLng'] as num).toDouble(),
          )
        : 0.0;
    final acceptedAt = DateTime.tryParse(
      '${trip['driverAcceptedAt'] ?? trip['createdAt'] ?? ''}',
    );
    final acceptedOffer = _offers.where((offer) {
      final service = offer['service'];
      return offer['status'] == 'ACCEPTED' &&
          service is Map &&
          service['id'] == trip['id'];
    }).firstOrNull;
    final fareValues = [
      trip['finalAmount'],
      trip['totalAmount'],
      trip['suggestedPrice'],
      acceptedOffer?['price'],
    ];
    var passengerFare = 0.0;
    for (final value in fareValues) {
      final amount = value is num
          ? value.toDouble()
          : double.tryParse('$value') ?? 0;
      if (amount > 0) {
        passengerFare = amount;
        break;
      }
    }
    final commission = passengerFare * 0.025;
    final driverNet = passengerFare - commission;
    final suggestedFare = trip['suggestedPrice'] is num
        ? (trip['suggestedPrice'] as num).toDouble()
        : double.tryParse('${trip['suggestedPrice']}') ?? 0;
    final cancellationBase = trip['finalAmount'] is num
        ? (trip['finalAmount'] as num).toDouble()
        : double.tryParse('${trip['finalAmount']}') ?? 0;
    final cancellationEstimate = math.max(suggestedFare, cancellationBase);
    final vehicleType =
        (_profile?['vehicleType'] as String?)?.toLowerCase() ?? '';
    final kmPerLiter = vehicleType.contains('moto') ? 35.0 : 12.0;
    final fuelEstimate =
        ((remainingKm ?? 0) + tripDistanceKm) / kmPerLiter * 5.8;
    final pricePerKm = tripDistanceKm > 0
        ? passengerFare / tripDistanceKm
        : 0.0;
    final pickupReady =
        toPickup &&
        remainingKm != null &&
        remainingKm <= _pickupArrivalRadiusKm;
    final nextStatus = switch (status) {
      'ACCEPTED' || 'MISSED_PICKUP' => 'ARRIVED',
      'ARRIVED' => 'IN_PROGRESS',
      'IN_PROGRESS' => 'COMPLETED',
      _ => null,
    };
    final stageLabel = switch (status) {
      'ACCEPTED' => 'Cheguei na origem',
      'MISSED_PICKUP' => 'Voltei ao ponto',
      'ARRIVED' => 'Iniciar viagem',
      'IN_PROGRESS' => 'Finalizar viagem',
      _ => '',
    };

    return Container(
      margin: const EdgeInsets.only(top: 8),
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
      decoration: BoxDecoration(
        color: Colors.white.withValues(alpha: 0.97),
        borderRadius: BorderRadius.circular(12),
        boxShadow: [
          BoxShadow(
            color: Colors.black.withValues(alpha: 0.15),
            blurRadius: 12,
            offset: const Offset(0, 3),
          ),
        ],
      ),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          Row(
            children: [
              Expanded(
                child: _topRideMetric(
                  icon: Icons.receipt_long_outlined,
                  label: 'PAGAMENTO',
                  value: _money(passengerFare),
                ),
              ),
              const SizedBox(width: 8),
              Expanded(
                child: _topRideMetric(
                  icon: Icons.percent,
                  label: 'COMISSÃO 2,5%',
                  value: '- ${_money(commission)}',
                ),
              ),
              const SizedBox(width: 8),
              Expanded(
                child: _topRideMetric(
                  icon: Icons.account_balance_wallet_outlined,
                  label: 'VOCÊ RECEBE',
                  value: _money(driverNet),
                ),
              ),
            ],
          ),
          const SizedBox(height: 8),
          Container(
            width: double.infinity,
            padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 7),
            decoration: BoxDecoration(
              color: BrandColors.primary.withValues(alpha: 0.08),
              borderRadius: BorderRadius.circular(8),
            ),
            child: Row(
              children: [
                Icon(Icons.info_outline, size: 17, color: BrandColors.primary),
                const SizedBox(width: 7),
                Expanded(
                  child: Text(
                    _status(status),
                    style: const TextStyle(
                      fontSize: 12,
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                ),
              ],
            ),
          ),
          if (status == 'ARRIVED') ...[
            const SizedBox(height: 6),
            StreamBuilder<DateTime>(
              stream: Stream<DateTime>.periodic(
                const Duration(seconds: 1),
                (_) => DateTime.now(),
              ),
              initialData: DateTime.now(),
              builder: (context, snapshot) {
                final started = DateTime.tryParse(
                  '${trip['waitingStartedAt'] ?? ''}',
                );
                final elapsed = started == null
                    ? Duration.zero
                    : snapshot.data!.difference(started);
                final seconds = math.max(0, elapsed.inSeconds);
                final color = seconds < 120
                    ? Colors.green
                    : seconds < 300
                    ? Colors.amber.shade800
                    : Colors.red;
                final minutes = (seconds ~/ 60).toString().padLeft(2, '0');
                final rest = (seconds % 60).toString().padLeft(2, '0');
                return Column(
                  children: [
                    Row(
                      children: [
                        Expanded(
                          child: ClipRRect(
                            borderRadius: BorderRadius.circular(6),
                            child: LinearProgressIndicator(
                              minHeight: 8,
                              value: (seconds / 300).clamp(0.0, 1.0),
                              backgroundColor: Colors.grey.shade200,
                              valueColor: AlwaysStoppedAnimation<Color>(color),
                            ),
                          ),
                        ),
                        const SizedBox(width: 8),
                        Text(
                          '$minutes:$rest',
                          style: TextStyle(
                            color: color,
                            fontWeight: FontWeight.w900,
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: 2),
                    Align(
                      alignment: Alignment.centerLeft,
                      child: Text(
                        seconds < 120
                            ? 'Tempo gratuito de espera'
                            : 'Taxa de espera sendo adicionada',
                        style: TextStyle(fontSize: 10, color: color),
                      ),
                    ),
                  ],
                );
              },
            ),
          ],
          const SizedBox(height: 4),
          InkWell(
            onTap: () => setState(() => _showTripDetails = !_showTripDetails),
            borderRadius: BorderRadius.circular(8),
            child: Padding(
              padding: const EdgeInsets.symmetric(vertical: 6),
              child: Row(
                children: [
                  Icon(
                    _showTripDetails ? Icons.menu_open : Icons.menu,
                    size: 18,
                    color: BrandColors.primary,
                  ),
                  const SizedBox(width: 6),
                  const Expanded(
                    child: Text(
                      'Mais dados da corrida',
                      style: TextStyle(
                        fontSize: 12,
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                  ),
                  Icon(
                    _showTripDetails ? Icons.expand_less : Icons.expand_more,
                    color: BrandColors.primary,
                  ),
                ],
              ),
            ),
          ),
          if (_showTripDetails) ...[
            Row(
              children: [
                Expanded(
                  child: StreamBuilder<DateTime>(
                    stream: Stream<DateTime>.periodic(
                      const Duration(seconds: 1),
                      (_) => DateTime.now(),
                    ),
                    initialData: DateTime.now(),
                    builder: (context, snapshot) => _topRideMetric(
                      icon: Icons.schedule,
                      label: 'DESDE O ACEITE',
                      value: acceptedAt == null
                          ? '--:--'
                          : _elapsedLabel(
                              snapshot.data!.difference(acceptedAt),
                            ),
                    ),
                  ),
                ),
                const SizedBox(width: 8),
                Expanded(
                  child: _topRideMetric(
                    icon: Icons.near_me_outlined,
                    label: isInTrip ? 'ATÉ O DESTINO' : 'ATÉ O PASSAGEIRO',
                    value: remainingKm == null
                        ? '-- km'
                        : '${remainingKm.toStringAsFixed(1)} km',
                  ),
                ),
                const SizedBox(width: 8),
                Expanded(
                  child: _topRideMetric(
                    icon: Icons.payments_outlined,
                    label: 'CANCEL. PREVISTO',
                    value: cancellationEstimate > 0
                        ? _money(cancellationEstimate)
                        : '--',
                  ),
                ),
              ],
            ),
            const SizedBox(height: 8),
            Row(
              children: [
                Expanded(
                  child: _topRideMetric(
                    icon: Icons.local_gas_station_outlined,
                    label: 'COMBUSTÍVEL EST.',
                    value: _money(fuelEstimate),
                  ),
                ),
                const SizedBox(width: 8),
                Expanded(
                  child: _topRideMetric(
                    icon: Icons.route_outlined,
                    label: 'CUSTO POR KM',
                    value: pricePerKm > 0 ? '${_money(pricePerKm)}/km' : '--',
                  ),
                ),
              ],
            ),
          ],
          if (_externalNavigationPending)
            const Align(
              alignment: Alignment.centerLeft,
              child: Padding(
                padding: EdgeInsets.only(top: 4, left: 4),
                child: Text(
                  'Volte ao VeloDireto para atualizar a viagem.',
                  style: TextStyle(fontSize: 11, color: BrandColors.muted),
                ),
              ),
            ),
          if (status == 'ACCEPTED' && _passedPickupOrigin) ...[
            const SizedBox(height: 6),
            OutlinedButton.icon(
              onPressed: _busy ? null : () => _markMissedPickup(trip),
              icon: const Icon(Icons.wrong_location_outlined),
              label: const Text('Passei do ponto'),
              style: OutlinedButton.styleFrom(
                minimumSize: const Size.fromHeight(42),
                foregroundColor: Colors.red,
              ),
            ),
          ],
          if (toPickup && !pickupReady)
            Padding(
              padding: const EdgeInsets.only(top: 4),
              child: Text(
                remainingKm == null
                    ? 'Aguardando localização GPS para confirmar a chegada.'
                    : 'Chegada disponível a até 80 m da origem.',
                textAlign: TextAlign.center,
                style: const TextStyle(fontSize: 11, color: Colors.black54),
              ),
            ),
          if (nextStatus != null && (!toPickup || pickupReady)) ...[
            const SizedBox(height: 6),
            FilledButton(
              onPressed: _busy ? null : () => _advanceActiveTrip(trip),
              style: FilledButton.styleFrom(
                minimumSize: const Size.fromHeight(42),
              ),
              child: Text(stageLabel),
            ),
          ],
        ],
      ),
    );
  }

  Widget _topRideMetric({
    required IconData icon,
    required String label,
    required String value,
  }) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Row(
          children: [
            Icon(icon, size: 14, color: BrandColors.primary),
            const SizedBox(width: 4),
            Flexible(
              child: Text(
                label,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: const TextStyle(
                  fontSize: 9,
                  fontWeight: FontWeight.w700,
                  color: BrandColors.muted,
                ),
              ),
            ),
          ],
        ),
        const SizedBox(height: 3),
        Text(
          value,
          maxLines: 1,
          overflow: TextOverflow.ellipsis,
          style: const TextStyle(fontSize: 14, fontWeight: FontWeight.w800),
        ),
      ],
    );
  }

  String _elapsedLabel(Duration elapsed) {
    if (elapsed.isNegative) elapsed = Duration.zero;
    final hours = elapsed.inHours;
    final minutes = elapsed.inMinutes.remainder(60).toString().padLeft(2, '0');
    final seconds = elapsed.inSeconds.remainder(60).toString().padLeft(2, '0');
    return hours > 0 ? '$hours:$minutes:$seconds' : '$minutes:$seconds';
  }

  Future<void> _setAvailable(bool value) => _action(() async {
    if (value) {
      if (_profile?['vehicleType'] == null) {
        throw Exception(
          'Cadastre seu veículo em Ajustes antes de ficar online.',
        );
      }
      if (!await _updateLocation()) {
        throw Exception(
          _locationError ?? 'Atualize sua localização para ficar online.',
        );
      }
    }
    final response = await _api.request('PATCH', '/providers/availability', {
      'available': value,
    });
    if (!mounted) return;
    final confirmed = response is Map && response['available'] is bool
        ? response['available'] as bool
        : value;
    setState(() {
      _profile = {...?_profile, 'available': confirmed};
    });
  });

  Future<bool> _updateLocation() async {
    if (_locating || _simulatingGps || !mounted) return false;
    setState(() => _locating = true);
    try {
      final position = await _location.getCurrentPosition();
      await _api.request('POST', '/providers/location', {
        'lat': position.latitude,
        'lng': position.longitude,
        if (position.heading.isFinite) 'heading': position.heading,
        if (position.speed.isFinite)
          'speedKmh': position.speed < 0 ? 0 : position.speed * 3.6,
      });
      if (!mounted) return false;
      setState(() {
        _position = LatLng(position.latitude, position.longitude);
        _locationError = null;
        _trackPickupProgress(_position);
      });
      if (position.speed.isFinite &&
          position.speed > 1 &&
          position.heading.isFinite) {
        _scheduleMapMove(
          LatLng(position.latitude, position.longitude),
          _activeTrip == null ? 15.5 : 16.5,
          -position.heading,
        );
      } else {
        _scheduleMapMove(
          LatLng(position.latitude, position.longitude),
          _activeTrip == null ? 15.5 : 16.5,
        );
      }
      return true;
    } catch (e) {
      if (mounted) setState(() => _locationError = _message(e));
      return false;
    } finally {
      if (mounted) setState(() => _locating = false);
    }
  }

  Map<String, dynamic>? get _activeTrip {
    for (final offer in _offers) {
      final rawService = offer['service'];
      if (rawService is! Map) continue;
      final service = Map<String, dynamic>.from(rawService);
      if ([
        'ACCEPTED',
        'MISSED_PICKUP',
        'ARRIVED',
        'IN_PROGRESS',
      ].contains(service['status'])) {
        return service;
      }
    }
    return null;
  }

  void _trackPickupProgress(LatLng? position) {
    final trip = _activeTrip;
    if (trip == null || trip['status'] != 'ACCEPTED') {
      _pickupProgressServiceId = null;
      _lastPickupDistanceKm = null;
      _enteredPickupRadius = false;
      _passedPickupOrigin = false;
      return;
    }

    final serviceId = trip['id'] as String?;
    if (serviceId != _pickupProgressServiceId) {
      _pickupProgressServiceId = serviceId;
      _lastPickupDistanceKm = null;
      _enteredPickupRadius = false;
      _passedPickupOrigin = false;
    }
    if (position == null) return;

    final distanceKm = _haversineDistance(
      position.latitude,
      position.longitude,
      (trip['originLat'] as num).toDouble(),
      (trip['originLng'] as num).toDouble(),
    );
    if (distanceKm <= _pickupArrivalRadiusKm) _enteredPickupRadius = true;
    final previousDistanceKm = _lastPickupDistanceKm;
    if (_enteredPickupRadius &&
        previousDistanceKm != null &&
        distanceKm > _pickupArrivalRadiusKm &&
        distanceKm > previousDistanceKm + 0.01) {
      _passedPickupOrigin = true;
    }
    _lastPickupDistanceKm = distanceKm;
  }

  String get _topBarLabel {
    final activeTrip = _activeTrip;
    // Rótulos vêm do bloco availability_toggle quando o layout define.
    final toggle = _blockOfType('availability_toggle');
    final offlineLabel =
        toggle?.textOr('VOCÊ ESTÁ OFFLINE', 'offlineLabel') ??
        'VOCÊ ESTÁ OFFLINE';
    final onlineLabel =
        toggle?.textOr('VOCÊ ESTÁ ONLINE', 'onlineLabel') ?? 'VOCÊ ESTÁ ONLINE';
    if (activeTrip == null) {
      return _available ? onlineLabel : offlineLabel;
    }
    final status = activeTrip['status'] as String? ?? '';
    if (status == 'ACCEPTED' || status == 'MISSED_PICKUP') {
      final originLat = (activeTrip['originLat'] as num).toDouble();
      final originLng = (activeTrip['originLng'] as num).toDouble();
      final distM = _position != null
          ? (_haversineDistance(
                      _position!.latitude,
                      _position!.longitude,
                      originLat,
                      originLng,
                    ) *
                    1000)
                .round()
          : null;
      if (distM == null) return 'A CAMINHO DO PASSAGEIRO';
      if (distM <= 5) return '📍 NO LOCAL (0m)!';
      return '📍 A ${distM}m DO PASSAGEIRO';
    }
    if (status == 'ARRIVED') {
      return '📍 AGUARDANDO PASSAGEIRO';
    }
    if (status == 'IN_PROGRESS') {
      return '🚕 EM VIAGEM AO DESTINO';
    }
    return _available ? onlineLabel : offlineLabel;
  }

  Color get _topBarColor {
    final activeTrip = _activeTrip;
    if (activeTrip == null) {
      return _available ? BrandColors.success : Colors.blueGrey.shade800;
    }
    final status = activeTrip['status'] as String? ?? '';
    if (status == 'ARRIVED') return const Color(0xFF168A55);
    if (status == 'IN_PROGRESS') return BrandColors.primaryContainer;
    return BrandColors.primary;
  }

  Future<void> _updateRoute() async {
    final trip = _activeTrip;
    final position = _position;
    if (trip == null || position == null || widget.tab != 0) {
      if (mounted && _route.isNotEmpty) {
        setState(() {
          _route = [];
          _routeKey = null;
        });
      }
      return;
    }
    final inTrip = trip['status'] == 'IN_PROGRESS';
    final lat = trip[inTrip ? 'destLat' : 'originLat'] as num?;
    final lng = trip[inTrip ? 'destLng' : 'originLng'] as num?;
    if (lat == null || lng == null) return;
    final key =
        '${trip['id']}:${trip['status']}:'
        '${position.latitude.toStringAsFixed(3)}:${position.longitude.toStringAsFixed(3)}';
    if (_routeKey == key) return;
    _routeKey = key;
    final route = await _maps.getRoute(
      originLat: position.latitude,
      originLng: position.longitude,
      destLat: lat.toDouble(),
      destLng: lng.toDouble(),
    );
    if (!mounted || _routeKey != key) return;
    setState(() => _route = route.map((p) => LatLng(p.lat, p.lng)).toList());
    fitMapToPoints(_mapController, [
      position,
      LatLng(lat.toDouble(), lng.toDouble()),
      ..._route,
    ]);
    if (route.isEmpty) _routeKey = null;
  }

  void _syncOfferSound() {
    final offerId = _pendingOffer?['offerId'] as String?;
    if (offerId == null) {
      _offerSoundTimer?.cancel();
      _offerSoundTimer = null;
      _offerSoundOfferId = null;
      return;
    }
    if (_offerSoundTimer?.isActive == true && _offerSoundOfferId == offerId) {
      return;
    }
    _offerSoundTimer?.cancel();
    _offerSoundOfferId = offerId;

    SystemSound.play(SystemSoundType.alert);
    _offerSoundTimer = Timer.periodic(const Duration(seconds: 2), (_) {
      final stillPending = mounted && _pendingOffer?['offerId'] == offerId;
      if (!stillPending) {
        _offerSoundTimer?.cancel();
        _offerSoundTimer = null;
        if (_offerSoundOfferId == offerId) _offerSoundOfferId = null;
        return;
      }
      SystemSound.play(SystemSoundType.alert);
    });
  }

  @override
  Widget build(BuildContext context) {
    if (widget.tab == 0 &&
        ApiConfig.requireDatabaseLayouts &&
        (_layoutLoading || !_layout.fromDatabase || _layout.blocks.isEmpty)) {
      return Scaffold(
        backgroundColor: BrandColors.background,
        body: Center(
          child: _layoutLoading
              ? const CircularProgressIndicator()
              : Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    const Text('O Radar do motorista exige um layout publicado no banco.'),
                    TextButton(
                      onPressed: _loadLayout,
                      child: const Text('Tentar novamente'),
                    ),
                  ],
                ),
        ),
      );
    }
    // Para as abas 1, 2, 3 usamos o AppBar padrão. Para a Home (Radar - tab 0), tudo é flutuante sobre o Mapa!
    final showAppBar = widget.tab != 0 && _pendingOffer == null;

    return Scaffold(
      appBar: showAppBar
          ? AppBar(
              title: Text(_screenTitle ?? _titles[widget.tab]),
              actions: [
                IconButton(
                  tooltip: 'Atualizar',
                  onPressed: _refreshing ? null : _refresh,
                  icon: const Icon(Icons.refresh),
                ),
                IconButton(
                  tooltip: 'Perfil',
                  onPressed: () =>
                      context.push('/provider/profile').then((_) => _refresh()),
                  icon: const Icon(Icons.person_outline),
                ),
              ],
            )
          : null,
      body: Stack(
        children: [
          _loading
              ? const Center(child: CircularProgressIndicator())
              : (widget.tab == 0
                    ? _buildRadarMapView()
                    : RefreshIndicator(
                        onRefresh: _refresh,
                        child: ScreenLayoutBody(
                          screenKey: switch (widget.tab) {
                            1 => 'provider_wallet',
                            2 => 'provider_activity',
                            3 => 'provider_settings',
                            _ => 'provider_home',
                          },
                          tokenProvider: () =>
                              context.read<AuthProvider>().token,
                          renderScreenTitle: false,
                          onLayoutLoaded: (layout) {
                            final title = layout.screenTitle;
                            if (mounted &&
                                title != null &&
                                title != _screenTitle) {
                              setState(() => _screenTitle = title);
                            }
                          },
                          actions: {
                            'navigation.provider.home': (_) async =>
                                context.go('/provider/home'),
                            'provider.settings.open_profile': (_) async {
                              await context.push('/provider/profile');
                              await _refresh();
                            },
                            'provider.settings.toggle_availability': (_) =>
                                _setAvailable(!_available),
                            'auth.logout': (_) async {
                              await context.read<AuthProvider>().logout();
                              if (context.mounted) context.go('/login');
                            },
                          },
                          child: ListView(
                            padding: const EdgeInsets.all(20),
                            physics: const AlwaysScrollableScrollPhysics(),
                            children: [
                              if (_error != null) _errorCard(_error!, _refresh),
                              if (_profile != null)
                                ...switch (widget.tab) {
                                  1 => _wallet(),
                                  2 => _activity(),
                                  3 => _settings(),
                                  _ => const [],
                                },
                            ],
                          ),
                        ),
                      )),

          // Oferta em tela inteira para priorizar a decisão do motorista.
          // Desligar o bloco `offer_modal` no painel devolve a oferta para o
          // radar, em vez de cobrir a tela.
          if (_pendingOffer != null && _showOfferModal)
            Positioned.fill(
              child: Material(
                elevation: 16,
                clipBehavior: Clip.antiAlias,
                child: SizedBox.expand(
                  child: _showOfferModalOverlay(_pendingOffer!),
                ),
              ),
            ),
        ],
      ),
      bottomNavigationBar: _pendingOffer != null || _activeTrip != null
          ? null
          : SafeArea(
              top: false,
              child: Padding(
                padding: const EdgeInsets.fromLTRB(14, 0, 14, 10),
                child: DecoratedBox(
                  decoration: BoxDecoration(
                    color: Colors.white,
                    borderRadius: BorderRadius.circular(BrandColors.radiusCard),
                    border: Border.all(
                      color: BrandColors.primary.withValues(alpha: 0.12),
                    ),
                    boxShadow: [
                      BoxShadow(
                        color: Colors.black.withValues(alpha: 0.12),
                        blurRadius: 20,
                        offset: const Offset(0, 8),
                      ),
                    ],
                  ),
                  child: ClipRRect(
                    borderRadius: BorderRadius.circular(BrandColors.radiusCard),
                    child: NavigationBar(
                      selectedIndex: widget.tab,
                      onDestinationSelected: (index) {
                        if (index != widget.tab) context.go(_paths[index]);
                      },
                      backgroundColor: Colors.transparent,
                      elevation: 0,
                      destinations: const [
                        NavigationDestination(
                          icon: Icon(Icons.radar),
                          label: 'Radar',
                        ),
                        NavigationDestination(
                          icon: Icon(Icons.account_balance_wallet_outlined),
                          label: 'Carteira',
                        ),
                        NavigationDestination(
                          icon: Icon(Icons.history),
                          label: 'Atividade',
                        ),
                        NavigationDestination(
                          icon: Icon(Icons.tune),
                          label: 'Ajustes',
                        ),
                      ],
                    ),
                  ),
                ),
              ),
            ),
    );
  }

  Widget _errorCard(String text, VoidCallback retry) => Card(
    child: Padding(
      padding: const EdgeInsets.all(12),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(text),
          TextButton(onPressed: retry, child: const Text('Tentar novamente')),
        ],
      ),
    ),
  );

  // Home (Radar) - Fullscreen Map with floating controls
  Widget _buildRadarMapView() {
    final defaultPoint =
        _position ?? const LatLng(-5.526, -47.477); // Imperatriz MA default
    final banner = _blockOfType('banner');

    return Stack(
      children: [
        // 1. Mapa ocupando 100% da tela de fundo
        Positioned.fill(
          child: OsmMap(
            controller: _mapController,
            initialCenter: defaultPoint,
            initialZoom: 15,
            // Visão de navegação: quanto mais inclinado, mais pista à frente
            // aparece (o veículo fica acima do centro da tela).
            pitch: _mapTilted ? 42 : 0,
            myLocationEnabled: false,
            myLocation: _position,
            // routePoints vazio — usamos extraPolylines para controlar a cor
            routePoints: const [],
            extraPolylines: [
              if (_route.isNotEmpty)
                Polyline(
                  points: _route,
                  strokeWidth: 5.5,
                  // Vermelho deixa claro o trajeto até o passageiro.
                  // Depois do embarque, a rota da viagem volta a ser roxa.
                  color: _activeTrip?['status'] == 'ACCEPTED'
                      ? Colors.red
                      : BrandColors.primary,
                  borderColor: Colors.white.withValues(alpha: 0.4),
                  borderStrokeWidth: 2,
                ),
            ],
            markers: [
              if (_activeTrip != null) ..._tripMarkers(_activeTrip!),
              if (_position != null) _ownVehicleMarker(_position!),
            ],
          ),
        ),

        // 2. Ilha Dinâmica do motorista: substitui os controles dispersos.
        if (_activeTrip == null)
          Positioned(
            top: 0,
            left: 0,
            right: 0,
            child: SafeArea(
              child: Padding(
                padding: const EdgeInsets.symmetric(
                  horizontal: 16,
                  vertical: 8,
                ),
                child: Center(
                  child: AnimatedContainer(
                    duration: const Duration(milliseconds: 280),
                    curve: Curves.easeOutBack,
                    width: _dynamicIslandExpanded ? 310 : 150,
                    height: _dynamicIslandExpanded ? 76 : 42,
                    decoration: BoxDecoration(
                      color: _topBarColor,
                      borderRadius: BorderRadius.circular(28),
                      boxShadow: const [
                        BoxShadow(
                          color: Colors.black26,
                          blurRadius: 10,
                          offset: Offset(0, 4),
                        ),
                      ],
                    ),
                    child: InkWell(
                      borderRadius: BorderRadius.circular(28),
                      onTap: () => setState(
                        () => _dynamicIslandExpanded = !_dynamicIslandExpanded,
                      ),
                      child: Padding(
                        padding: const EdgeInsets.symmetric(
                          horizontal: 14,
                          vertical: 8,
                        ),
                        child: _dynamicIslandExpanded
                            ? Row(
                                children: [
                                  Icon(
                                    _available
                                        ? Icons.toggle_on
                                        : Icons.toggle_off,
                                    color: Colors.white,
                                    size: 30,
                                  ),
                                  const SizedBox(width: 8),
                                  Expanded(
                                    child: Text(
                                      _topBarLabel,
                                      style: const TextStyle(
                                        color: Colors.white,
                                        fontWeight: FontWeight.w900,
                                      ),
                                    ),
                                  ),
                                  IconButton(
                                    tooltip: 'Alterar disponibilidade',
                                    onPressed: _busy
                                        ? null
                                        : () => _setAvailable(!_available),
                                    icon: const Icon(
                                      Icons.swap_vert,
                                      color: Colors.white,
                                    ),
                                  ),
                                ],
                              )
                            : Row(
                                mainAxisAlignment: MainAxisAlignment.center,
                                children: [
                                  Container(
                                    width: 10,
                                    height: 10,
                                    decoration: BoxDecoration(
                                      shape: BoxShape.circle,
                                      color: _available
                                          ? Colors.lightGreenAccent
                                          : Colors.grey,
                                    ),
                                  ),
                                  const SizedBox(width: 8),
                                  Flexible(
                                    child: Text(
                                      _topBarLabel,
                                      overflow: TextOverflow.ellipsis,
                                      style: const TextStyle(
                                        color: Colors.white,
                                        fontSize: 11,
                                        fontWeight: FontWeight.w900,
                                      ),
                                    ),
                                  ),
                                ],
                              ),
                      ),
                    ),
                  ),
                ),
              ),
            ),
          ),
        if (_activeTrip != null)
          Positioned(
            top: 0,
            left: 0,
            right: 0,
            child: SafeArea(
              child: Padding(
                padding: const EdgeInsets.symmetric(
                  horizontal: 16,
                  vertical: 8,
                ),
                child: _activeTripTopPanel(_activeTrip!),
              ),
            ),
          ),

        // 3. Status Bar / Alertas de Veículo & Corridas em Andamento Flutuantes no Rodapé
        Positioned(
          left: 16,
          right: 16,
          bottom: 16,
          child: ConstrainedBox(
            constraints: BoxConstraints(
              maxHeight: MediaQuery.sizeOf(context).height * .42,
            ),
            child: SingleChildScrollView(
              reverse: true,
              padding: const EdgeInsets.only(top: 8),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  if (_busy) const LinearProgressIndicator(),
                  if (banner != null && _blockVisible('banner')) ...[
                    LayoutBlocks.banner(context, banner),
                    const SizedBox(height: 8),
                  ],
                  if (_error != null) ...[
                    _errorCard(_error!, _refresh),
                    const SizedBox(height: 8),
                  ],
                  if (_profile?['vehicleType'] == null)
                    Card(
                      elevation: 6,
                      shape: RoundedRectangleBorder(
                        borderRadius: BorderRadius.circular(16),
                      ),
                      child: ListTile(
                        leading: const Icon(
                          Icons.directions_car,
                          color: Colors.amber,
                        ),
                        title: const Text(
                          'Cadastre seu veículo',
                          style: TextStyle(fontWeight: FontWeight.bold),
                        ),
                        subtitle: const Text(
                          'Informe carro ou moto para receber chamadas.',
                        ),
                        trailing: const Icon(Icons.chevron_right),
                        onTap: () => context
                            .push('/provider/profile')
                            .then((_) => _refresh()),
                      ),
                    ),
                  if (_pendingOffer != null && !_showOfferModal) ...[
                    _pendingOfferRadarCard(_pendingOffer!),
                  ] else if (_acceptedOffers.isNotEmpty) ...[
                    ..._acceptedOffers.map(_tripCard),
                  ] else if (_blockVisible('offer_feed') &&
                      _available &&
                      _profile?['vehicleType'] != null) ...[
                    Container(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 20,
                        vertical: 14,
                      ),
                      decoration: BoxDecoration(
                        color: Colors.white.withValues(alpha: 0.92),
                        borderRadius: BorderRadius.circular(24),
                        boxShadow: const [
                          BoxShadow(
                            color: Colors.black12,
                            blurRadius: 10,
                            offset: Offset(0, 4),
                          ),
                        ],
                      ),
                      child: Row(
                        children: [
                          const Icon(Icons.radar, color: Colors.green),
                          const SizedBox(width: 12),
                          Expanded(
                            // Texto vem do bloco offer_feed quando definido.
                            child: Text(
                              _blockOfType('offer_feed')?.textOr(
                                    'Procurando corridas na sua área…',
                                    'searchingText',
                                  ) ??
                                  'Procurando corridas na sua área…',
                              style: const TextStyle(
                                fontWeight: FontWeight.w700,
                                fontSize: 14,
                                color: Colors.black87,
                              ),
                            ),
                          ),
                        ],
                      ),
                    ),
                  ],
                ],
              ),
            ),
          ),
        ),
        if (_blockVisible('earnings_summary') && _activeTrip == null)
          Positioned(
            left: 16,
            right: 16,
            bottom: 96,
            child: _earningsSummaryCard(),
          ),
      ],
    );
  }

  /// Cartão de ganhos do dia. Título, cor e visibilidade vêm do bloco
  /// `earnings_summary`; os valores vêm sempre de `_earnings` (API).
  Widget _pendingOfferRadarCard(Map<String, dynamic> offer) {
    final service = Map<String, dynamic>.from(offer['service'] as Map);
    final amount =
        num.tryParse(
          '${offer['price'] ?? service['finalAmount'] ?? service['suggestedPrice'] ?? 0}',
        ) ??
        0;
    final offerId = offer['offerId'];
    return Container(
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(
        color: Colors.white.withValues(alpha: 0.97),
        borderRadius: BorderRadius.circular(16),
        border: Border.all(color: BrandColors.primary.withValues(alpha: 0.2)),
        boxShadow: const [
          BoxShadow(
            color: Colors.black12,
            blurRadius: 12,
            offset: Offset(0, 4),
          ),
        ],
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            children: [
              const Icon(Icons.radar, color: BrandColors.primary),
              const SizedBox(width: 8),
              const Expanded(
                child: Text(
                  'Nova corrida',
                  style: TextStyle(fontWeight: FontWeight.w800),
                ),
              ),
              Text(
                _money(amount),
                style: const TextStyle(fontWeight: FontWeight.w900),
              ),
            ],
          ),
          const SizedBox(height: 8),
          Text(
            '${service['originAddress'] ?? 'Origem'} → ${service['destAddress'] ?? 'Destino não informado'}',
            maxLines: 2,
            overflow: TextOverflow.ellipsis,
            style: const TextStyle(fontSize: 13),
          ),
          const SizedBox(height: 12),
          Row(
            children: [
              Expanded(
                child: SizedBox(
                  height: 48,
                  child: OutlinedButton(
                    onPressed: _busy
                        ? null
                        : () => _action(() async {
                            await _api.request(
                              'POST',
                              '/services/offers/$offerId/decline',
                            );
                          }),
                    child: const Text('Recusar'),
                  ),
                ),
              ),
              const SizedBox(width: 10),
              Expanded(
                child: SizedBox(
                  height: 48,
                  child: FilledButton.icon(
                    onPressed: _busy
                        ? null
                        : () => _action(() async {
                            await _api.request(
                              'POST',
                              '/services/offers/$offerId/accept-provider',
                            );
                          }),
                    icon: const Icon(Icons.check_rounded),
                    label: const Text('Aceitar'),
                  ),
                ),
              ),
            ],
          ),
        ],
      ),
    );
  }

  Widget _earningsSummaryCard() {
    final block = _blockOfType('earnings_summary');
    final showTrips = block?.flagOr('showTrips') ?? true;
    final showAverage = block?.flagOr('showAverage') ?? true;
    final received = num.tryParse('${_earnings['received']}') ?? 0;
    final pending = num.tryParse('${_earnings['pending']}') ?? 0;
    final trips = num.tryParse('${_earnings['completedTrips']}') ?? 0;
    final average = trips > 0 ? received / trips : 0.0;

    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
      decoration: BoxDecoration(
        color: Colors.white.withValues(alpha: 0.95),
        borderRadius: BorderRadius.circular(20),
        border: Border.all(color: BrandColors.primary.withValues(alpha: 0.15)),
        boxShadow: const [
          BoxShadow(
            color: Colors.black12,
            blurRadius: 10,
            offset: Offset(0, 4),
          ),
        ],
      ),
      child: Row(
        children: [
          Icon(
            Icons.payments_rounded,
            color: block?.colorOr(BrandColors.primary),
            size: 26,
          ),
          const SizedBox(width: 12),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              mainAxisSize: MainAxisSize.min,
              children: [
                Text(
                  block?.title ?? 'Ganhos de hoje',
                  style: const TextStyle(
                    fontSize: 11,
                    fontWeight: FontWeight.w700,
                    color: BrandColors.muted,
                  ),
                ),
                Text(
                  _money(received),
                  style: const TextStyle(
                    fontSize: 18,
                    fontWeight: FontWeight.w900,
                    color: BrandColors.ink,
                  ),
                ),
                Text(
                  showTrips
                      ? 'A confirmar ${_money(pending)} · ${trips.toInt()} viagem(ns)'
                      : 'A confirmar ${_money(pending)}',
                  style: const TextStyle(
                    fontSize: 11,
                    color: BrandColors.muted,
                  ),
                ),
                if (showAverage && trips > 0)
                  Text(
                    'Média por viagem: ${_money(average)}',
                    style: const TextStyle(
                      fontSize: 11,
                      color: BrandColors.muted,
                    ),
                  ),
              ],
            ),
          ),
          IconButton(
            tooltip: 'Ver carteira',
            onPressed: () => context.go('/provider/wallet'),
            icon: const Icon(Icons.chevron_right),
          ),
        ],
      ),
    );
  }

  Widget _showOfferModalOverlay(Map<String, dynamic> offer) {
    // Server-Driven UI: proporções e visibilidade do modal vêm do bloco
    // `offer_modal`. Sem bloco (ou chave ausente) vale o layout atual.
    final modal = _blockOfType('offer_modal');
    int modalInt(String key, int fallback) {
      final value = modal?.props[key];
      if (value is num && value.toInt() == value) return value.toInt();
      if (value is String) return int.tryParse(value) ?? fallback;
      return fallback;
    }

    // Fallback 6:6 (card e mapa em partes iguais) quando o bloco não vem do
    // servidor ou chega sem uma das chaves.
    final mapFlex = modalInt('mapFlex', 6).clamp(1, 12);
    final cardFlex = modalInt('cardFlex', 6).clamp(1, 12);
    final cardAtTop = modal?.props['cardAtTop'] == true;
    final declineWidth = modalInt(
      'declineWidth',
      110,
    ).clamp(60, 200).toDouble();
    final buttonHeight = modalInt('buttonHeight', 54).clamp(40, 80).toDouble();
    final showFareCard = modal?.props['showFareCard'] != false;
    final showFinancialSummary = modal?.props['showFinancialSummary'] != false;

    final trip = Map<String, dynamic>.from(offer['service'] as Map);
    // Valor da corrida: oferta (despacho) > finalAmount/baseFare/suggestedPrice do
    // serviço > cálculo local (haversine + mesma tarifa do backend). Corridas
    // antigas criadas antes do cálculo no servidor podem vir com preço 0.
    double numValue(dynamic v) {
      if (v is num) return v.toDouble();
      if (v is String) {
        return double.tryParse(v.trim().replaceAll(',', '.')) ?? 0;
      }
      return 0;
    }

    double fallbackFare() {
      final oLat = numValue(trip['originLat']);
      final oLng = numValue(trip['originLng']);
      final dLat = numValue(trip['destLat']);
      final dLng = numValue(trip['destLng']);
      if (oLat == 0 || oLng == 0 || dLat == 0 || dLng == 0) return 0;
      const earthKm = 6371.0;
      const rad = 3.141592653589793 / 180;
      final dLa = (dLat - oLat) * rad;
      final dLo = (dLng - oLng) * rad;
      final a =
          math.sin(dLa / 2) * math.sin(dLa / 2) +
          math.cos(oLat * rad) *
              math.cos(dLat * rad) *
              math.sin(dLo / 2) *
              math.sin(dLo / 2);
      final km = 2 * earthKm * math.asin(math.sqrt(a));
      final cat = (trip['category'] ?? '').toString().toLowerCase();
      final mult = cat == 'moto' ? 0.85 : 1.0;
      return math.max(8.0, (5.5 + km * 1.65) * mult);
    }

    var grossPrice = numValue(offer['price']);
    for (final key in [
      'finalAmount',
      'totalAmount',
      'baseFare',
      'suggestedPrice',
    ]) {
      if (grossPrice > 0) break;
      final fromTrip = numValue(trip[key]);
      if (fromTrip > 0) grossPrice = fromTrip;
    }
    if (grossPrice <= 0) grossPrice = fallbackFare();
    final platformFee = grossPrice * 0.025;
    final netEarnings = grossPrice - platformFee;

    final originLat = (trip['originLat'] as num).toDouble();
    final originLng = (trip['originLng'] as num).toDouble();
    final destLat = trip['destLat'] != null
        ? (trip['destLat'] as num).toDouble()
        : null;
    final destLng = trip['destLng'] != null
        ? (trip['destLng'] as num).toDouble()
        : null;
    final originPoint = LatLng(originLat, originLng);
    final destPoint = destLat != null && destLng != null
        ? LatLng(destLat, destLng)
        : null;

    final distanceToPassengerKm = _position != null
        ? _haversineDistance(
            _position!.latitude,
            _position!.longitude,
            originLat,
            originLng,
          )
        : null;

    final tripDistanceKm = (destLat != null && destLng != null)
        ? _haversineDistance(originLat, originLng, destLat, destLng)
        : null;

    final totalDeslocamentoKm =
        (distanceToPassengerKm ?? 0) + (tripDistanceKm ?? 0);

    final vehicleType =
        (_profile?['vehicleType'] as String?)?.toLowerCase() ?? 'carro';
    final kmPerLiter = vehicleType.contains('moto') ? 35.0 : 12.0;
    final gasPricePerLiter = 5.80;
    final fuelCostEstimate = totalDeslocamentoKm > 0
        ? (totalDeslocamentoKm / kmPerLiter) * gasPricePerLiter
        : 0.0;

    final pricePerKm = (tripDistanceKm != null && tripDistanceKm > 0)
        ? (grossPrice / tripDistanceKm)
        : null;

    // Mapa da oferta: rota até o passageiro (preto) e da viagem (verde).
    final offerMap = OsmMap(
      controller: _mapController,
      initialCenter: originPoint,
      initialZoom: 14,
      myLocationEnabled: false,
      myLocation: _position,
      extraPolylines: [
        if (_offerRouteToPassenger.isNotEmpty)
          Polyline(
            points: _offerRouteToPassenger,
            color: Colors.black,
            strokeWidth: 5.5,
          ),
        if (_offerRouteTrip.isNotEmpty)
          Polyline(
            points: _offerRouteTrip,
            color: Colors.green,
            strokeWidth: 5,
          ),
      ],
      markers: [
        if (_position != null) _ownVehicleMarker(_position!),
        osmPin(
          point: originPoint,
          icon: Icons.person_pin_circle,
          color: Colors.blue,
        ),
        if (destPoint != null)
          osmPin(point: destPoint, icon: Icons.flag, color: Colors.red),
      ],
    );

    // Painel Detalhado de Valores e Métrica
    final offerCard = Expanded(
      flex: cardFlex,
      child: Column(
        children: [
          Expanded(
            child: SingleChildScrollView(
              padding: const EdgeInsets.fromLTRB(16, 12, 16, 8),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  // Valor da corrida em destaque no topo do modal
                  if (showFareCard)
                    Container(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 12,
                        vertical: 10,
                      ),
                      decoration: BoxDecoration(
                        color: BrandColors.primary,
                        borderRadius: BorderRadius.circular(16),
                      ),
                      child: Row(
                        mainAxisAlignment: MainAxisAlignment.spaceBetween,
                        children: [
                          const Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text(
                                'VALOR DA CORRIDA',
                                style: TextStyle(
                                  fontSize: 11,
                                  fontWeight: FontWeight.w800,
                                  letterSpacing: 1.1,
                                  color: Colors.white70,
                                ),
                              ),
                              Text(
                                'Total pago pelo passageiro',
                                style: TextStyle(
                                  fontSize: 11,
                                  color: Colors.white70,
                                ),
                              ),
                            ],
                          ),
                          Text(
                            _money(grossPrice),
                            style: const TextStyle(
                              fontSize: 26,
                              fontWeight: FontWeight.w900,
                              color: Colors.white,
                            ),
                          ),
                        ],
                      ),
                    ),
                  const SizedBox(height: 10),
                  // Resumo Financeiro
                  if (showFinancialSummary)
                    Container(
                      padding: const EdgeInsets.all(12),
                      decoration: BoxDecoration(
                        color: Colors.green.shade50,
                        borderRadius: BorderRadius.circular(16),
                        border: Border.all(color: Colors.green.shade200),
                      ),
                      child: Row(
                        mainAxisAlignment: MainAxisAlignment.spaceBetween,
                        children: [
                          Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              const Text(
                                'Ganhos Líquidos',
                                style: TextStyle(
                                  fontSize: 12,
                                  color: Colors.grey,
                                ),
                              ),
                              Text(
                                _money(netEarnings),
                                style: const TextStyle(
                                  fontSize: 22,
                                  fontWeight: FontWeight.bold,
                                  color: Colors.green,
                                ),
                              ),
                            ],
                          ),
                          Column(
                            crossAxisAlignment: CrossAxisAlignment.end,
                            children: [
                              Text(
                                'Total cliente: ${_money(grossPrice)}',
                                style: const TextStyle(
                                  fontSize: 12,
                                  fontWeight: FontWeight.w600,
                                ),
                              ),
                              Text(
                                'Taxa app: -${_money(platformFee)}',
                                style: const TextStyle(
                                  fontSize: 11,
                                  color: Colors.redAccent,
                                ),
                              ),
                            ],
                          ),
                        ],
                      ),
                    ),
                  const SizedBox(height: 10),

                  // Chips de Distâncias (Busca + Percurso Total + Deslocamento Total)
                  Row(
                    children: [
                      if (distanceToPassengerKm != null)
                        Expanded(
                          child: _metricChip(
                            icon: Icons.navigation,
                            label: 'Busca passageiro',
                            value:
                                '${distanceToPassengerKm.toStringAsFixed(1)} km',
                          ),
                        ),
                      if (tripDistanceKm != null) ...[
                        const SizedBox(width: 8),
                        Expanded(
                          child: _metricChip(
                            icon: Icons.route,
                            label: 'Percurso viagem',
                            value: '${tripDistanceKm.toStringAsFixed(1)} km',
                          ),
                        ),
                      ],
                    ],
                  ),
                  const SizedBox(height: 8),

                  // Preço real por km e Custo estimado de combustível em par
                  Row(
                    children: [
                      if (pricePerKm != null)
                        Expanded(
                          child: _metricChip(
                            icon: Icons.attach_money,
                            label: 'Preço real por km',
                            value: 'R\$ ${pricePerKm.toStringAsFixed(2)}/km',
                          ),
                        ),
                      const SizedBox(width: 8),
                      Expanded(
                        child: _metricChip(
                          icon: Icons.local_gas_station,
                          label: 'Est. Combustível',
                          value: fuelCostEstimate > 0
                              ? _money(fuelCostEstimate)
                              : 'R\$ 0,00',
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 12),

                  // Origem e Destino
                  Text(
                    '📍 Origem: ${trip['originAddress']}',
                    style: const TextStyle(
                      fontSize: 13,
                      fontWeight: FontWeight.w600,
                    ),
                    maxLines: 2,
                    overflow: TextOverflow.ellipsis,
                  ),
                  const SizedBox(height: 4),
                  Text(
                    '🏁 Destino: ${trip['destAddress'] ?? 'Não informado'}',
                    style: const TextStyle(
                      fontSize: 13,
                      fontWeight: FontWeight.w600,
                    ),
                    maxLines: 2,
                    overflow: TextOverflow.ellipsis,
                  ),
                  const SizedBox(height: 16),
                ],
              ),
            ),
          ),
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 4, 16, 12),
            child: Row(
              children: [
                SizedBox(
                  width: declineWidth,
                  height: buttonHeight,
                  child: OutlinedButton(
                    onPressed: _busy
                        ? null
                        : () => _action(() async {
                            await _api.request(
                              'POST',
                              '/services/offers/${offer['offerId']}/decline',
                            );
                          }),
                    style: OutlinedButton.styleFrom(
                      padding: const EdgeInsets.symmetric(horizontal: 4),
                      foregroundColor: Colors.red.shade700,
                      side: BorderSide(color: Colors.red.shade200),
                      shape: RoundedRectangleBorder(
                        borderRadius: BorderRadius.circular(16),
                      ),
                    ),
                    child: const FittedBox(
                      fit: BoxFit.scaleDown,
                      child: Text(
                        'Recusar',
                        style: TextStyle(
                          fontWeight: FontWeight.bold,
                          fontSize: 15,
                        ),
                      ),
                    ),
                  ),
                ),
                const SizedBox(width: 12),
                Expanded(
                  child: SizedBox(
                    height: buttonHeight,
                    child: FilledButton.icon(
                      onPressed: _busy
                          ? null
                          : () => _action(() async {
                              await _api.request(
                                'POST',
                                '/services/offers/${offer['offerId']}/accept-provider',
                              );
                            }),
                      icon: const Icon(Icons.check_circle_outline, size: 22),
                      label: const FittedBox(
                        fit: BoxFit.scaleDown,
                        child: Text(
                          'ACEITAR VIAGEM',
                          style: TextStyle(
                            fontSize: 15,
                            fontWeight: FontWeight.w900,
                          ),
                        ),
                      ),
                      style: FilledButton.styleFrom(
                        backgroundColor: BrandColors.success,
                        foregroundColor: Colors.white,
                        shape: RoundedRectangleBorder(
                          borderRadius: BorderRadius.circular(16),
                        ),
                        elevation: 4,
                      ),
                    ),
                  ),
                ),
              ],
            ),
          ),
        ],
      ),
    );

    // `cardAtTop` inverte a ordem: card em cima, mapa embaixo.
    return Container(
      color: Theme.of(context).scaffoldBackgroundColor,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          if (cardAtTop) ...[
            offerCard,
            Expanded(flex: mapFlex, child: offerMap),
          ] else ...[
            Expanded(flex: mapFlex, child: offerMap),
            offerCard,
          ],
        ],
      ),
    );
  }

  List<Marker> _tripMarkers(Map<String, dynamic> trip) => [
    osmPin(
      point: LatLng(
        (trip['originLat'] as num).toDouble(),
        (trip['originLng'] as num).toDouble(),
      ),
      icon: Icons.person_pin_circle,
      color: const Color(0xFF8F00FF),
    ),
    if (trip['destLat'] != null && trip['destLng'] != null)
      osmPin(
        point: LatLng(
          (trip['destLat'] as num).toDouble(),
          (trip['destLng'] as num).toDouble(),
        ),
        icon: Icons.location_on,
        color: Colors.red,
      ),
  ];

  Widget _activeTripBottomCard(Map<String, dynamic> trip) {
    final status = trip['status'] as String? ?? '';
    final toPickup = status == 'ACCEPTED' || status == 'MISSED_PICKUP';
    final targetLat = (toPickup ? trip['originLat'] : trip['destLat']) as num?;
    final targetLng = (toPickup ? trip['originLng'] : trip['destLng']) as num?;
    final nextStatus = toPickup ? 'ARRIVED' : 'COMPLETED';

    return Padding(
      padding: const EdgeInsets.only(bottom: 12),
      child: Row(
        children: [
          if (kDebugMode &&
              status != 'ARRIVED' &&
              targetLat != null &&
              targetLng != null) ...[
            Expanded(
              child: OutlinedButton.icon(
                onPressed: _busy || _simulatingGps
                    ? null
                    : () => _startGpsSimulation(
                        targetLat.toDouble(),
                        targetLng.toDouble(),
                        trip['id'] as String,
                        nextStatus,
                      ),
                icon: Icon(
                  _simulatingGps
                      ? Icons.directions_run_rounded
                      : Icons.navigation_rounded,
                ),
                label: Text(_simulatingGps ? 'Simulando...' : 'Simular'),
                style: OutlinedButton.styleFrom(
                  backgroundColor: Colors.white.withValues(alpha: 0.96),
                  foregroundColor: Colors.blue.shade800,
                  side: BorderSide(color: Colors.blue.shade300),
                ),
              ),
            ),
            const SizedBox(width: 8),
          ],
          Expanded(
            child: OutlinedButton.icon(
              onPressed: _busy ? null : () => _showDriverCancelDialog(trip),
              icon: const Icon(Icons.cancel_outlined),
              label: const Text('Cancelar'),
              style: OutlinedButton.styleFrom(
                backgroundColor: Colors.white.withValues(alpha: 0.96),
                foregroundColor: Colors.red.shade700,
                side: BorderSide(color: Colors.red.shade300),
              ),
            ),
          ),
        ],
      ),
    );
  }

  Widget _tripCard(Map<String, dynamic> offer) {
    final trip = Map<String, dynamic>.from(offer['service'] as Map);
    final status = trip['status'];
    if (const [
      'ACCEPTED',
      'MISSED_PICKUP',
      'ARRIVED',
      'IN_PROGRESS',
    ].contains(status)) {
      return _activeTripBottomCard(trip);
    }
    final toPickup = status == 'ACCEPTED' || status == 'MISSED_PICKUP';
    final pending = offer['status'] == 'PENDING';
    final next = switch (status) {
      'ACCEPTED' => 'ARRIVED',
      'MISSED_PICKUP' => 'ARRIVED',
      'ARRIVED' => 'IN_PROGRESS',
      'IN_PROGRESS' => 'COMPLETED',
      _ => null,
    };
    final label = switch (status) {
      'ACCEPTED' => 'Cheguei na origem',
      'MISSED_PICKUP' => 'Voltei ao ponto de embarque',
      'ARRIVED' => 'Iniciar viagem',
      'IN_PROGRESS' => 'Finalizar viagem',
      _ => '',
    };

    // Cálculos detalhados Uber/99
    final grossPrice = (num.tryParse('${offer['price']}') ?? 0).toDouble();
    final platformFee = grossPrice * 0.025; // 2.5% da plataforma
    final netEarnings = grossPrice - platformFee;

    // Distâncias
    final originLat = (trip['originLat'] as num).toDouble();
    final originLng = (trip['originLng'] as num).toDouble();
    final destLat = trip['destLat'] != null
        ? (trip['destLat'] as num).toDouble()
        : null;
    final destLng = trip['destLng'] != null
        ? (trip['destLng'] as num).toDouble()
        : null;

    final distanceToPassengerKm = _position != null
        ? _haversineDistance(
            _position!.latitude,
            _position!.longitude,
            originLat,
            originLng,
          )
        : null;

    final tripDistanceKm = (destLat != null && destLng != null)
        ? _haversineDistance(originLat, originLng, destLat, destLng)
        : null;

    final pricePerKm = (tripDistanceKm != null && tripDistanceKm > 0)
        ? (grossPrice / tripDistanceKm)
        : null;

    final estimatedDurationMin = (tripDistanceKm != null)
        ? (tripDistanceKm / 30.0) * 60.0
        : null;
    final pickupReady =
        distanceToPassengerKm != null &&
        distanceToPassengerKm <= _pickupArrivalRadiusKm;
    final canAdvance = !toPickup || pickupReady;

    return Padding(
      padding: const EdgeInsets.only(bottom: 16),
      child: SoftCard(
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Row(
              mainAxisAlignment: MainAxisAlignment.spaceBetween,
              children: [
                Text(
                  pending ? 'Nova solicitação' : _status(status),
                  style: Theme.of(
                    context,
                  ).textTheme.titleLarge?.copyWith(fontWeight: FontWeight.bold),
                ),
                Flexible(
                  child: Container(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 10,
                      vertical: 4,
                    ),
                    decoration: BoxDecoration(
                      color: Colors.green.shade100,
                      borderRadius: BorderRadius.circular(12),
                    ),
                    child: Text(
                      'Seu ganho: ${_money(netEarnings)}',
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                        color: Colors.green.shade900,
                        fontWeight: FontWeight.bold,
                        fontSize: 13,
                      ),
                    ),
                  ),
                ),
              ],
            ),
            const SizedBox(height: 12),
            // Resumo financeiro transparente estilo Uber/99
            Container(
              padding: const EdgeInsets.all(12),
              decoration: BoxDecoration(
                color: Theme.of(
                  context,
                ).colorScheme.surfaceContainerHighest.withValues(alpha: 0.5),
                borderRadius: BorderRadius.circular(16),
              ),
              child: Column(
                children: [
                  Row(
                    mainAxisAlignment: MainAxisAlignment.spaceBetween,
                    children: [
                      const Text(
                        'Valor total pago pelo cliente:',
                        style: TextStyle(fontSize: 13),
                      ),
                      Text(
                        _money(grossPrice),
                        style: const TextStyle(
                          fontWeight: FontWeight.bold,
                          fontSize: 15,
                        ),
                      ),
                    ],
                  ),
                  const Divider(height: 12),
                  Row(
                    mainAxisAlignment: MainAxisAlignment.spaceBetween,
                    children: [
                      const Text(
                        'Taxa da plataforma (2,5%):',
                        style: TextStyle(fontSize: 12, color: Colors.grey),
                      ),
                      Text(
                        '- ${_money(platformFee)}',
                        style: const TextStyle(
                          color: Colors.redAccent,
                          fontSize: 13,
                          fontWeight: FontWeight.w600,
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 4),
                  Row(
                    mainAxisAlignment: MainAxisAlignment.spaceBetween,
                    children: [
                      const Text(
                        'Lucro líquido para você:',
                        style: TextStyle(
                          fontSize: 13,
                          fontWeight: FontWeight.bold,
                        ),
                      ),
                      Text(
                        _money(netEarnings),
                        style: const TextStyle(
                          color: Colors.green,
                          fontWeight: FontWeight.bold,
                          fontSize: 16,
                        ),
                      ),
                    ],
                  ),
                ],
              ),
            ),
            const SizedBox(height: 14),

            // Métricas de Rota e Distância
            Row(
              children: [
                if (distanceToPassengerKm != null)
                  Expanded(
                    child: _metricChip(
                      icon: Icons.navigation_outlined,
                      label: 'Até o passageiro',
                      value: '${distanceToPassengerKm.toStringAsFixed(1)} km',
                    ),
                  ),
                if (tripDistanceKm != null) ...[
                  const SizedBox(width: 8),
                  Expanded(
                    child: _metricChip(
                      icon: Icons.route,
                      label: 'Percurso total',
                      value: '${tripDistanceKm.toStringAsFixed(1)} km',
                    ),
                  ),
                ],
              ],
            ),
            if (pricePerKm != null || estimatedDurationMin != null) ...[
              const SizedBox(height: 8),
              Row(
                children: [
                  if (pricePerKm != null)
                    Expanded(
                      child: _metricChip(
                        icon: Icons.attach_money,
                        label: 'Preço real por km',
                        value: 'R\$ ${pricePerKm.toStringAsFixed(2)}/km',
                      ),
                    ),
                  if (estimatedDurationMin != null) ...[
                    const SizedBox(width: 8),
                    Expanded(
                      child: _metricChip(
                        icon: Icons.access_time,
                        label: 'Tempo estimado',
                        value: '~${estimatedDurationMin.ceil()} min',
                      ),
                    ),
                  ],
                ],
              ),
            ],
            const SizedBox(height: 14),

            // Origem e Destino
            Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                const Icon(Icons.circle, color: Colors.green, size: 14),
                const SizedBox(width: 8),
                Expanded(
                  child: Text(
                    'Origem: ${trip['originAddress']}',
                    style: const TextStyle(
                      fontSize: 13,
                      fontWeight: FontWeight.w500,
                    ),
                  ),
                ),
              ],
            ),
            const SizedBox(height: 8),
            Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                const Icon(Icons.location_on, color: Colors.red, size: 16),
                const SizedBox(width: 8),
                Expanded(
                  child: Text(
                    'Destino: ${trip['destAddress'] ?? 'Não informado'}',
                    style: const TextStyle(
                      fontSize: 13,
                      fontWeight: FontWeight.w500,
                    ),
                  ),
                ),
              ],
            ),
            const SizedBox(height: 16),

            if (status == 'ARRIVED') ...[
              _waitingDriverPanel(trip),
              const SizedBox(height: 14),
            ],

            if (trip['client'] is Map) ...[
              _passengerPanel(Map<String, dynamic>.from(trip['client'] as Map)),
              const SizedBox(height: 14),
            ],

            if (pending)
              FilledButton(
                onPressed: _busy
                    ? null
                    : () => _action(() async {
                        await _api.request(
                          'POST',
                          '/services/offers/${offer['offerId']}/accept-provider',
                        );
                      }),
                child: const Text('Aceitar viagem'),
              ),
            if (next != null) ...[
              if (status == 'ACCEPTED' && _passedPickupOrigin) ...[
                OutlinedButton.icon(
                  onPressed: _busy
                      ? null
                      : () => _action(() async {
                          await _api.request(
                            'POST',
                            '/services/${trip['id']}/status',
                            {'status': 'MISSED_PICKUP'},
                          );
                        }),
                  icon: const Icon(Icons.wrong_location_outlined),
                  label: const Text('Passei do ponto'),
                  style: OutlinedButton.styleFrom(
                    minimumSize: const Size.fromHeight(46),
                    foregroundColor: Colors.red,
                    side: const BorderSide(color: Colors.redAccent),
                  ),
                ),
                const SizedBox(height: 8),
              ],
              if (toPickup && !pickupReady)
                Padding(
                  padding: const EdgeInsets.only(bottom: 8),
                  child: Text(
                    distanceToPassengerKm == null
                        ? 'Aguardando localização GPS para confirmar a chegada.'
                        : 'A confirmação de chegada aparece quando você estiver a até 80 m da origem.',
                    textAlign: TextAlign.center,
                    style: const TextStyle(fontSize: 12, color: Colors.black54),
                  ),
                ),
              if (kDebugMode && status != 'ARRIVED')
                OutlinedButton.icon(
                  onPressed: _simulatingGps
                      ? null
                      : () {
                          final toPassenger = toPickup;
                          _startGpsSimulation(
                            toPassenger ? originLat : (destLat ?? originLat),
                            toPassenger ? originLng : (destLng ?? originLng),
                            trip['id'] as String,
                            next,
                          );
                        },
                  icon: Icon(
                    _simulatingGps
                        ? Icons.directions_run_rounded
                        : Icons.navigation_rounded,
                  ),
                  label: Text(
                    _simulatingGps
                        ? 'Simulando movimento GPS...'
                        : status == 'ACCEPTED'
                        ? 'Simular até o passageiro'
                        : 'Simular até o destino',
                  ),
                  style: OutlinedButton.styleFrom(
                    minimumSize: const Size.fromHeight(46),
                    foregroundColor: Colors.blue.shade800,
                    side: BorderSide(color: Colors.blue.shade300),
                  ),
                ),
              const SizedBox(height: 8),
              if (canAdvance)
                FilledButton(
                  onPressed: _busy
                      ? null
                      : () async {
                          final pin = status == 'ARRIVED'
                              ? await _requestStartPin()
                              : null;
                          if (!mounted ||
                              (status == 'ARRIVED' && pin == null)) {
                            return;
                          }
                          await _action(() async {
                            final payload = <String, dynamic>{'status': next};
                            if (pin != null) {
                              payload['pin'] = pin;
                            }
                            await _api.request(
                              'POST',
                              '/services/${trip['id']}/status',
                              payload,
                            );
                          });
                        },
                  child: Text(label),
                ),
              if ([
                'ACCEPTED',
                'MISSED_PICKUP',
                'ARRIVED',
                'IN_PROGRESS',
              ].contains(status)) ...[
                const SizedBox(height: 8),
                OutlinedButton.icon(
                  onPressed: _busy ? null : () => _showDriverCancelDialog(trip),
                  icon: const Icon(Icons.cancel_outlined),
                  label: const Text('Cancelar viagem'),
                  style: OutlinedButton.styleFrom(
                    minimumSize: const Size.fromHeight(46),
                    foregroundColor: Colors.red.shade700,
                    side: BorderSide(color: Colors.red.shade300),
                  ),
                ),
              ],
            ],
            if (status == 'COMPLETED' && trip['paymentStatus'] != 'PAID')
              FilledButton(
                onPressed: _busy
                    ? null
                    : () async {
                        final yes = await showDialog<bool>(
                          context: context,
                          builder: (ctx) => AlertDialog(
                            title: const Text('Recebeu o pagamento?'),
                            content: Text(
                              'Confirme apenas após receber ${_money(offer['price'])} em dinheiro.',
                            ),
                            actions: [
                              TextButton(
                                onPressed: () => Navigator.pop(ctx, false),
                                child: const Text('Ainda não'),
                              ),
                              FilledButton(
                                onPressed: () => Navigator.pop(ctx, true),
                                child: const Text('Recebi'),
                              ),
                            ],
                          ),
                        );
                        if (yes == true && mounted) {
                          await _action(() async {
                            await _api.request(
                              'POST',
                              '/services/${trip['id']}/payment',
                              {'method': 'CASH'},
                            );
                          });
                        }
                      },
                child: const Text('Confirmar dinheiro recebido'),
              ),
          ],
        ),
      ),
    );
  }

  Future<void> _showDriverCancelDialog(Map<String, dynamic> trip) async {
    final tripId = trip['id'] as String;
    String selectedReason = 'Problema mecânico / Pneu furado';
    final customCtrl = TextEditingController();

    final result = await showDialog<String>(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (context, setDialogState) => AlertDialog(
          title: const Row(
            children: [
              Icon(Icons.warning_amber_rounded, color: Colors.redAccent),
              SizedBox(width: 8),
              Text('Cancelar Viagem'),
            ],
          ),
          content: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              const Text(
                'Selecione o motivo do cancelamento:',
                style: TextStyle(fontWeight: FontWeight.w600, fontSize: 13),
              ),
              const SizedBox(height: 10),
              DropdownButtonFormField<String>(
                initialValue: selectedReason,
                isExpanded: true,
                decoration: const InputDecoration(
                  border: OutlineInputBorder(),
                  contentPadding: EdgeInsets.symmetric(
                    horizontal: 12,
                    vertical: 8,
                  ),
                ),
                items: const [
                  DropdownMenuItem(
                    value: 'Problema mecânico / Pneu furado',
                    child: Text('Problema mecânico / Pneu furado'),
                  ),
                  DropdownMenuItem(
                    value: 'Passageiro ausente / Não localizado',
                    child: Text('Passageiro ausente / Não localizado'),
                  ),
                  DropdownMenuItem(
                    value: 'Trânsito intenso / Impossibilitado',
                    child: Text('Trânsito intenso / Impossibilitado'),
                  ),
                  DropdownMenuItem(
                    value: 'Emergência pessoal',
                    child: Text('Emergência pessoal'),
                  ),
                  DropdownMenuItem(
                    value: 'Outro motivo',
                    child: Text('Outro motivo'),
                  ),
                ],
                onChanged: (val) {
                  if (val != null) setDialogState(() => selectedReason = val);
                },
              ),
              if (selectedReason == 'Outro motivo') ...[
                const SizedBox(height: 10),
                TextField(
                  controller: customCtrl,
                  decoration: const InputDecoration(
                    labelText: 'Descreva o motivo',
                    border: OutlineInputBorder(),
                  ),
                  maxLength: 300,
                ),
              ],
            ],
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(ctx),
              child: const Text('Voltar'),
            ),
            FilledButton(
              style: FilledButton.styleFrom(backgroundColor: Colors.red),
              onPressed: () {
                final finalReason = selectedReason == 'Outro motivo'
                    ? (customCtrl.text.trim().isNotEmpty
                          ? customCtrl.text.trim()
                          : 'Outro motivo')
                    : selectedReason;
                Navigator.pop(ctx, finalReason);
              },
              child: const Text('Confirmar Cancelamento'),
            ),
          ],
        ),
      ),
    );

    if (result == null || !mounted) return;
    await _action(() async {
      await _api.request('POST', '/services/$tripId/status', {
        'status': 'CANCELLED',
        'reason': result,
      });
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(
            content: Text('Viagem cancelada com sucesso.'),
            backgroundColor: Colors.orange,
          ),
        );
        _refresh();
      }
    });
  }

  Widget _passengerPanel(Map<String, dynamic> passenger) {
    final name = passenger['name'] as String? ?? 'Passageiro';
    final avatarUrl = passenger['avatarUrl'] as String?;
    return Container(
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(
        color: const Color(0xFFF7F9FD),
        borderRadius: BorderRadius.circular(16),
        border: Border.all(color: const Color(0xFFDCE5F4)),
      ),
      child: Row(
        children: [
          CircleAvatar(
            radius: 24,
            backgroundImage: avatarUrl?.isNotEmpty == true
                ? NetworkImage(avatarUrl!)
                : null,
            child: avatarUrl?.isNotEmpty == true
                ? null
                : const Icon(Icons.person_rounded),
          ),
          const SizedBox(width: 12),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                const Text(
                  'Passageiro',
                  style: TextStyle(fontSize: 11, color: BrandColors.muted),
                ),
                Text(
                  name,
                  style: const TextStyle(
                    fontWeight: FontWeight.w900,
                    fontSize: 16,
                  ),
                ),
                const Text(
                  'Confirme o PIN antes de iniciar',
                  style: TextStyle(fontSize: 12, color: BrandColors.muted),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }

  Widget _waitingDriverPanel(Map<String, dynamic> trip) {
    final startedAt = DateTime.tryParse('${trip['waitingStartedAt'] ?? ''}');
    final freeUntil = DateTime.tryParse('${trip['waitingFreeUntil'] ?? ''}');
    final elapsed = startedAt == null
        ? Duration.zero
        : DateTime.now().difference(startedAt);
    final freeRemaining = freeUntil == null
        ? Duration.zero
        : freeUntil.difference(DateTime.now());
    final waitingText =
        '${elapsed.inMinutes.toString().padLeft(2, '0')}:${(elapsed.inSeconds % 60).toString().padLeft(2, '0')}';
    final freeText = freeRemaining.isNegative
        ? 'Tempo grátis encerrado'
        : 'Grátis por mais ${freeRemaining.inMinutes}:${(freeRemaining.inSeconds % 60).toString().padLeft(2, '0')}';
    return Container(
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(
        color: freeRemaining.isNegative
            ? const Color(0xFFFFF0F0)
            : const Color(0xFFEAF7F0),
        borderRadius: BorderRadius.circular(16),
      ),
      child: Row(
        children: [
          const Icon(Icons.timer_outlined, color: BrandColors.primary),
          const SizedBox(width: 10),
          Expanded(
            child: Text(
              'Motorista chegou — aguardando passageiro embarcar\n$freeText',
              style: const TextStyle(fontWeight: FontWeight.w700),
            ),
          ),
          Text(
            waitingText,
            style: const TextStyle(fontSize: 20, fontWeight: FontWeight.w900),
          ),
        ],
      ),
    );
  }

  Widget _metricChip({
    required IconData icon,
    required String label,
    required String value,
  }) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
      decoration: BoxDecoration(
        color: BrandColors.surfaceLow,
        borderRadius: BorderRadius.circular(12),
      ),
      child: Row(
        children: [
          Icon(icon, size: 16, color: BrandColors.primary),
          const SizedBox(width: 6),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  label,
                  style: const TextStyle(
                    fontSize: 10,
                    color: BrandColors.muted,
                  ),
                ),
                Text(
                  value,
                  style: const TextStyle(
                    fontSize: 12,
                    fontWeight: FontWeight.bold,
                    color: BrandColors.ink,
                  ),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }

  List<Widget> _wallet() => [
    SoftCard(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          const Text('Recebido em dinheiro'),
          Text(
            _money(_earnings['received']),
            style: Theme.of(context).textTheme.headlineLarge,
          ),
          const SizedBox(height: 16),
          Text('A confirmar: ${_money(_earnings['pending'])}'),
          Text('Viagens concluídas: ${_earnings['completedTrips'] ?? 0}'),
          const SizedBox(height: 12),
          const Text(
            'Total de todas as viagens. O pagamento é feito diretamente pelo passageiro em dinheiro.',
          ),
        ],
      ),
    ),
    const SizedBox(height: 16),
    OutlinedButton(
      onPressed: () => context.go('/provider/activity'),
      child: const Text('Ver viagens'),
    ),
  ];

  List<Widget> _activity() => [
    const Text(
      'Últimas 50 viagens',
      style: TextStyle(fontSize: 20, fontWeight: FontWeight.bold),
    ),
    const SizedBox(height: 12),
    if (_history.isEmpty) const Text('Você ainda não tem viagens.'),
    ..._history.map(
      (trip) => Card(
        child: ListTile(
          title: Text(_status(trip['status'])),
          subtitle: Text(
            '${trip['originAddress']} → ${trip['destAddress'] ?? 'Não informado'}\n${_date(trip['createdAt'])} • ${trip['paymentStatus'] == 'PAID' ? 'Pago' : 'Não recebido'}',
          ),
          trailing: Text(_money(trip['agreedPrice'])),
          onTap: () => showModalBottomSheet(
            context: context,
            isScrollControlled: true,
            builder: (ctx) => SafeArea(
              child: Padding(
                padding: const EdgeInsets.all(24),
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    Text(
                      _status(trip['status']),
                      style: Theme.of(ctx).textTheme.titleLarge,
                    ),
                    const SizedBox(height: 12),
                    Text('Origem: ${trip['originAddress']}'),
                    Text('Destino: ${trip['destAddress'] ?? 'Não informado'}'),
                    Text('Valor combinado: ${_money(trip['agreedPrice'])}'),
                    Text(
                      'Pagamento: ${trip['paymentStatus'] == 'PAID' ? 'Recebido' : 'Não recebido'}',
                    ),
                    if ([
                          'ACCEPTED',
                          'ARRIVED',
                          'IN_PROGRESS',
                          'COMPLETED',
                        ].contains(trip['status']) &&
                        trip['paymentStatus'] != 'PAID')
                      TextButton(
                        onPressed: () {
                          Navigator.pop(ctx);
                          context.go('/provider/home');
                        },
                        child: const Text('Abrir no radar'),
                      ),
                  ],
                ),
              ),
            ),
          ),
        ),
      ),
    ),
  ];

  String _date(dynamic raw) {
    final date = DateTime.tryParse('$raw')?.toLocal();
    return date == null
        ? ''
        : '${date.day.toString().padLeft(2, '0')}/${date.month.toString().padLeft(2, '0')}/${date.year}';
  }

  List<Widget> _settings() => [
    SoftCard(
      child: Material(
        color: Colors.transparent,
        child: Column(
          children: [
            ListTile(
              leading: const Icon(Icons.person_outline),
              title: const Text('Perfil e veículo'),
              subtitle: Text(
                [
                  _profile?['vehicleModel'],
                  _profile?['vehiclePlate'],
                ].whereType<String>().join(' • '),
              ),
              trailing: const Icon(Icons.chevron_right),
              onTap: () =>
                  context.push('/provider/profile').then((_) => _refresh()),
            ),
            ListTile(
              leading: const Icon(Icons.verified_user_outlined),
              title: const Text('Documentos e verificação'),
              trailing: const Icon(Icons.chevron_right),
              onTap: () => context.push('/provider/verification'),
            ),
            ListTile(
              leading: const Icon(Icons.logout),
              title: const Text('Sair da conta'),
              onTap: _busy
                  ? null
                  : () => _action(() async {
                      if (_available) {
                        await _api.request('PATCH', '/providers/availability', {
                          'available': false,
                        });
                      }
                      if (mounted) await context.read<AuthProvider>().logout();
                    }),
            ),
          ],
        ),
      ),
    ),
  ];

  double _haversineDistance(
    double lat1,
    double lng1,
    double lat2,
    double lng2,
  ) {
    const earthRadiusKm = 6371.0;
    final dLat = (lat2 - lat1) * math.pi / 180;
    final dLng = (lng2 - lng1) * math.pi / 180;
    final a =
        math.sin(dLat / 2) * math.sin(dLat / 2) +
        math.cos(lat1 * math.pi / 180) *
            math.cos(lat2 * math.pi / 180) *
            math.sin(dLng / 2) *
            math.sin(dLng / 2);
    return 2 * earthRadiusKm * math.asin(math.sqrt(a));
  }
}

/// Diálogo do PIN de embarque.
///
/// O controller pertence ao ciclo de vida deste widget: só é descartado em
/// [dispose], quando a árvore do diálogo já desmontou. Dispor o controller
/// logo após `showDialog` retornar (enquanto a rota ainda anima a saída)
/// derruba o app com `'_dependents.isEmpty': is not true`.
class _StartPinDialog extends StatefulWidget {
  const _StartPinDialog();

  @override
  State<_StartPinDialog> createState() => _StartPinDialogState();
}

class _StartPinDialogState extends State<_StartPinDialog> {
  final _controller = TextEditingController();

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => AlertDialog(
    backgroundColor: Colors.white,
    surfaceTintColor: Colors.white,
    title: const Text('PIN do embarque'),
    content: TextField(
      controller: _controller,
      autofocus: true,
      keyboardType: TextInputType.number,
      maxLength: 4,
      decoration: const InputDecoration(
        labelText: 'Digite o PIN informado pelo passageiro',
        hintText: '0000',
      ),
    ),
    actions: [
      TextButton(
        onPressed: () => Navigator.pop(context),
        child: const Text('Cancelar'),
      ),
      FilledButton(
        onPressed: () => Navigator.pop(context, _controller.text.trim()),
        child: const Text('Iniciar viagem'),
      ),
    ],
  );
}
```

## File: lib/screens/provider/provider_profile.dart
```dart
import 'package:flutter/material.dart';
import 'package:provider/provider.dart';
import '../../providers/auth_provider.dart';
import '../../services/provider_api.dart';
import '../../models/home_layout.dart';
import '../../widgets/block_renderer.dart';
import '../../widgets/account_deletion_button.dart';
import '../../widgets/screen_layout_body.dart';

class ProviderProfileScreen extends StatefulWidget {
  final ProviderApi? api;
  const ProviderProfileScreen({super.key, this.api});
  @override
  State<ProviderProfileScreen> createState() => _ProviderProfileScreenState();
}

class _ProviderProfileScreenState extends State<ProviderProfileScreen> {
  final _form = GlobalKey<FormState>();
  final _bio = TextEditingController();
  final _radius = TextEditingController();
  final _model = TextEditingController();
  final _color = TextEditingController();
  final _plate = TextEditingController();
  late final ProviderApi _api;
  String? _vehicle, _error;
  String _serverTitle = 'Perfil e veículo';
  bool _loading = true, _saving = false;

  @override
  void initState() {
    super.initState();
    final auth = context.read<AuthProvider>();
    _api = widget.api ?? ProviderApi(token: () => auth.token);
    _load();
  }

  /// Montadores dos blocos genéricos. Os valores (controladores, validação) são
  /// do app; o que o servidor manda é a apresentação.
  Map<String, BlockBuilder> get _builders => {
    'banner': (context, block) => LayoutBlocks.banner(context, block),
    'list_row': (context, block) => LayoutBlocks.listRow(context, block),
    'text_block': (context, block) => LayoutBlocks.text(context, block),
    'spacer': (context, block) => LayoutBlocks.spacer(block),
    'divider': (context, block) => LayoutBlocks.divider(context, block),
    'screen_title': (context, block) => const SizedBox.shrink(),
    'field': (context, block) => _field(block),
    'select': (context, block) => _select(block),
  };

  Widget _field(LayoutBlock block) {
    final name = block.props['name'] as String?;
    if (name == null) return const SizedBox.shrink();
    final controller = _controllerFor(name);
    if (controller == null) return const SizedBox.shrink();
    return TextFormField(
      controller: controller,
      maxLength: _intProp(block, 'maxLength', 120),
      maxLines: _intProp(block, 'maxLines', 1),
      keyboardType: LayoutBlocks.keyboardOf(block),
      textCapitalization: LayoutBlocks.capitalizationOf(block),
      decoration: InputDecoration(
        labelText: block.textOr('', 'label'),
        helperText: block.props['helper'] as String?,
      ),
      validator: _validatorFor(name),
    );
  }

  Widget _select(LayoutBlock block) {
    final name = block.props['name'] as String?;
    final options = RideOption.listFrom(block.props, 'options');
    if (name == null || name != 'vehicle' || options.isEmpty) {
      return const SizedBox.shrink();
    }
    return DropdownButtonFormField<String>(
      initialValue: _vehicle,
      decoration: InputDecoration(labelText: block.textOr('', 'label')),
      items: [
        for (final option in options)
          DropdownMenuItem(value: option.key, child: Text(option.label)),
      ],
      onChanged: _saving ? null : (value) => setState(() => _vehicle = value),
      validator: (v) =>
          v == null ? block.textOr('Selecione uma opção', 'error') : null,
    );
  }

  int _intProp(LayoutBlock block, String key, int fallback) {
    final value = block.props[key];
    return value is num ? value.toInt().clamp(1, 500) : fallback;
  }

  TextEditingController? _controllerFor(String name) {
    switch (name) {
      case 'bio':
        return _bio;
      case 'radius':
        return _radius;
      case 'vehicleModel':
        return _model;
      case 'vehicleColor':
        return _color;
      case 'vehiclePlate':
        return _plate;
      default:
        return null;
    }
  }

  /// Validações ficam no código: são regra de negócio, não apresentação.
  /// O painel controla o rótulo e a dica (`helper`).
  String? Function(String?) _validatorFor(String name) => (value) {
    final text = value?.trim() ?? '';
    switch (name) {
      case 'vehicleModel':
      case 'vehicleColor':
        return text.length < 2 ? 'Campo obrigatório' : null;
      case 'vehiclePlate':
        return RegExp(r'^[A-Za-z0-9-]{4,10}$').hasMatch(text)
            ? null
            : 'Placa inválida';
      case 'radius':
        final n = double.tryParse(text.replaceAll(',', '.'));
        return n == null || !n.isFinite || n < 1 || n > 500
            ? 'Informe um raio entre 1 e 500 km'
            : null;
      default:
        return null;
    }
  };

  Future<void> _load() async {
    setState(() {
      _loading = true;
      _error = null;
    });
    try {
      final profile = await _api.request('GET', '/providers/me') as Map;
      if (!mounted) return;
      _bio.text = profile['bio'] as String? ?? '';
      _radius.text = '${profile['serviceAreaRadiusKm'] ?? 20}';
      _model.text = profile['vehicleModel'] as String? ?? '';
      _color.text = profile['vehicleColor'] as String? ?? '';
      _plate.text = profile['vehiclePlate'] as String? ?? '';
      _vehicle = ['carro', 'moto'].contains(profile['vehicleType'])
          ? profile['vehicleType'] as String
          : null;
    } catch (e) {
      if (mounted) _error = e.toString().replaceFirst('Exception: ', '');
    } finally {
      if (mounted) setState(() => _loading = false);
    }
  }

  Future<void> _save({bool validate = true}) async {
    if (_saving || (validate && !_form.currentState!.validate())) return;
    setState(() => _saving = true);
    try {
      await _api.request('PUT', '/providers/me', {
        'bio': _bio.text.trim(),
        'serviceAreaRadiusKm': double.parse(_radius.text.replaceAll(',', '.')),
        'vehicleType': _vehicle,
        'vehicleModel': _model.text.trim(),
        'vehicleColor': _color.text.trim(),
        'vehiclePlate': _plate.text.trim().toUpperCase(),
      });
      if (mounted)
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(content: Text('Perfil e veículo salvos.')),
        );
    } catch (e) {
      if (mounted)
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text(e.toString().replaceFirst('Exception: ', ''))),
        );
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  @override
  void dispose() {
    for (final controller in [_bio, _radius, _model, _color, _plate]) {
      controller.dispose();
    }
    _api.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final auth = context.watch<AuthProvider>();
    final fallbackWidgets = _fixedBody(auth)..removeLast();
    return Scaffold(
      appBar: AppBar(title: Text(_serverTitle)),
      body: _loading
          ? const Center(child: CircularProgressIndicator())
          : _error != null
          ? Center(
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Text(_error!),
                  TextButton(
                    onPressed: _load,
                    child: const Text('Tentar novamente'),
                  ),
                ],
              ),
            )
          : Column(
              children: [
                Expanded(
                  child: ScreenLayoutBody(
                    screenKey: 'provider_profile',
                    tokenProvider: () => context.read<AuthProvider>().token,
                    useChildWhenUnconfigured: true,
                    onLayoutLoaded: (layout) {
                      final title = LayoutBlocks.appBarTitle(layout);
                      if (mounted && title != null && title != _serverTitle) {
                        setState(() => _serverTitle = title);
                      }
                    },
                    builders: _builders,
                    actions: {
                      'provider.profile.save': (_) => _save(validate: false),
                      'save_profile': (_) => _save(validate: false),
                    },
                    child: Form(
                      key: _form,
                      child: ListView(
                        padding: const EdgeInsets.all(20),
                        children: fallbackWidgets,
                      ),
                    ),
                  ),
                ),
                const SizedBox(height: 12),
                const AccountDeletionButton(),
              ],
            ),
    );
  }

  /// Tela em código: usada enquanto o layout não existir no banco.
  List<Widget> _fixedBody(dynamic auth) => [
    Text(
      auth.user?.name ?? 'Motorista',
      style: Theme.of(context).textTheme.headlineSmall,
    ),
    const SizedBox(height: 8),
    Text(auth.user?.phone ?? auth.user?.email ?? ''),
    const SizedBox(height: 24),
    const Text('Seu veículo determina quais viagens você recebe.'),
    const SizedBox(height: 16),
    DropdownButtonFormField<String>(
      initialValue: _vehicle,
      decoration: const InputDecoration(labelText: 'Tipo de veículo'),
      items: const [
        DropdownMenuItem(value: 'carro', child: Text('Carro')),
        DropdownMenuItem(value: 'moto', child: Text('Moto')),
      ],
      onChanged: _saving ? null : (value) => setState(() => _vehicle = value),
      validator: (v) => v == null ? 'Selecione carro ou moto' : null,
    ),
    const SizedBox(height: 16),
    TextFormField(
      controller: _model,
      maxLength: 80,
      decoration: const InputDecoration(labelText: 'Modelo do veículo'),
      validator: (v) => (v?.trim().length ?? 0) < 2 ? 'Informe o modelo' : null,
    ),
    const SizedBox(height: 8),
    TextFormField(
      controller: _color,
      maxLength: 40,
      decoration: const InputDecoration(labelText: 'Cor'),
      validator: (v) => (v?.trim().length ?? 0) < 2 ? 'Informe a cor' : null,
    ),
    const SizedBox(height: 8),
    TextFormField(
      controller: _plate,
      maxLength: 10,
      textCapitalization: TextCapitalization.characters,
      decoration: const InputDecoration(labelText: 'Placa'),
      validator: (v) =>
          RegExp(r'^[A-Za-z0-9-]{4,10}$').hasMatch(v?.trim() ?? '')
          ? null
          : 'Informe uma placa válida',
    ),
    const SizedBox(height: 8),
    TextFormField(
      controller: _radius,
      keyboardType: const TextInputType.numberWithOptions(decimal: true),
      decoration: const InputDecoration(labelText: 'Raio de atendimento (km)'),
      validator: (v) {
        final n = double.tryParse((v ?? '').replaceAll(',', '.'));
        return n == null || !n.isFinite || n < 1 || n > 500
            ? 'Informe um raio entre 1 e 500 km'
            : null;
      },
    ),
    const SizedBox(height: 16),
    TextFormField(
      controller: _bio,
      maxLength: 500,
      maxLines: 3,
      decoration: const InputDecoration(labelText: 'Sobre você'),
    ),
    const SizedBox(height: 16),
    FilledButton(
      onPressed: _saving ? null : _save,
      child: Text(_saving ? 'Salvando…' : 'Salvar perfil e veículo'),
    ),
    const SizedBox(height: 24),
    const AccountDeletionButton(),
  ];
}
```

## File: lib/screens/shared/login_screen.dart
```dart
import 'package:flutter/material.dart';
import 'package:go_router/go_router.dart';
import 'package:provider/provider.dart';

import '../../providers/auth_provider.dart';
import '../../theme/brand_theme.dart';
import '../../widgets/screen_layout_body.dart';

class LoginScreen extends StatefulWidget {
  const LoginScreen({super.key});
  @override
  State<LoginScreen> createState() => _LoginScreenState();
}

class _LoginScreenState extends State<LoginScreen> {
  final _identifierCtrl = TextEditingController();
  final _passwordCtrl = TextEditingController();

  // Controla a visibilidade da senha no campo de login.
  // Inicia como `true` (obscurecido) para privacidade por padrão.
  bool _obscurePassword = true;

  @override
  void dispose() {
    _identifierCtrl.dispose();
    _passwordCtrl.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final auth = context.watch<AuthProvider>();
    return Scaffold(
      backgroundColor: Colors.white,
      body: ScreenLayoutBody(
        screenKey: 'login',
        tokenProvider: () => context.read<AuthProvider>().token,
        controllers: {'identifier': _identifierCtrl, 'password': _passwordCtrl},
        validators: {
          'identifier': (value) => value == null || value.trim().isEmpty
              ? 'Informe telefone ou e-mail'
              : null,
          'password': (value) =>
              value == null || value.isEmpty ? 'Informe sua senha' : null,
        },
        actions: {
          'auth.login': (_) => _login(),
          'auth.login.google': (_) => _loginSocial('GOOGLE'),
          'auth.login.apple': (_) => _loginSocial('APPLE'),
          'navigation.register': (_) async {
            context.push('/register');
          },
        },
        child: SafeArea(
          child: Stack(
            children: [
              Positioned.fill(
                child: Image.asset(
                  'assets/login/login_background.jpeg',
                  fit: BoxFit.cover,
                  alignment: Alignment.topCenter,
                ),
              ),
              Positioned.fill(
                child: DecoratedBox(
                  decoration: BoxDecoration(
                    gradient: LinearGradient(
                      begin: Alignment.topCenter,
                      end: Alignment.bottomCenter,
                      colors: [
                        Colors.white.withValues(alpha: 0.08),
                        Colors.white.withValues(alpha: 0.12),
                        Colors.white,
                      ],
                      stops: const [0.0, 0.42, 0.72],
                    ),
                  ),
                ),
              ),
              LayoutBuilder(
                builder: (context, constraints) => SingleChildScrollView(
                  child: ConstrainedBox(
                    constraints: BoxConstraints(
                      minHeight: constraints.maxHeight,
                    ),
                    child: IntrinsicHeight(
                      child: Padding(
                        padding: const EdgeInsets.symmetric(
                          horizontal: 20,
                          vertical: 18,
                        ),
                        child: Column(
                          mainAxisAlignment: MainAxisAlignment.end,
                          children: [
                            const SizedBox(height: 10),
                            Container(
                              width: 112,
                              height: 112,
                              decoration: BoxDecoration(
                                color: Colors.white,
                                shape: BoxShape.circle,
                                boxShadow: [
                                  BoxShadow(
                                    color: BrandColors.primary.withValues(
                                      alpha: 0.12,
                                    ),
                                    blurRadius: 16,
                                    offset: const Offset(0, 8),
                                  ),
                                ],
                              ),
                              child: const Center(
                                child: Text(
                                  'Flawai',
                                  style: TextStyle(
                                    fontFamily: 'Roboto',
                                    fontSize: 32,
                                    fontWeight: FontWeight.w900,
                                    fontStyle: FontStyle.italic,
                                    color: BrandColors.primary,
                                    letterSpacing: -1.5,
                                  ),
                                ),
                              ),
                            ),
                            const SizedBox(height: 24),

                            const SizedBox(height: 6),
                            const Align(
                              alignment: Alignment.centerLeft,
                              child: Text(
                                '',
                                style: TextStyle(
                                  color: BrandColors.muted,
                                  fontSize: 14,
                                ),
                              ),
                            ),
                            const SizedBox(height: 18),
                            if (auth.error != null) ...[
                              _ErrorBanner(message: auth.error!),
                              const SizedBox(height: 14),
                            ],
                            Container(
                              decoration: BoxDecoration(
                                color: Colors.white,
                                borderRadius: BorderRadius.circular(24),
                                border: Border.all(
                                  color: const Color(0xFFE8EAF1),
                                ),
                                boxShadow: [
                                  BoxShadow(
                                    color: Colors.black.withValues(alpha: 0.04),
                                    blurRadius: 18,
                                    offset: const Offset(0, 8),
                                  ),
                                ],
                              ),
                              padding: const EdgeInsets.all(18),
                              child: Column(
                                children: [
                                  TextField(
                                    controller: _identifierCtrl,
                                    style: const TextStyle(
                                      color: Color(0xFF1D1B2A),
                                    ),
                                    decoration: InputDecoration(
                                      hintText: 'Telefone ou e-mail',
                                      hintStyle: TextStyle(
                                        color: Colors.black.withValues(
                                          alpha: 0.45,
                                        ),
                                      ),
                                      prefixIcon: const Icon(
                                        Icons.person_outline_rounded,
                                        color: BrandColors.primary,
                                      ),
                                      fillColor: BrandColors.inputBackground,
                                      filled: true,
                                      enabledBorder: OutlineInputBorder(
                                        borderRadius: BorderRadius.circular(
                                          BrandColors.radiusInput,
                                        ),
                                        borderSide: BorderSide(
                                          color: BrandColors.primary.withValues(
                                            alpha: 0.18,
                                          ),
                                        ),
                                      ),
                                      focusedBorder: OutlineInputBorder(
                                        borderRadius: BorderRadius.circular(
                                          BrandColors.radiusInput,
                                        ),
                                        borderSide: const BorderSide(
                                          color: BrandColors.primary,
                                          width: 2,
                                        ),
                                      ),
                                    ),
                                  ),
                                  const SizedBox(height: 12),
                                  TextField(
                                    controller: _passwordCtrl,
                                    obscureText: _obscurePassword,
                                    style: const TextStyle(
                                      color: Color(0xFF1D1B2A),
                                    ),
                                    decoration: InputDecoration(
                                      hintText: 'Senha',
                                      hintStyle: TextStyle(
                                        color: Colors.black.withValues(
                                          alpha: 0.45,
                                        ),
                                      ),
                                      prefixIcon: const Icon(
                                        Icons.lock_outline_rounded,
                                        color: BrandColors.primary,
                                      ),
                                      suffixIcon: IconButton(
                                        icon: Icon(
                                          _obscurePassword
                                              ? Icons.visibility_off_outlined
                                              : Icons.visibility_outlined,
                                          color: BrandColors.primary.withValues(
                                            alpha: 0.8,
                                          ),
                                        ),
                                        onPressed: () {
                                          setState(() {
                                            _obscurePassword =
                                                !_obscurePassword;
                                          });
                                        },
                                      ),
                                      fillColor: BrandColors.inputBackground,
                                      filled: true,
                                      enabledBorder: OutlineInputBorder(
                                        borderRadius: BorderRadius.circular(
                                          BrandColors.radiusInput,
                                        ),
                                        borderSide: BorderSide(
                                          color: BrandColors.primary.withValues(
                                            alpha: 0.18,
                                          ),
                                        ),
                                      ),
                                      focusedBorder: OutlineInputBorder(
                                        borderRadius: BorderRadius.circular(
                                          BrandColors.radiusInput,
                                        ),
                                        borderSide: const BorderSide(
                                          color: BrandColors.primary,
                                          width: 2,
                                        ),
                                      ),
                                    ),
                                  ),
                                ],
                              ),
                            ),
                            const SizedBox(height: 18),
                            auth.loading
                                ? const CircularProgressIndicator(
                                    color: BrandColors.primary,
                                  )
                                : ElevatedButton(
                                    onPressed: _login,
                                    style: ElevatedButton.styleFrom(
                                      backgroundColor: BrandColors.primary,
                                      foregroundColor: Colors.white,
                                      minimumSize: const Size.fromHeight(
                                        BrandColors.buttonHeight,
                                      ),
                                      shape: RoundedRectangleBorder(
                                        borderRadius: BorderRadius.circular(
                                          BrandColors.radiusButton,
                                        ),
                                      ),
                                      elevation: 0,
                                      side: BorderSide(
                                        color: BrandColors.primary.withValues(
                                          alpha: 0.2,
                                        ),
                                      ),
                                    ),
                                    child: const Row(
                                      mainAxisAlignment:
                                          MainAxisAlignment.center,
                                      children: [
                                        Icon(
                                          Icons.login_rounded,
                                          color: Colors.white,
                                        ),
                                        SizedBox(width: 8),
                                        Text(
                                          'Entrar',
                                          style: TextStyle(
                                            fontSize: 14,
                                            fontWeight: FontWeight.w800,
                                            color: Colors.white,
                                          ),
                                        ),
                                      ],
                                    ),
                                  ),
                            const SizedBox(height: 14),
                            Row(
                              children: [
                                Expanded(
                                  child: SizedBox(
                                    height: 46,
                                    child: ElevatedButton(
                                      onPressed: () => _loginSocial('GOOGLE'),
                                      style: ElevatedButton.styleFrom(
                                        backgroundColor: Colors.white,
                                        foregroundColor: BrandColors.ink,
                                        shape: RoundedRectangleBorder(
                                          borderRadius: BorderRadius.circular(
                                            BrandColors.radiusButton,
                                          ),
                                          side: const BorderSide(
                                            color: BrandColors.primary,
                                            width: 1.2,
                                          ),
                                        ),
                                        elevation: 0,
                                      ),
                                      child: Row(
                                        mainAxisAlignment:
                                            MainAxisAlignment.center,
                                        children: const [
                                          Icon(
                                            Icons.g_mobiledata_rounded,
                                            size: BrandColors.iconMedium,
                                            color: BrandColors.socialGoogle,
                                          ),
                                          SizedBox(width: 6),
                                          Text(
                                            'Google',
                                            style: TextStyle(
                                              fontSize: 13,
                                              fontWeight: FontWeight.w800,
                                            ),
                                          ),
                                        ],
                                      ),
                                    ),
                                  ),
                                ),
                                const SizedBox(width: 10),
                                Expanded(
                                  child: SizedBox(
                                    height: 46,
                                    child: ElevatedButton(
                                      onPressed: () => _loginSocial('APPLE'),
                                      style: ElevatedButton.styleFrom(
                                        backgroundColor:
                                            BrandColors.socialApple,
                                        foregroundColor: Colors.white,
                                        shape: RoundedRectangleBorder(
                                          borderRadius: BorderRadius.circular(
                                            BrandColors.radiusButton,
                                          ),
                                        ),
                                        elevation: 0,
                                      ),
                                      child: Row(
                                        mainAxisAlignment:
                                            MainAxisAlignment.center,
                                        children: const [
                                          Icon(
                                            Icons.apple,
                                            size: BrandColors.iconSmall,
                                            color: Colors.white,
                                          ),
                                          SizedBox(width: 6),
                                          Text(
                                            'Apple',
                                            style: TextStyle(
                                              fontSize: 13,
                                              fontWeight: FontWeight.w800,
                                            ),
                                          ),
                                        ],
                                      ),
                                    ),
                                  ),
                                ),
                              ],
                            ),
                            const SizedBox(height: 16),
                            Row(
                              children: [
                                Expanded(
                                  child: Divider(
                                    color: BrandColors.primary.withValues(
                                      alpha: 0.25,
                                    ),
                                  ),
                                ),
                                Padding(
                                  padding: const EdgeInsets.symmetric(
                                    horizontal: 10,
                                  ),
                                  child: Text(
                                    'ou use email/senha',
                                    style: TextStyle(
                                      fontSize: 12,
                                      color: BrandColors.primary.withValues(
                                        alpha: 0.8,
                                      ),
                                    ),
                                  ),
                                ),
                                Expanded(
                                  child: Divider(
                                    color: BrandColors.primary.withValues(
                                      alpha: 0.25,
                                    ),
                                  ),
                                ),
                              ],
                            ),
                            const SizedBox(height: 16),
                            const SizedBox(height: 10),
                            ElevatedButton(
                              onPressed: () => context.push('/register'),
                              style: ElevatedButton.styleFrom(
                                backgroundColor: Colors.white,
                                foregroundColor: BrandColors.primary,
                                minimumSize: const Size.fromHeight(
                                  BrandColors.buttonHeight,
                                ),
                                shape: RoundedRectangleBorder(
                                  borderRadius: BorderRadius.circular(
                                    BrandColors.radiusButton,
                                  ),
                                  side: const BorderSide(
                                    color: BrandColors.primary,
                                    width: 1.2,
                                  ),
                                ),
                                elevation: 0,
                              ),
                              child: const Text(
                                'Criar conta',
                                style: TextStyle(
                                  fontSize: 13,
                                  fontWeight: FontWeight.w700,
                                  color: BrandColors.primary,
                                ),
                              ),
                            ),
                          ],
                        ),
                      ),
                    ),
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  Future<void> _login() async {
    final auth = context.read<AuthProvider>();
    await auth.login(
      identifier: _identifierCtrl.text.trim(),
      password: _passwordCtrl.text,
    );
    if (!mounted || auth.user == null) return;
    context.go(auth.isProvider ? '/provider/home' : '/client/home');
  }

  Future<void> _loginSocial(String provider) async {
    final auth = context.read<AuthProvider>();
    final timestamp = DateTime.now().millisecondsSinceEpoch;

    if (provider == 'GOOGLE') {
      await auth.loginWithGoogle(
        googleId: 'google_web_$timestamp',
        email: 'usuario_google_$timestamp@gmail.com',
        name: 'Cliente Google',
        avatarUrl: 'https://lh3.googleusercontent.com/a/default-user',
      );
    } else if (provider == 'APPLE') {
      await auth.loginWithApple(
        appleId: 'apple_web_$timestamp',
        email: 'usuario_apple_$timestamp@icloud.com',
        name: 'Cliente Apple',
      );
    }

    if (!mounted || auth.user == null) return;
    context.go(auth.isProvider ? '/provider/home' : '/client/home');
  }
}

class _ErrorBanner extends StatelessWidget {
  const _ErrorBanner({required this.message});
  final String message;
  @override
  Widget build(BuildContext context) => Container(
    padding: const EdgeInsets.all(12),
    decoration: BoxDecoration(
      color: BrandColors.errorSurface,
      borderRadius: BorderRadius.circular(BrandColors.radiusButton),
    ),
    child: Text(
      message,
      style: const TextStyle(
        color: BrandColors.error,
        fontSize: 13,
        fontWeight: FontWeight.w600,
      ),
    ),
  );
}
```

## File: lib/screens/shared/register_screen.dart
```dart
import 'package:flutter/material.dart';
import 'package:go_router/go_router.dart';
import 'package:provider/provider.dart';

import '../../providers/auth_provider.dart';
import '../../services/verification_service.dart';
import '../../theme/brand_theme.dart';
import '../../widgets/screen_layout_body.dart';

class RegisterScreen extends StatefulWidget {
  const RegisterScreen({super.key});
  @override
  State<RegisterScreen> createState() => _RegisterScreenState();
}

class _RegisterScreenState extends State<RegisterScreen> {
  final _nameCtrl = TextEditingController();
  final _phoneCtrl = TextEditingController();
  final _emailCtrl = TextEditingController();
  final _passwordCtrl = TextEditingController();
  String _selectedRole = 'CLIENT';
  String? _vehicleType;
  String? _vehicleBrand;
  String? _vehicleModel;
  String? _vehicleColor;
  String? _vehicleYear;
  int _step = 0;

  static const _brands = [
    'Honda',
    'Yamaha',
    'Suzuki',
    'Bajaj',
    'Toyota',
    'Chevrolet',
    'Fiat',
    'Volkswagen',
  ];
  static const _motos = [
    'CG 160',
    'Biz 125',
    'NMax 160',
    'Factor 150',
    'PCX 160',
    'Fazer 250',
  ];
  static const _carros = [
    'Onix',
    'Argo',
    'Mobi',
    'Gol',
    'Polo',
    'HB20',
    'Cronos',
  ];
  static const _colors = [
    'Preto',
    'Branco',
    'Prata',
    'Cinza',
    'Vermelho',
    'Azul',
  ];
  static const _years = [
    '2026',
    '2025',
    '2024',
    '2023',
    '2022',
    '2021',
    '2020',
  ];

  // Controla a visibilidade da senha no campo de cadastro.
  // Inicia como `true` (obscurecido) para privacidade por padrão.
  bool _obscurePassword = true;

  @override
  void dispose() {
    _nameCtrl.dispose();
    _phoneCtrl.dispose();
    _emailCtrl.dispose();
    _passwordCtrl.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final auth = context.watch<AuthProvider>();
    final nativeScreen = _step == 0
        ? _buildRoleChoice()
        : _selectedRole == 'PROVIDER' && _step < 3
        ? _buildVehicleWizard()
        : Scaffold(
            backgroundColor: BrandColors.background,
            appBar: AppBar(
              leading: IconButton(
                onPressed: context.pop,
                icon: const Icon(Icons.arrow_back_rounded),
              ),
            ),
            body: SafeArea(
              child: SingleChildScrollView(
                padding: const EdgeInsets.fromLTRB(24, 8, 24, 28),
                child: ConstrainedBox(
                  constraints: const BoxConstraints(maxWidth: 440),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      const BrandMark(),
                      const SizedBox(height: 30),
                      const Text(
                        'Crie sua conta',
                        style: TextStyle(
                          fontSize: 30,
                          fontWeight: FontWeight.w900,
                          color: BrandColors.ink,
                          letterSpacing: -1,
                        ),
                      ),
                      const SizedBox(height: 8),
                      const Text(
                        'Escolha como você quer usar o VeloDireto.',
                        style: TextStyle(
                          fontSize: 15,
                          color: BrandColors.muted,
                        ),
                      ),
                      const SizedBox(height: 22),
                      SoftCard(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.stretch,
                          children: [
                            if (auth.error != null) ...[
                              _ErrorBanner(message: auth.error!),
                              const SizedBox(height: 14),
                            ],
                            TextField(
                              controller: _nameCtrl,
                              decoration: const InputDecoration(
                                labelText: 'Nome completo',
                                prefixIcon: Icon(Icons.badge_outlined),
                              ),
                            ),
                            const SizedBox(height: 12),
                            TextField(
                              controller: _phoneCtrl,
                              keyboardType: TextInputType.phone,
                              decoration: const InputDecoration(
                                labelText: 'Telefone',
                                prefixIcon: Icon(Icons.phone_outlined),
                              ),
                            ),
                            const SizedBox(height: 12),
                            TextField(
                              controller: _emailCtrl,
                              keyboardType: TextInputType.emailAddress,
                              decoration: const InputDecoration(
                                labelText: 'E-mail',
                                prefixIcon: Icon(Icons.alternate_email_rounded),
                              ),
                            ),
                            const SizedBox(height: 12),
                            TextField(
                              controller: _passwordCtrl,
                              obscureText: _obscurePassword,
                              decoration: InputDecoration(
                                labelText: 'Senha',
                                prefixIcon: const Icon(
                                  Icons.lock_outline_rounded,
                                ),
                                // Ícone de olho para alternar visibilidade da senha
                                suffixIcon: IconButton(
                                  icon: Icon(
                                    _obscurePassword
                                        ? Icons.visibility_off_outlined
                                        : Icons.visibility_outlined,
                                  ),
                                  onPressed: () {
                                    setState(() {
                                      _obscurePassword = !_obscurePassword;
                                    });
                                  },
                                ),
                              ),
                            ),
                            const SizedBox(height: 12),
                            const Text(
                              'Quero usar como',
                              style: TextStyle(
                                color: BrandColors.muted,
                                fontSize: 12,
                                fontWeight: FontWeight.w700,
                              ),
                            ),
                            const SizedBox(height: 8),
                            SegmentedButton<String>(
                              segments: const [
                                ButtonSegment(
                                  value: 'CLIENT',
                                  label: Text('Cliente'),
                                  icon: Icon(Icons.person_outline_rounded),
                                ),
                                ButtonSegment(
                                  value: 'PROVIDER',
                                  label: Text('Motorista'),
                                  icon: Icon(Icons.directions_car_outlined),
                                ),
                              ],
                              selected: {_selectedRole},
                              onSelectionChanged: (value) {
                                setState(() => _selectedRole = value.first);
                              },
                            ),
                            const SizedBox(height: 22),
                            auth.loading
                                ? const Center(
                                    child: CircularProgressIndicator(),
                                  )
                                : FilledButton(
                                    onPressed: _register,
                                    style: FilledButton.styleFrom(
                                      backgroundColor: BrandColors.primary,
                                      foregroundColor: Colors.white,
                                      minimumSize: const Size.fromHeight(54),
                                      shape: RoundedRectangleBorder(
                                        borderRadius: BorderRadius.circular(18),
                                      ),
                                    ),
                                    child: const Text('Criar conta'),
                                  ),
                          ],
                        ),
                      ),
                      const SizedBox(height: 18),
                      Center(
                        child: TextButton(
                          onPressed: context.pop,
                          child: const Text('Ja tenho uma conta'),
                        ),
                      ),
                    ],
                  ),
                ),
              ),
            ),
          );
    return ScreenLayoutBody(
      screenKey: 'register',
      tokenProvider: () => context.read<AuthProvider>().token,
      child: nativeScreen,
      controllers: {
        'name': _nameCtrl,
        'phone': _phoneCtrl,
        'email': _emailCtrl,
        'password': _passwordCtrl,
      },
      validators: {
        'name': (value) =>
            (value?.trim().length ?? 0) < 2 ? 'Informe seu nome' : null,
        'phone': (value) => (value?.trim().length ?? 0) < 8
            ? 'Informe um telefone válido'
            : null,
        'email': (value) => (value?.trim().contains('@') ?? false)
            ? null
            : 'Informe um e-mail válido',
        'password': (value) => (value?.length ?? 0) < 8
            ? 'Use uma senha com pelo menos 8 caracteres'
            : null,
      },
      actions: {
        'auth.register': (values) => _registerFromLayout(values),
        'navigation.login': (_) async => context.go('/login'),
      },
    );
  }

  Widget _buildRoleChoice() => Scaffold(
    backgroundColor: BrandColors.background,
    body: SafeArea(
      child: Padding(
        padding: const EdgeInsets.fromLTRB(24, 20, 24, 28),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Align(
              alignment: Alignment.centerLeft,
              child: IconButton(
                onPressed: context.pop,
                icon: const Icon(Icons.arrow_back_rounded),
              ),
            ),
            const SizedBox(height: 24),
            const BrandMark(),
            const SizedBox(height: 34),
            const Text(
              'Como você quer usar o app?',
              style: TextStyle(
                fontSize: 27,
                fontWeight: FontWeight.w900,
                color: BrandColors.ink,
                letterSpacing: -.8,
              ),
            ),
            const SizedBox(height: 8),
            const Text(
              'Escolha uma opção para começar seu cadastro.',
              style: TextStyle(color: BrandColors.muted, fontSize: 15),
            ),
            const SizedBox(height: 28),
            _roleCard(
              'CLIENT',
              Icons.person_rounded,
              'Cliente',
              'Peça corridas e acompanhe seus trajetos.',
            ),
            const SizedBox(height: 14),
            _roleCard(
              'PROVIDER',
              Icons.directions_car_filled_rounded,
              'Motorista',
              'Ofereça corridas e receba solicitações.',
            ),
          ],
        ),
      ),
    ),
  );

  Widget _roleCard(
    String role,
    IconData icon,
    String title,
    String subtitle,
  ) => InkWell(
    borderRadius: BorderRadius.circular(22),
    onTap: () => setState(() {
      _selectedRole = role;
      _step = role == 'CLIENT' ? 3 : 1;
    }),
    child: Container(
      padding: const EdgeInsets.all(18),
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(22),
        border: Border.all(color: BrandColors.primary.withValues(alpha: .16)),
        boxShadow: const [
          BoxShadow(
            color: Color(0x100B1C30),
            blurRadius: 18,
            offset: Offset(0, 8),
          ),
        ],
      ),
      child: Row(
        children: [
          Container(
            width: 54,
            height: 54,
            decoration: BoxDecoration(
              color: BrandColors.surfaceLow,
              borderRadius: BorderRadius.circular(16),
            ),
            child: Icon(icon, color: BrandColors.primary, size: 28),
          ),
          const SizedBox(width: 14),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  title,
                  style: const TextStyle(
                    fontSize: 17,
                    fontWeight: FontWeight.w800,
                    color: BrandColors.ink,
                  ),
                ),
                const SizedBox(height: 4),
                Text(
                  subtitle,
                  style: const TextStyle(
                    fontSize: 13,
                    color: BrandColors.muted,
                  ),
                ),
              ],
            ),
          ),
          const Icon(Icons.chevron_right_rounded, color: BrandColors.primary),
        ],
      ),
    ),
  );

  Widget _buildVehicleWizard() => Scaffold(
    backgroundColor: BrandColors.background,
    appBar: AppBar(
      leading: IconButton(
        onPressed: () => setState(() => _step = _step == 1 ? 0 : 1),
        icon: const Icon(Icons.arrow_back_rounded),
      ),
      title: Text(_step == 1 ? 'Seu veículo' : 'Dados do veículo'),
    ),
    body: SafeArea(
      child: SingleChildScrollView(
        padding: const EdgeInsets.fromLTRB(24, 12, 24, 32),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Text(
              _step == 1
                  ? 'Você vai dirigir com qual veículo?'
                  : 'Conte mais sobre seu veículo',
              style: const TextStyle(
                fontSize: 26,
                fontWeight: FontWeight.w900,
                color: BrandColors.ink,
                letterSpacing: -.8,
              ),
            ),
            const SizedBox(height: 8),
            Text(
              _step == 1
                  ? 'Isso ajuda a encontrar as corridas certas para você.'
                  : 'Selecione as informações do carro ou da moto.',
              style: const TextStyle(color: BrandColors.muted, fontSize: 15),
            ),
            const SizedBox(height: 24),
            if (_step == 1) ...[
              _vehicleCard(
                'carro',
                Icons.directions_car_filled_rounded,
                'Carro',
                'Corridas para passageiros',
              ),
              const SizedBox(height: 14),
              _vehicleCard(
                'moto',
                Icons.two_wheeler_rounded,
                'Moto',
                'Corridas rápidas e econômicas',
              ),
            ] else ...[
              _selectField(
                'Marca',
                _vehicleBrand,
                _brands,
                (v) => setState(() {
                  _vehicleBrand = v;
                  _vehicleModel = null;
                }),
              ),
              const SizedBox(height: 14),
              Autocomplete<String>(
                optionsBuilder: (value) {
                  final list = _vehicleType == 'moto' ? _motos : _carros;
                  if (value.text.isEmpty) return list;
                  return list.where(
                    (m) => m.toLowerCase().contains(value.text.toLowerCase()),
                  );
                },
                onSelected: (v) => setState(() => _vehicleModel = v),
                fieldViewBuilder:
                    (context, controller, focusNode, onSubmitted) {
                      if (_vehicleModel != null && controller.text.isEmpty) {
                        controller.text = _vehicleModel!;
                      }
                      return TextField(
                        controller: controller,
                        focusNode: focusNode,
                        onChanged: (v) => _vehicleModel = v,
                        decoration: const InputDecoration(
                          labelText: 'Modelo',
                          prefixIcon: Icon(Icons.directions_car_outlined),
                        ),
                      );
                    },
              ),
              const SizedBox(height: 14),
              _selectField(
                'Cor',
                _vehicleColor,
                _colors,
                (v) => setState(() => _vehicleColor = v),
              ),
              const SizedBox(height: 14),
              _selectField(
                'Ano',
                _vehicleYear,
                _years,
                (v) => setState(() => _vehicleYear = v),
              ),
              const SizedBox(height: 18),
              const SoftCard(
                child: Row(
                  children: [
                    Icon(
                      Icons.description_outlined,
                      color: BrandColors.primary,
                    ),
                    SizedBox(width: 12),
                    Expanded(
                      child: Text(
                        'A documentação ficará pendente para envio na próxima etapa.',
                        style: TextStyle(
                          color: BrandColors.muted,
                          fontSize: 13,
                        ),
                      ),
                    ),
                  ],
                ),
              ),
              const SizedBox(height: 20),
              FilledButton(
                onPressed:
                    (_vehicleBrand == null ||
                        _vehicleModel == null ||
                        _vehicleColor == null ||
                        _vehicleYear == null)
                    ? null
                    : () => setState(() => _step = 3),
                child: const Text('Continuar para seus dados'),
              ),
            ],
          ],
        ),
      ),
    ),
  );

  Widget _vehicleCard(
    String value,
    IconData icon,
    String title,
    String subtitle,
  ) => InkWell(
    onTap: () => setState(() {
      _vehicleType = value;
      _step = 2;
    }),
    borderRadius: BorderRadius.circular(22),
    child: Container(
      padding: const EdgeInsets.all(20),
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(22),
        border: Border.all(color: BrandColors.primary.withValues(alpha: .16)),
      ),
      child: Row(
        children: [
          Icon(icon, size: 38, color: BrandColors.primary),
          const SizedBox(width: 16),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  title,
                  style: const TextStyle(
                    fontSize: 18,
                    fontWeight: FontWeight.w800,
                  ),
                ),
                Text(
                  subtitle,
                  style: const TextStyle(color: BrandColors.muted),
                ),
              ],
            ),
          ),
          const Icon(
            Icons.arrow_forward_ios_rounded,
            size: 18,
            color: BrandColors.primary,
          ),
        ],
      ),
    ),
  );

  Widget _selectField(
    String label,
    String? value,
    List<String> values,
    ValueChanged<String?> onChanged,
  ) => DropdownButtonFormField<String>(
    initialValue: value,
    decoration: InputDecoration(labelText: label),
    items: values
        .map((v) => DropdownMenuItem(value: v, child: Text(v)))
        .toList(),
    onChanged: onChanged,
  );

  Future<void> _registerFromLayout(Map<String, dynamic> values) async {
    final role = values['role'];
    if (role != 'CLIENT' && role != 'PROVIDER') {
      throw Exception('Escolha se você vai usar como passageiro ou motorista.');
    }
    _selectedRole = role as String;
    _nameCtrl.text = values['name'] as String? ?? _nameCtrl.text;
    _phoneCtrl.text = values['phone'] as String? ?? _phoneCtrl.text;
    _emailCtrl.text = values['email'] as String? ?? _emailCtrl.text;
    _passwordCtrl.text = values['password'] as String? ?? _passwordCtrl.text;
    _vehicleType = values['vehicleType'] as String? ?? _vehicleType;
    _vehicleBrand = values['vehicleBrand'] as String? ?? _vehicleBrand;
    _vehicleModel = values['vehicleModel'] as String? ?? _vehicleModel;
    _vehicleColor = values['vehicleColor'] as String? ?? _vehicleColor;
    _vehicleYear = values['vehicleYear'] as String? ?? _vehicleYear;
    await _register();
  }

  Future<void> _register() async {
    final auth = context.read<AuthProvider>();
    await auth.register(
      name: _nameCtrl.text.trim(),
      phone: _phoneCtrl.text.trim(),
      email: _emailCtrl.text.trim(),
      password: _passwordCtrl.text,
      role: _selectedRole,
    );
    if (!mounted || auth.user == null) return;
    if (auth.isProvider) {
      try {
        final verification = VerificationService(
          tokenProvider: () => auth.token,
        );
        await verification.updateProviderVehicle(
          vehicleType: _vehicleType,
          vehicleModel: [
            _vehicleBrand,
            _vehicleModel,
            _vehicleYear,
          ].whereType<String>().join(' '),
          vehicleColor: _vehicleColor,
        );
        verification.dispose();
      } catch (_) {
        // O cadastro continua; os dados/documentos podem ser concluídos
        // na tela de verificação com status pendente.
      }
      if (!mounted) return;
      context.go('/provider/verification');
    } else {
      context.go('/client/home');
    }
  }
}

class _ErrorBanner extends StatelessWidget {
  const _ErrorBanner({required this.message});
  final String message;
  @override
  Widget build(BuildContext context) => Container(
    padding: const EdgeInsets.all(12),
    decoration: BoxDecoration(
      color: BrandColors.errorSurface,
      borderRadius: BorderRadius.circular(14),
    ),
    child: Text(
      message,
      style: const TextStyle(
        color: BrandColors.error,
        fontSize: 13,
        fontWeight: FontWeight.w600,
      ),
    ),
  );
}
```

## File: lib/screens/verification/client_verification_screen.dart
```dart
import 'dart:async';

import 'package:flutter/material.dart';
import 'package:go_router/go_router.dart';
import 'package:provider/provider.dart';

import '../../providers/auth_provider.dart';
import '../../services/face_liveness_native.dart';
import '../../services/verification_service.dart';
import '../../theme/brand_theme.dart';
import '../../widgets/screen_layout_body.dart';

/// Verificação facial do cliente via AWS Rekognition Face Liveness.
///
/// O app NÃO faz uma selfie simples: cria uma sessão de liveness no backend
/// (anti-spoofing oficial da AWS) e dispara o SDK nativo no dispositivo.
class ClientVerificationScreen extends StatefulWidget {
  const ClientVerificationScreen({super.key});

  @override
  State<ClientVerificationScreen> createState() =>
      _ClientVerificationScreenState();
}

class _ClientVerificationScreenState extends State<ClientVerificationScreen> {
  late final VerificationService _service;
  VerificationStatusInfo? _status;
  bool _loading = true;
  bool _working = false;
  String? _error;
  String? _notice;
  String _screenTitle = 'Verificação de identidade';

  @override
  void initState() {
    super.initState();
    _service = VerificationService(
      tokenProvider: () => context.read<AuthProvider>().token,
    );
    _refresh();
  }

  @override
  void dispose() {
    _service.dispose();
    super.dispose();
  }

  Future<void> _refresh() async {
    setState(() {
      _loading = true;
      _error = null;
    });
    try {
      final status = await _service.getStatus();
      if (!mounted) return;
      setState(() => _status = status);
    } catch (e) {
      if (!mounted) return;
      setState(() => _error = e.toString().replaceFirst('Exception: ', ''));
    } finally {
      if (mounted) setState(() => _loading = false);
    }
  }

  Future<void> _startLiveness() async {
    setState(() {
      _working = true;
      _error = null;
      _notice = null;
    });
    try {
      final session = await _service.startClientLiveness(consent: true);
      if (!mounted) return;

      if (!await FaceLivenessNative.isSupported()) {
        if (!mounted) return;
        setState(() {
          _notice =
              'Desafio de liveness disponível apenas no app Android/iOS. '
              'Sua verificação ficou pendente e poderá ser concluída no celular.';
        });
        return;
      }

      final credentials = await _service.getLivenessCredentials();
      await FaceLivenessNative.start(
        sessionId: session.sessionId,
        credentials: credentials,
      );

      // Rekognition processa em alguns segundos; consulta até concluir.
      for (var i = 0; i < 10; i++) {
        await Future<void>.delayed(const Duration(seconds: 2));
        if (!mounted) return;
        final result = await _service.getLivenessResult(session.sessionId);
        if (result.status != 'PENDING') break;
      }
      await _refresh();
    } on FaceLivenessUnavailableException catch (e) {
      if (!mounted) return;
      setState(() => _notice = e.message);
    } catch (e) {
      if (!mounted) return;
      setState(() => _error = e.toString().replaceFirst('Exception: ', ''));
    } finally {
      if (mounted) setState(() => _working = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: Text(_screenTitle)),
      body: ScreenLayoutBody(
        screenKey: 'client_verification',
        tokenProvider: () => context.read<AuthProvider>().token,
        renderScreenTitle: false,
        onLayoutLoaded: (layout) {
          final title = layout.screenTitle;
          if (mounted && title != null && title != _screenTitle) {
            setState(() => _screenTitle = title);
          }
        },
        actions: {
          'verification.client.start_liveness': (_) async => _startLiveness(),
          'navigation.client.home': (_) async => context.go('/client/home'),
        },
        child: SafeArea(
          child: SingleChildScrollView(
            padding: const EdgeInsets.fromLTRB(20, 8, 20, 32),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                const SizedBox(height: 16),
                const Text(
                  'Confirmar que é você',
                  style: TextStyle(
                    fontSize: 26,
                    fontWeight: FontWeight.w900,
                    color: BrandColors.ink,
                    letterSpacing: -0.6,
                  ),
                ),
                const SizedBox(height: 8),
                const Text(
                  'Usamos reconhecimento facial oficial de AWS para garantir que '
                  'a conta é realmente sua. Nenhuma imagem sua fica no app.',
                  style: TextStyle(fontSize: 14, color: BrandColors.muted),
                ),
                const SizedBox(height: 22),
                if (_loading)
                  const Padding(
                    padding: EdgeInsets.only(top: 40),
                    child: Center(child: CircularProgressIndicator()),
                  )
                else if (_error != null)
                  _MessageCard(
                    icon: Icons.cloud_off_rounded,
                    color: Colors.red.shade700,
                    title: 'Não foi possível consultar',
                    body: '$_error\nVerifique sua conexão e tente novamente.',
                    action: TextButton(
                      onPressed: _working ? null : _refresh,
                      child: const Text('Tentar novamente'),
                    ),
                  )
                else if (_status == null || _status!.status == null)
                  _ConsentCard(
                    notice: _notice,
                    working: _working,
                    onStart: _startLiveness,
                  )
                else if (_status!.isApproved)
                  _MessageCard(
                    icon: Icons.verified_rounded,
                    color: BrandColors.success,
                    title: 'Identidade verificada ✓',
                    body: 'Você pode usar o VeloDireto normalmente.',
                  )
                else if (_status!.isPending)
                  _MessageCard(
                    icon: Icons.manage_search_rounded,
                    color: BrandColors.primary,
                    title: 'Em análise',
                    body:
                        'Sua verificação facial está sendo analisada. '
                        'Você poderá refazer se não for confirmada.',
                  )
                else
                  Column(
                    children: [
                      _MessageCard(
                        icon: Icons.error_rounded,
                        color: Colors.red.shade700,
                        title: 'Verificação não aprovada',
                        body:
                            _status!.rejectionReason ??
                            'Os dados de identidade não puderam ser confirmados.',
                      ),
                      const SizedBox(height: 14),
                      _ConsentCard(
                        notice: _notice,
                        working: _working,
                        onRetry: true,
                        onStart: _startLiveness,
                      ),
                    ],
                  ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

class _ConsentCard extends StatelessWidget {
  const _ConsentCard({
    this.notice,
    this.working = false,
    this.onRetry = false,
    this.onStart,
  });

  final String? notice;
  final bool working;
  final bool onRetry;
  final VoidCallback? onStart;

  @override
  Widget build(BuildContext context) {
    return SoftCard(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          const Icon(
            Icons.face_retouching_natural_rounded,
            size: 44,
            color: BrandColors.primary,
          ),
          const SizedBox(height: 12),
          const Text(
            'Consentimento de verificação',
            style: TextStyle(
              fontSize: 17,
              fontWeight: FontWeight.w800,
              color: BrandColors.ink,
            ),
          ),
          const SizedBox(height: 8),
          const Text(
            'Autorizo a captura temporária do meu rosto somente para o '
            'desafio de liveness (movimento + luz) e a conferência de '
            'identidade. A imagem não é armazenada no banco e a sessão expira '
            'automaticamente.',
            style: TextStyle(
              fontSize: 13.5,
              height: 1.4,
              color: BrandColors.muted,
            ),
          ),
          if (notice != null) ...[
            const SizedBox(height: 10),
            Text(
              notice!,
              style: const TextStyle(fontSize: 13, color: Colors.orange),
            ),
          ],
          const SizedBox(height: 16),
          if (working)
            const Center(child: CircularProgressIndicator())
          else
            FilledButton.icon(
              onPressed: onStart,
              style: FilledButton.styleFrom(
                backgroundColor: BrandColors.primary,
                minimumSize: const Size.fromHeight(52),
              ),
              icon: const Icon(Icons.face_rounded),
              label: Text(
                onRetry
                    ? 'Tentar verificação novamente'
                    : 'Iniciar verificação facial',
              ),
            ),
        ],
      ),
    );
  }
}

class _MessageCard extends StatelessWidget {
  const _MessageCard({
    required this.icon,
    required this.color,
    required this.title,
    required this.body,
    this.action,
  });

  final IconData icon;
  final Color color;
  final String title;
  final String body;
  final Widget? action;

  @override
  Widget build(BuildContext context) {
    return SoftCard(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Icon(icon, size: 42, color: color),
          const SizedBox(height: 10),
          Text(
            title,
            style: const TextStyle(
              fontSize: 17,
              fontWeight: FontWeight.w800,
              color: BrandColors.ink,
            ),
          ),
          const SizedBox(height: 6),
          Text(
            body,
            style: const TextStyle(
              fontSize: 13.5,
              height: 1.4,
              color: BrandColors.muted,
            ),
          ),
          if (action != null) ...[const SizedBox(height: 8), action!],
        ],
      ),
    );
  }
}
```

## File: lib/screens/verification/provider_verification_screen.dart
```dart
import 'dart:async';

import 'package:flutter/material.dart';
import 'package:go_router/go_router.dart';
import 'package:image_picker/image_picker.dart';
import 'package:provider/provider.dart';

import '../../providers/auth_provider.dart';
import '../../services/verification_service.dart';
import '../../theme/brand_theme.dart';
import '../../widgets/screen_layout_body.dart';

/// Verificação do prestador: documento frente/verso, foto e vídeo do carro
/// (prova de condições) + dados do veículo. Upload direto ao S3 privado
/// via URL pré-assinada gerada pelo backend — nenhum arquivo passa no servidor.

class ProviderVerificationScreen extends StatefulWidget {
  const ProviderVerificationScreen({super.key});

  @override
  State<ProviderVerificationScreen> createState() =>
      _ProviderVerificationScreenState();
}

class _ProviderVerificationScreenState
    extends State<ProviderVerificationScreen> {
  static const List<({String type, String label, String helper, bool isVideo})>
  _assets = [
    (
      type: 'ID_FRONT',
      label: 'Documento — frente',
      helper: 'Foto nítida do documento com os dados legíveis',
      isVideo: false,
    ),
    (
      type: 'ID_BACK',
      label: 'Documento — verso',
      helper: 'Foto do verso do documento',
      isVideo: false,
    ),
    (
      type: 'VEHICLE_PHOTO',
      label: 'Foto do carro',
      helper: 'Foto externa mostrando o veículo inteiro',
      isVideo: false,
    ),
    (
      type: 'VEHICLE_VIDEO',
      label: 'Vídeo do carro',
      helper: 'Vídeo circulando o carro, provando as condições',
      isVideo: true,
    ),
  ];

  late final VerificationService _service;
  final ImagePicker _picker = ImagePicker();
  VerificationStatusInfo? _status;
  bool _loading = true;
  bool _working = false;
  String? _error;
  String? _assetBusy; // tipo sendo enviado agora
  String _screenTitle = 'Verificação do prestador';

  final _vehicleTypeCtrl = TextEditingController();
  final _vehicleModelCtrl = TextEditingController();
  final _vehicleColorCtrl = TextEditingController();
  final _vehiclePlateCtrl = TextEditingController();

  @override
  void initState() {
    super.initState();
    _service = VerificationService(
      tokenProvider: () => context.read<AuthProvider>().token,
    );
    _refresh();
  }

  @override
  void dispose() {
    _service.dispose();
    _vehicleTypeCtrl.dispose();
    _vehicleModelCtrl.dispose();
    _vehicleColorCtrl.dispose();
    _vehiclePlateCtrl.dispose();
    super.dispose();
  }

  Future<void> _refresh() async {
    setState(() {
      _loading = true;
      _error = null;
    });
    try {
      final status = await _service.getStatus();
      if (!mounted) return;
      setState(() {
        _status = status;
        if (status.vehicle != null) {
          if (_vehicleTypeCtrl.text.isEmpty)
            _vehicleTypeCtrl.text = status.vehicle!['vehicleType'] ?? '';
          if (_vehicleModelCtrl.text.isEmpty)
            _vehicleModelCtrl.text = status.vehicle!['vehicleModel'] ?? '';
          if (_vehicleColorCtrl.text.isEmpty)
            _vehicleColorCtrl.text = status.vehicle!['vehicleColor'] ?? '';
          if (_vehiclePlateCtrl.text.isEmpty)
            _vehiclePlateCtrl.text = status.vehicle!['vehiclePlate'] ?? '';
        }
      });
    } catch (e) {
      if (!mounted) return;
      setState(() => _error = e.toString().replaceFirst('Exception: ', ''));
    } finally {
      if (mounted) setState(() => _loading = false);
    }
  }

  Future<void> _uploadAsset(String type) async {
    setState(() {
      _working = true;
      _assetBusy = type;
      _error = null;
    });
    try {
      final isVideo = _assets.any((a) => a.type == type && a.isVideo);
      final XFile? file = isVideo
          ? await _picker.pickVideo(source: ImageSource.gallery)
          : await _picker.pickImage(
              source: ImageSource.gallery,
              imageQuality: 85,
            );
      if (file == null) {
        return;
      }

      final contentType = file.mimeType?.isNotEmpty == true
          ? file.mimeType!
          : (isVideo ? 'video/mp4' : 'image/jpeg');
      final sizeBytes = await file.length();
      if (sizeBytes <= 0) {
        throw Exception('Arquivo vazio');
      }

      final upload = await _service.presignAsset(
        type: type,
        contentType: contentType,
        sizeBytes: sizeBytes,
      );
      await _service.uploadToS3(
        uploadUrl: upload.uploadUrl,
        contentType: contentType,
        bytes: file.openRead(),
      );
      await _refresh();
    } catch (e) {
      if (!mounted) {
        return;
      }
      setState(() => _error = e.toString().replaceFirst('Exception: ', ''));
    } finally {
      if (mounted) {
        setState(() {
          _working = false;
          _assetBusy = null;
        });
      }
    }
  }

  void _applyVehicleValues(Map<String, dynamic> values) {
    if (values['vehicleType'] is String) {
      _vehicleTypeCtrl.text = values['vehicleType'] as String;
    }
    if (values['vehicleModel'] is String) {
      _vehicleModelCtrl.text = values['vehicleModel'] as String;
    }
    if (values['vehicleColor'] is String) {
      _vehicleColorCtrl.text = values['vehicleColor'] as String;
    }
    if (values['vehiclePlate'] is String) {
      _vehiclePlateCtrl.text = values['vehiclePlate'] as String;
    }
  }

  Future<void> _saveVehicle() async {
    setState(() {
      _working = true;
      _error = null;
    });
    try {
      await _service.updateProviderVehicle(
        vehicleType: _vehicleTypeCtrl.text.trim().isEmpty
            ? null
            : _vehicleTypeCtrl.text.trim(),
        vehicleModel: _vehicleModelCtrl.text.trim().isEmpty
            ? null
            : _vehicleModelCtrl.text.trim(),
        vehicleColor: _vehicleColorCtrl.text.trim().isEmpty
            ? null
            : _vehicleColorCtrl.text.trim(),
        vehiclePlate: _vehiclePlateCtrl.text.trim().isEmpty
            ? null
            : _vehiclePlateCtrl.text.trim(),
      );
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Dados do veículo salvos ✓')),
      );
    } catch (e) {
      if (!mounted) return;
      setState(() => _error = e.toString().replaceFirst('Exception: ', ''));
    } finally {
      if (mounted) setState(() => _working = false);
    }
  }

  Future<void> _submit() async {
    setState(() {
      _working = true;
      _error = null;
    });
    try {
      await _service.updateProviderVehicle(
        vehicleType: _vehicleTypeCtrl.text.trim().isEmpty
            ? null
            : _vehicleTypeCtrl.text.trim(),
        vehicleModel: _vehicleModelCtrl.text.trim().isEmpty
            ? null
            : _vehicleModelCtrl.text.trim(),
        vehicleColor: _vehicleColorCtrl.text.trim().isEmpty
            ? null
            : _vehicleColorCtrl.text.trim(),
        vehiclePlate: _vehiclePlateCtrl.text.trim().isEmpty
            ? null
            : _vehiclePlateCtrl.text.trim(),
      );
      await _service.submitProvider();
      if (!mounted) return;
      ScaffoldMessenger.of(
        context,
      ).showSnackBar(const SnackBar(content: Text('Enviado para análise ✓')));
      await _refresh();
    } catch (e) {
      if (!mounted) return;
      setState(() => _error = e.toString().replaceFirst('Exception: ', ''));
    } finally {
      if (mounted) setState(() => _working = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final uploadedTypes = _status?.assetTypes ?? const <String>[];
    final allUploaded = _assets.every((a) => uploadedTypes.contains(a.type));

    return Scaffold(
      appBar: AppBar(title: Text(_screenTitle)),
      body: ScreenLayoutBody(
        screenKey: 'provider_verification',
        tokenProvider: () => context.read<AuthProvider>().token,
        renderScreenTitle: false,
        onLayoutLoaded: (layout) {
          final title = layout.screenTitle;
          if (mounted && title != null && title != _screenTitle) {
            setState(() => _screenTitle = title);
          }
        },
        controllers: {
          'vehicleType': _vehicleTypeCtrl,
          'vehicleModel': _vehicleModelCtrl,
          'vehicleColor': _vehicleColorCtrl,
          'vehiclePlate': _vehiclePlateCtrl,
        },
        actions: {
          'verification.provider.upload': (values) async {
            final type = values['assetType']?.toString();
            if (type == null || !_assets.any((asset) => asset.type == type)) {
              throw Exception('Escolha um tipo de documento válido.');
            }
            await _uploadAsset(type);
          },
          'verification.provider.save_vehicle': (values) async {
            _applyVehicleValues(values);
            await _saveVehicle();
          },
          'verification.provider.submit': (values) async {
            _applyVehicleValues(values);
            await _submit();
          },
          'navigation.provider.home': (_) async => context.go('/provider/home'),
        },
        child: SafeArea(
          child: SingleChildScrollView(
            padding: const EdgeInsets.fromLTRB(20, 8, 20, 32),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                _StatusHero(status: _status, loading: _loading),
                const SizedBox(height: 18),
                const _SectionHeader(
                  icon: Icons.directions_car_filled_rounded,
                  title: 'Dados do veículo',
                  subtitle:
                      'Tipo, modelo, cor e placa para conferência nos arquivos.',
                ),
                const SizedBox(height: 12),
                SoftCard(
                  child: Column(
                    children: [
                      DropdownButtonFormField<String>(
                        initialValue: _vehicleTypeCtrl.text.isEmpty
                            ? null
                            : _vehicleTypeCtrl.text,
                        decoration: const InputDecoration(
                          labelText: 'Tipo de veículo',
                          prefixIcon: Icon(
                            Icons.directions_car_filled_outlined,
                          ),
                        ),
                        items: const [
                          DropdownMenuItem(
                            value: 'carro',
                            child: Text('Carro'),
                          ),
                          DropdownMenuItem(value: 'moto', child: Text('Moto')),
                        ],
                        onChanged: (v) =>
                            setState(() => _vehicleTypeCtrl.text = v ?? ''),
                      ),
                      const SizedBox(height: 12),
                      _vehField(
                        _vehicleModelCtrl,
                        'Modelo (ex.: Onix 2022)',
                        Icons.model_training_rounded,
                      ),
                      const SizedBox(height: 12),
                      _vehField(
                        _vehicleColorCtrl,
                        'Cor',
                        Icons.palette_outlined,
                      ),
                      const SizedBox(height: 12),
                      _vehField(_vehiclePlateCtrl, 'Placa', Icons.pin_rounded),
                      const SizedBox(height: 14),
                      OutlinedButton.icon(
                        onPressed: _working ? null : _saveVehicle,
                        icon: const Icon(Icons.save_outlined),
                        label: const Text('Salvar dados do veículo'),
                      ),
                    ],
                  ),
                ),
                const SizedBox(height: 18),
                const _SectionHeader(
                  icon: Icons.badge_outlined,
                  title: 'Documentos e veículo',
                  subtitle:
                      'Fotos + vídeo enviados direto ao armazenamento privado '
                      '(AWS S3 — não ficam no app). Vídeo: circule o carro '
                      'mostrando lataria, pneus e interior.',
                ),
                const SizedBox(height: 12),
                for (var i = 0; i < _assets.length; i++) ...[
                  _AssetTile(
                    label: _assets[i].label,
                    helper: _assets[i].helper,
                    icon: _assets[i].isVideo
                        ? Icons.videocam_rounded
                        : Icons.image_outlined,
                    uploaded: uploadedTypes.contains(_assets[i].type),
                    busy: _assetBusy == _assets[i].type,
                    onUpload: () => _uploadAsset(_assets[i].type),
                  ),
                  if (i < _assets.length - 1) const SizedBox(height: 10),
                ],
                const SizedBox(height: 18),
                if (_error != null)
                  Padding(
                    padding: const EdgeInsets.only(bottom: 12),
                    child: Text(
                      _error!,
                      style: TextStyle(
                        color: Colors.red.shade700,
                        fontSize: 13,
                      ),
                    ),
                  ),
                _working
                    ? const Center(
                        child: Padding(
                          padding: EdgeInsets.all(16),
                          child: CircularProgressIndicator(),
                        ),
                      )
                    : FilledButton.icon(
                        onPressed:
                            _status?.isApproved == true || allUploaded == false
                            ? null
                            : _submit,
                        style: FilledButton.styleFrom(
                          backgroundColor: BrandColors.primary,
                          minimumSize: const Size.fromHeight(54),
                        ),
                        icon: const Icon(Icons.send_rounded),
                        label: Text(
                          _status?.isApproved == true
                              ? 'Verificação aprovada ✓'
                              : _status?.isPending == true
                              ? 'Em análise — aguarde'
                              : 'Enviar para análise',
                        ),
                      ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

Widget _vehField(TextEditingController ctrl, String label, IconData icon) {
  return TextField(
    controller: ctrl,
    decoration: InputDecoration(labelText: label, prefixIcon: Icon(icon)),
  );
}

class _StatusHero extends StatelessWidget {
  const _StatusHero({this.status, this.loading = false});

  final VerificationStatusInfo? status;
  final bool loading;

  @override
  Widget build(BuildContext context) {
    if (loading) {
      return const Center(
        child: Padding(
          padding: EdgeInsets.all(14),
          child: CircularProgressIndicator(strokeWidth: 3),
        ),
      );
    }
    final (IconData, Color, String, String) hero = switch (status?.status) {
      'APPROVED' => (
        Icons.verified_rounded,
        BrandColors.success,
        'Verificado ✓',
        'Seu perfil de prestador está aprovado.',
      ),
      'IN_REVIEW' => (
        Icons.manage_search_rounded,
        BrandColors.primary,
        'Em revisão manual',
        'Estamos revisando seus documentos e o vídeo do carro.',
      ),
      'REJECTED' => (
        Icons.error_rounded,
        Colors.red.shade700,
        'Não aprovado',
        status?.rejectionReason ??
            'Reenvie os arquivos com as correções indicadas.',
      ),
      _ => (
        Icons.verified_user_rounded,
        BrandColors.secondary,
        'Verifique sua identidade',
        'Documentos + vídeo do carro. Obrigatório para publicar serviços.',
      ),
    };
    return SoftCard(
      child: Row(
        children: [
          Icon(hero.$1, size: 40, color: hero.$2),
          const SizedBox(width: 14),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  hero.$3,
                  style: const TextStyle(
                    fontSize: 17,
                    fontWeight: FontWeight.w800,
                    color: BrandColors.ink,
                  ),
                ),
                const SizedBox(height: 3),
                Text(
                  hero.$4,
                  style: const TextStyle(
                    fontSize: 13,
                    color: BrandColors.muted,
                  ),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

class _SectionHeader extends StatelessWidget {
  const _SectionHeader({
    required this.icon,
    required this.title,
    required this.subtitle,
  });

  final IconData icon;
  final String title;
  final String subtitle;

  @override
  Widget build(BuildContext context) {
    return Row(
      crossAxisAlignment: CrossAxisAlignment.center,
      children: [
        Container(
          width: 40,
          height: 40,
          decoration: const BoxDecoration(
            color: BrandColors.primaryContainer,
            shape: BoxShape.circle,
          ),
          child: Icon(icon, size: 21, color: BrandColors.primary),
        ),
        const SizedBox(width: 12),
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                title,
                style: const TextStyle(
                  fontSize: 15.5,
                  fontWeight: FontWeight.w800,
                  color: BrandColors.ink,
                ),
              ),
              const SizedBox(height: 2),
              Text(
                subtitle,
                style: const TextStyle(
                  fontSize: 12.5,
                  color: BrandColors.muted,
                ),
              ),
            ],
          ),
        ),
      ],
    );
  }
}

class _AssetTile extends StatelessWidget {
  const _AssetTile({
    required this.label,
    required this.helper,
    required this.icon,
    this.uploaded = false,
    this.busy = false,
    this.onUpload,
  });

  final String label;
  final String helper;
  final IconData icon;
  final bool uploaded;
  final bool busy;
  final VoidCallback? onUpload;

  @override
  Widget build(BuildContext context) {
    return SoftCard(
      child: Row(
        children: [
          Container(
            width: 42,
            height: 42,
            decoration: BoxDecoration(
              color: uploaded
                  ? Colors.green.shade100
                  : BrandColors.primaryContainer,
              shape: BoxShape.circle,
            ),
            child: Icon(
              uploaded ? Icons.check_circle_rounded : icon,
              size: 22,
              color: uploaded ? BrandColors.success : BrandColors.primary,
            ),
          ),
          const SizedBox(width: 12),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  label,
                  style: const TextStyle(
                    fontSize: 14.5,
                    fontWeight: FontWeight.w700,
                    color: BrandColors.ink,
                  ),
                ),
                const SizedBox(height: 2),
                Text(
                  uploaded ? 'Enviado ✓' : helper,
                  style: const TextStyle(
                    fontSize: 12.5,
                    color: BrandColors.muted,
                  ),
                ),
              ],
            ),
          ),
          SizedBox(
            width: 96,
            height: 40,
            child: busy
                ? Center(child: CircularProgressIndicator(strokeWidth: 2.5))
                : OutlinedButton(
                    onPressed: onUpload,
                    child: Text(uploaded ? 'Refazer' : 'Enviar'),
                  ),
          ),
        ],
      ),
    );
  }
}
```

## File: lib/services/active_service_storage.dart
```dart
import 'package:shared_preferences/shared_preferences.dart';

class ActiveServiceStorage {
  static const _keyPrefix = 'active_service_id_';

  static Future<void> save(String userId, String serviceId) async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.setString('$_keyPrefix$userId', serviceId);
  }

  static Future<String?> read(String userId) async {
    final prefs = await SharedPreferences.getInstance();
    return prefs.getString('$_keyPrefix$userId');
  }

  static Future<void> clear(String userId) async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.remove('$_keyPrefix$userId');
  }
}
```

## File: lib/services/api_client.dart
```dart
import 'dart:convert';
import 'package:http/http.dart' as http;
import '../constants/api_config.dart';
import '../utils/app_logger.dart';

class ApiClient {
  static const String _tag = 'ApiClient';
  final http.Client _client;
  final String? Function()? _tokenProvider;

  ApiClient(this._client, {this._tokenProvider});

  Map<String, String> get _headers {
    final token = _tokenProvider?.call();
    return {
      'Content-Type': 'application/json',
      if (token != null && token.isNotEmpty) 'Authorization': 'Bearer $token',
    };
  }

  Map<String, dynamic>? _safeBody(Map<String, dynamic>? body) {
    if (body == null) return null;
    return body.map(
      (key, value) => MapEntry(
        key,
        RegExp(
              r'password|token|secret|authorization',
              caseSensitive: false,
            ).hasMatch(key)
            ? '[REDACTED]'
            : value,
      ),
    );
  }

  /// Executa a requisição com log verboso: método, URL, latência,
  /// status e body (completo em caso de erro, truncado em sucesso no modo debug).
  Future<http.Response> _send(
    String method,
    String path,
    Future<http.Response> Function(Uri, {Object? body}) fn, {
    Map<String, dynamic>? body,
  }) {
    final url = '${ApiConfig.baseUrl}$path';
    final sw = Stopwatch()..start();
    final safeBody = _safeBody(body);
    AppLogger.debug(
      _tag,
      '→ $method $url ${safeBody != null ? 'body=$safeBody' : ''}',
    );

    return fn(Uri.parse(url), body: body != null ? jsonEncode(body) : null)
        .then((resp) {
          sw.stop();
          final ms = sw.elapsedMilliseconds;
          if (resp.statusCode >= 400) {
            AppLogger.error(
              _tag,
              '← $method $url → ${resp.statusCode} (${ms}ms)',
            );
          } else {
            AppLogger.debug(
              _tag,
              '← $method $url → ${resp.statusCode} (${ms}ms)',
            );
          }
          return resp;
        })
        .catchError((e, stack) {
          sw.stop();
          AppLogger.error(
            _tag,
            '← $method $url → EXCEÇÃO após ${sw.elapsedMilliseconds}ms',
            error: e,
            stack: stack,
          );
          throw e;
        });
  }

  Future<http.Response> get(String path) =>
      _send('GET', path, (uri, {body}) => _client.get(uri, headers: _headers));

  Future<http.Response> post(String path, {Map<String, dynamic>? body}) =>
      _send(
        'POST',
        path,
        (uri, {body}) => _client.post(uri, headers: _headers, body: body),
        body: body,
      );

  Future<http.Response> patch(String path, {Map<String, dynamic>? body}) =>
      _send(
        'PATCH',
        path,
        (uri, {body}) => _client.patch(uri, headers: _headers, body: body),
        body: body,
      );

  Future<http.Response> put(String path, {Map<String, dynamic>? body}) => _send(
    'PUT',
    path,
    (uri, {body}) => _client.put(uri, headers: _headers, body: body),
    body: body,
  );

  Future<http.Response> delete(String path) => _send(
    'DELETE',
    path,
    (uri, {body}) => _client.delete(uri, headers: _headers),
  );
}
```

## File: lib/services/auth_service.dart
```dart
import 'dart:convert';

import 'package:http/http.dart' as http;
import 'package:shared_preferences/shared_preferences.dart';

import '../constants/api_config.dart';
import '../models/user_model.dart';

class AuthService {
  final SharedPreferences _prefs;
  static const _tokenKey = 'cloudflare_auth_token';

  AuthService(this._prefs);

  String? get token => _prefs.getString(_tokenKey);

  User? get user {
    final value = _prefs.getString('auth_user');
    if (value == null) return null;
    try { return User.fromJson(Map<String, dynamic>.from(jsonDecode(value))); } catch (_) { return null; }
  }

  Future<Map<String, dynamic>> _request(String method, String path, [Map<String, dynamic>? body]) async {
    final headers = <String, String>{'Content-Type': 'application/json'};
    if (token != null) headers['Authorization'] = 'Bearer $token';
    final uri = Uri.parse('${ApiConfig.baseUrl}$path');
    final payload = jsonEncode(body ?? {});
    final response = switch (method) {
      'GET' => await http.get(uri, headers: headers),
      'PATCH' => await http.patch(uri, headers: headers, body: payload),
      _ => await http.post(uri, headers: headers, body: payload),
    };
    final decoded = response.body.isEmpty ? <String, dynamic>{} : jsonDecode(response.body);
    if (response.statusCode < 200 || response.statusCode >= 300) {
      throw Exception(decoded is Map && decoded['error'] != null ? decoded['error'] : 'Falha de comunicação com o backend');
    }
    return Map<String, dynamic>.from(decoded as Map);
  }

  Future<User> register({required String name, required String phone, required String email, required String password}) async {
    final data = await _request('POST', '/auth/register', {'name': name.trim(), 'phone': phone.trim(), 'email': email.trim(), 'password': password});
    return _save(data);
  }

  Future<User> login({required String identifier, required String password}) async {
    if (!identifier.contains('@')) throw Exception('Use o e-mail para entrar');
    final data = await _request('POST', '/auth/login', {'email': identifier.trim(), 'password': password});
    return _save(data);
  }

  Future<User?> loadCurrentUser() async {
    if (token == null) return null;
    try { return _save(await _request('GET', '/users/me')); } catch (_) { await logout(); return null; }
  }

  Future<User> updateProfile({required String name, String? phone, String? email}) async {
    final data = await _request('PATCH', '/users/me', {'name': name, if (phone != null) 'phone': phone, if (email != null) 'email': email});
    return _save(data);
  }

  Future<void> updateFcmToken(String value) async => _request('PATCH', '/users/me', {'fcmToken': value});
  Future<void> clearFcmToken() async => _request('PATCH', '/users/me', {'fcmToken': null});
  Future<void> becomeProvider() async { await _request('POST', '/providers/become'); }
  Future<void> changePassword({required String currentPassword, required String newPassword}) => throw UnsupportedError('Troca de senha será disponibilizada na próxima versão');
  Future<void> deleteAccount(String password) => throw UnsupportedError('Exclusão de conta requer fluxo administrativo');
  Future<User> loginWithGoogle({required String googleId, required String email, required String name, String? avatarUrl}) => throw UnsupportedError('OAuth Google ainda não está habilitado no Worker');
  Future<User> loginWithApple({required String appleId, required String email, required String name}) => throw UnsupportedError('OAuth Apple ainda não está habilitado no Worker');

  Future<void> logout() async { await _prefs.remove(_tokenKey); await _prefs.remove('auth_user'); }

  Future<User> _save(Map<String, dynamic> data) async {
    if (data['token'] != null) await _prefs.setString(_tokenKey, data['token'] as String);
    final raw = data['user'] ?? data;
    final user = User.fromJson(Map<String, dynamic>.from(raw as Map));
    await _prefs.setString('auth_user', jsonEncode(user.toJson()));
    return user;
  }
}
```

## File: lib/services/face_liveness_native.dart
```dart
import 'package:flutter/foundation.dart' show kIsWeb;
import 'package:flutter/services.dart';

import 'verification_service.dart';

/// Ponte para o SDK nativo oficial da AWS Rekognition Face Liveness.
///
/// A captura de liveness NUNCA é substituída por uma selfie simples: ou o
/// desafio oficial (anti-spoofing) roda no dispositivo, ou o fluxo permanece
/// "pendente" com mensagem clara. Em Web/desktop não há suporte nativo.
class FaceLivenessNative {
  static const MethodChannel _channel =
      MethodChannel('com.velodireto.app/face_liveness');

  /// Indica se o desafio nativo está disponível (Android/iOS com SDK embutido).
  static Future<bool> isSupported() async {
    if (kIsWeb) return false;
    try {
      final supported = await _channel.invokeMethod<bool>('isSupported');
      return supported ?? false;
    } on MissingPluginException {
      return false;
    } on PlatformException {
      return false;
    }
  }

  /// Inicia o desafio de liveness com a sessão criada no backend (Rekognition).
  ///
  /// Lança [FaceLivenessUnavailableException] quando o SDK nativo não está
  /// configurado no app (ex.: falta de credenciais Cognito/IAM no dispositivo).
  static Future<void> start({
    required String sessionId,
    required TemporaryAwsCredentials credentials,
  }) async {
    if (kIsWeb) {
      throw const FaceLivenessUnavailableException(
        'Verificação facial por liveness está disponível apenas no app Android/iOS.',
      );
    }
    try {
      await _channel.invokeMethod<void>('start', {
        'sessionId': sessionId,
        'accessKeyId': credentials.accessKeyId,
        'secretAccessKey': credentials.secretAccessKey,
        'sessionToken': credentials.sessionToken,
        'region': credentials.region,
      });
    } on MissingPluginException {
      throw const FaceLivenessUnavailableException(
        'SDK nativo de liveness não está embutido nesta build.',
      );
    } on PlatformException catch (e) {
      if (e.code == 'unavailable') {
        throw FaceLivenessUnavailableException(e.message ?? 'Liveness indisponível');
      }
      rethrow;
    }
  }
}

/// Erro de indisponibilidade do SDK nativo (não é falha de rede do usuário).
class FaceLivenessUnavailableException implements Exception {
  final String message;
  const FaceLivenessUnavailableException(this.message);

  @override
  String toString() => message;
}
```

## File: lib/services/fare_calculator.dart
```dart
import 'dart:math' as math;
import 'maps_service.dart';

class FareEstimate {
  final double distanceKm;
  final double durationMinutes;
  final double price;
  final double platformFee;
  final double estimatedFuelCost;
  final double netDriverProfit;

  const FareEstimate({
    required this.distanceKm,
    required this.durationMinutes,
    required this.price,
    required this.platformFee,
    required this.estimatedFuelCost,
    required this.netDriverProfit,
  });
}

/// Calculadora de tarifa padrão Uber / 99 com detalhamento de custos e lucro líquido para o prestador.
class FareCalculator {
  // Configurações Carro
  static const double baseCar = 5.50;
  static const double perKmCar = 2.20;
  static const double perMinCar = 0.30;
  static const double minFareCar = 9.50;

  // Configurações Moto
  static const double baseMoto = 3.80;
  static const double perKmMoto = 1.40;
  static const double perMinMoto = 0.18;
  static const double minFareMoto = 6.50;

  // Taxa da plataforma (2.5%)
  static const double platformFeeRate = 0.025;

  // Estimativa de combustível (R$ 5,80/L, consumo médio 12 km/L no carro e 35 km/L na moto)
  static const double fuelPricePerLiter = 5.80;

  static FareEstimate calculate({
    required PlaceLocation origin,
    required PlaceLocation destination,
    required String category,
    List<MapPoint> route = const [],
    double surgeMultiplier = 1.0,
  }) {
    final distanceKm = route.length > 1
        ? _routeDistance(route)
        : _haversine(origin.lat, origin.lng, destination.lat, destination.lng);

    // Estimativa de tempo baseada na distância (velocidade média urbana de ~30 km/h)
    final durationMinutes = (distanceKm / 30.0) * 60.0;

    final isMoto = category.toLowerCase() == 'moto';
    final base = isMoto ? baseMoto : baseCar;
    final perKm = isMoto ? perKmMoto : perKmCar;
    final perMin = isMoto ? perMinMoto : perMinCar;
    final minFare = isMoto ? minFareMoto : minFareCar;
    final kmPerLiter = isMoto ? 35.0 : 12.0;

    final rawPrice = (base + (distanceKm * perKm) + (durationMinutes * perMin)) * surgeMultiplier;
    final finalPrice = math.max(minFare, rawPrice);

    final platformFee = finalPrice * platformFeeRate;
    final estimatedFuelCost = (distanceKm / kmPerLiter) * fuelPricePerLiter;
    final netDriverProfit = math.max(0.0, finalPrice - platformFee - estimatedFuelCost);

    return FareEstimate(
      distanceKm: distanceKm,
      durationMinutes: durationMinutes,
      price: finalPrice,
      platformFee: platformFee,
      estimatedFuelCost: estimatedFuelCost,
      netDriverProfit: netDriverProfit,
    );
  }

  static double _routeDistance(List<MapPoint> route) {
    var total = 0.0;
    for (var i = 1; i < route.length; i++) {
      total += _haversine(
        route[i - 1].lat,
        route[i - 1].lng,
        route[i].lat,
        route[i].lng,
      );
    }
    return total;
  }

  static double _haversine(double lat1, double lng1, double lat2, double lng2) {
    const earthRadiusKm = 6371.0;
    final dLat = _radians(lat2 - lat1);
    final dLng = _radians(lng2 - lng1);
    final a =
        math.pow(math.sin(dLat / 2), 2) +
        math.pow(math.sin(dLng / 2), 2) *
            math.cos(_radians(lat1)) *
            math.cos(_radians(lat2));
    return 2 * earthRadiusKm * math.asin(math.sqrt(a));
  }

  static double _radians(double degrees) => degrees * math.pi / 180;
}
```

## File: lib/services/food_service.dart
```dart
import 'dart:convert';
import 'package:http/http.dart' as http;
import '../constants/api_config.dart';

const foodCategories = <String, String>{
  '': 'Todos',
  'pizza': 'Pizzarias',
  'burger': 'Hamburguerias',
  'espetinho': 'Espetinhos',
  'acai': 'Açaí',
  'ice_cream': 'Sorveterias',
  'fast_food': 'Lanchonetes',
  'restaurant': 'Restaurantes',
  'cafe': 'Cafeterias',
  'bakery': 'Padarias',
  'pub': 'Bares',
  'food_court': 'Praças de alimentação',
};

class FoodPlace {
  final Map<String, dynamic> data;
  FoodPlace.fromJson(this.data);
  String get name => data['name'] as String;
  String get categoryKey => data['category'] as String? ?? '';
  String get category => foodCategories[categoryKey] ?? 'Alimentação';
  String? text(String key) => data[key] as String?;
  double get distanceKm => (data['distanceKm'] as num).toDouble();
  String get distanceLabel => distanceKm < 1
      ? '${(distanceKm * 1000).round()} m'
      : '${distanceKm.toStringAsFixed(1).replaceAll('.', ',')} km';
}

class FoodService {
  FoodService({required this.tokenProvider, http.Client? client})
    : _client = client ?? http.Client();
  final String? Function() tokenProvider;
  final http.Client _client;

  Future<List<FoodPlace>> nearby({
    required double lat,
    required double lng,
    String category = '',
    String query = '',
  }) async {
    final token = tokenProvider();
    if (token == null || token.isEmpty) {
      throw Exception('Entre novamente para consultar.');
    }
    final uri = Uri.parse('${ApiConfig.baseUrl}/food/nearby').replace(
      queryParameters: {
        'lat': '$lat',
        'lng': '$lng',
        'radiusKm': '30',
        'q': query.trim(),
        if (category.isNotEmpty) 'category': category,
      },
    );
    final response = await _client
        .get(uri, headers: {'Authorization': 'Bearer $token'})
        .timeout(const Duration(seconds: 20));
    if (response.statusCode != 200) {
      throw Exception('Não foi possível carregar os estabelecimentos.');
    }
    return (jsonDecode(utf8.decode(response.bodyBytes)) as List)
        .map((e) => FoodPlace.fromJson(e as Map<String, dynamic>))
        .toList();
  }

  void dispose() => _client.close();
}
```

## File: lib/services/layout_service.dart
```dart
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
        'mapFlex': 5,
        'cardFlex': 1,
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
```

## File: lib/services/learning_service.dart
```dart
import 'dart:convert';

import 'package:http/http.dart' as http;

import '../constants/api_config.dart';
import '../utils/app_logger.dart';

typedef LearningTokenProvider = String? Function();

class LearningService {
  LearningService._();

  static final LearningService instance = LearningService._();

  static const Duration _timeout = Duration(seconds: 10);

  Future<Map<String, String>> _headers(LearningTokenProvider? tokenProvider) async {
    final token = tokenProvider?.call();
    return {
      'Content-Type': 'application/json',
      if (token?.isNotEmpty ?? false) 'Authorization': 'Bearer $token',
    };
  }

  Future<void> sendFeedback({
    required String query,
    String? selectedId,
    required bool useful,
  }) async {
    try {
      final uri = Uri.parse('${ApiConfig.baseUrl}/learning/feedback');
      final payload = <String, dynamic>{
        'query': query,
        'useful': useful,
      };
      if (selectedId != null && selectedId.isNotEmpty) {
        payload['selectedId'] = selectedId;
      }

      final response = await http.post(
        uri,
        headers: {'Content-Type': 'application/json'},
        body: jsonEncode(payload),
      ).timeout(_timeout);

      if (response.statusCode != 204 && response.statusCode != 200) {
        AppLogger.warn(
          'LearningService',
          'Feedback HTTP ${response.statusCode}: ${response.body}',
        );
      }
    } catch (e, s) {
      AppLogger.error('LearningService', 'Falha ao enviar feedback', error: e, stack: s);
    }
  }

  Future<void> registerSelection({
    required String query,
    required String intent,
    required String label,
    LearningTokenProvider? tokenProvider,
  }) async {
    try {
      final uri = Uri.parse('${ApiConfig.baseUrl}/learning/select');
      final response = await http.post(
        uri,
        headers: await _headers(tokenProvider),
        body: jsonEncode({
          'query': query,
          'intent': intent,
          'label': label,
        }),
      ).timeout(_timeout);

      if (response.statusCode != 204 && response.statusCode != 200) {
        AppLogger.warn(
          'LearningService',
          'Select HTTP ${response.statusCode}: ${response.body}',
        );
      }
    } catch (e, s) {
      AppLogger.error(
        'LearningService',
        'Falha ao registrar seleção', error: e, stack: s,
      );
    }
  }

  Future<Map<String, dynamic>?> getIndexStats() async {
    try {
      final uri = Uri.parse('${ApiConfig.baseUrl}/learning/index/stats');
      final response = await http.get(
        uri,
        headers: {'Content-Type': 'application/json'},
      ).timeout(_timeout);

      if (response.statusCode == 200) {
        return jsonDecode(response.body) as Map<String, dynamic>;
      }
      return null;
    } catch (e, s) {
      AppLogger.error(
        'LearningService',
        'Falha ao obter stats', error: e, stack: s,
      );
      return null;
    }
  }

  Future<Map<String, dynamic>?> getTopIndex() async {
    try {
      final uri = Uri.parse('${ApiConfig.baseUrl}/learning/index/top');
      final response = await http.get(
        uri,
        headers: {'Content-Type': 'application/json'},
      ).timeout(_timeout);

      if (response.statusCode == 200) {
        return jsonDecode(response.body) as Map<String, dynamic>;
      }
      return null;
    } catch (e, s) {
      AppLogger.error(
        'LearningService',
        'Falha ao obter índice', error: e, stack: s,
      );
      return null;
    }
  }

  Future<void> retrainModel() async {
    try {
      final uri = Uri.parse('${ApiConfig.baseUrl}/learning/retrain');
      final response = await http.post(
        uri,
        headers: {'Content-Type': 'application/json'},
      ).timeout(_timeout);

      if (response.statusCode != 200) {
        AppLogger.warn(
          'LearningService',
          'Retrain HTTP ${response.statusCode}: ${response.body}',
        );
      } else {
        AppLogger.debug(
          'LearningService',
          'Retrain concluído: ${response.body}',
        );
      }
    } catch (e, s) {
      AppLogger.error(
        'LearningService',
        'Falha ao retreinar modelo', error: e, stack: s,
      );
    }
  }
}
```

## File: lib/services/maps_service.dart
```dart
import 'dart:convert';
import 'dart:math' as math;

import 'package:http/http.dart' as http;

import '../constants/api_config.dart';
import '../utils/app_logger.dart';
import 'fare_calculator.dart';
import 'package:uuid/uuid.dart';


typedef TokenProvider = String? Function();

/// Erro de autenticação ao buscar motoristas próximos: o token expirou ou
/// foi revogado no servidor. Quem chama deve parar o polling e pedir login.
class NearbyDriversAuthError implements Exception {
  const NearbyDriversAuthError();
}

/// Tipo de resultado retornado pelo backend com classificação da IA.
enum PlacePredictionKind { address, place, product, service }

/// Ações disponíveis para cada resultado (construídas pelo backend).
class PredictionActions {
  final bool rideHere;       // Pode pedir corrida até aqui
  final String? whatsapp;    // Link wa.me/<número>
  final String? phone;       // Número para ligar
  final String? orderUrl;    // Link de pedido online
  final String? websiteUrl;  // Site do estabelecimento

  const PredictionActions({
    this.rideHere = false,
    this.whatsapp,
    this.phone,
    this.orderUrl,
    this.websiteUrl,
  });

  factory PredictionActions.fromJson(Map<String, dynamic> json) {
    return PredictionActions(
      rideHere: json['rideHere'] as bool? ?? false,
      whatsapp: json['whatsapp'] as String?,
      phone: json['phone'] as String?,
      orderUrl: json['orderUrl'] as String?,
      websiteUrl: json['websiteUrl'] as String?,
    );
  }

  bool get hasAnyAction =>
      rideHere || whatsapp != null || phone != null || orderUrl != null || websiteUrl != null;
}

/// Modelos simples para os resultados do Google Maps Platform.
class PlacePrediction {
  final String placeId;
  final String description;
  final String? mainText;
  final String? secondaryText;
  final int? distanceMeters;
  final List<String> types;

  /// Classificação da IA: address | place | product | service
  final PlacePredictionKind kind;

  /// Status de funcionamento (null = desconhecido)
  final bool? openNow;

  /// Ações contextuais disponíveis para este resultado
  final PredictionActions actions;

  /// Metadados opcionais (ex: lat/lng de resultado da busca por IA).
  final Map<String, dynamic>? meta;

  const PlacePrediction({
    required this.placeId,
    required this.description,
    this.mainText,
    this.secondaryText,
    this.distanceMeters,
    this.types = const [],
    this.kind = PlacePredictionKind.address,
    this.openNow,
    this.actions = const PredictionActions(),
    this.meta,
  });

  factory PlacePrediction.fromJson(Map<String, dynamic> json) {
    final metaMap = json['meta'] is Map
        ? Map<String, dynamic>.from(json['meta'] as Map)
        : null;
    final rawKind = metaMap?['kind'] as String? ?? 'address';
    final kind = switch (rawKind) {
      'place'   => PlacePredictionKind.place,
      'product' => PlacePredictionKind.product,
      'service' => PlacePredictionKind.service,
      _         => PlacePredictionKind.address,
    };
    return PlacePrediction(
      placeId: json['place_id'] as String,
      description: json['description'] as String,
      mainText:
          (json['structured_formatting'] as Map?)?['main_text'] as String?,
      secondaryText:
          (json['structured_formatting'] as Map?)?['secondary_text'] as String?,
      distanceMeters: (json['distance_meters'] as num?)?.round(),
      types: (json['types'] as List? ?? const []).whereType<String>().toList(),
      kind: kind,
      openNow: metaMap?['openNow'] as bool?,
      actions: json['actions'] is Map
          ? PredictionActions.fromJson(
              Map<String, dynamic>.from(json['actions'] as Map))
          : const PredictionActions(),
      meta: metaMap,
    );
  }

  /// Coordenadas fornecidas pelo provedor, sem resolver seu ID em outro serviço.
  PlaceLocation? get location {
    final lat = meta?['lat'];
    final lng = meta?['lng'];
    if (lat is! num || lng is! num ||
        !lat.isFinite || !lng.isFinite ||
        lat.abs() > 90 || lng.abs() > 180) {
      return null;
    }
    return PlaceLocation(
      lat: lat.toDouble(),
      lng: lng.toDouble(),
      formattedAddress: description,
    );
  }

  String get category {
    if (types.any((type) => type.contains('restaurant') || type == 'food')) {
      return 'Restaurante';
    }
    if (types.any((type) => type.contains('pharmacy'))) return 'Farmácia';
    if (types.any((type) => type.contains('hospital') || type == 'doctor')) {
      return 'Saúde';
    }
    if (types.any(
      (type) =>
          type.contains('supermarket') || type == 'grocery_or_supermarket',
    )) {
      return 'Mercado';
    }
    if (types.any((type) => type.contains('bank') || type.contains('store'))) {
      return 'Comércio';
    }
    return '';
  }

  String get distanceLabel {

    final meters = distanceMeters;
    if (meters == null) return '';
    if (meters < 1000) return '${meters}m';
    return '${(meters / 1000).toStringAsFixed(1).replaceAll('.', ',')} km';
  }

  int? get durationMinutes {
    final meters = distanceMeters;
    if (meters == null || meters <= 0) return null;
    final km = meters / 1000.0;
    // Média de velocidade urbana no trânsito de Imperatriz (~30 km/h) + 2 min embarque/sinais
    return math.max(2, ((km / 30.0) * 60).round() + 2);
  }

  String get durationLabel {
    final mins = durationMinutes;
    if (mins == null) return '';
    if (mins >= 60) {
      final hours = mins ~/ 60;
      final remMins = mins % 60;
      return remMins > 0 ? '~${hours}h ${remMins}min' : '~${hours}h';
    }
    return '~$mins min';
  }

  /// Ícone e cor do status de abertura para exibição no card.
  String? get openStatusLabel {
    if (openNow == null) return null;
    return openNow! ? 'Aberto agora' : 'Fechado';
  }

  String get metaLabel {
    final parts = [
      if (category.isNotEmpty) category,
      if (distanceLabel.isNotEmpty) distanceLabel,
      if (durationLabel.isNotEmpty) durationLabel,
    ];
    return parts.join('  •  ');
  }


  String fareLabel({required bool motorcycle}) {
    final km = (distanceMeters ?? 0) / 1000.0;
    // FareCalculator trabalha com graus geográficos. O código anterior
    // passava `km` como latitude, transformando 3 km em milhares de km e
    // gerando tarifas absurdamente altas nos cards do autocomplete.
    final destinationLat = km / 111.32;
    final estimate = FareCalculator.calculate(
      origin: const PlaceLocation(lat: 0, lng: 0),
      destination: PlaceLocation(lat: destinationLat, lng: 0),
      category: motorcycle ? 'moto' : 'carro',
      route: [
        const MapPoint(0, 0),
        MapPoint(destinationLat, 0),
      ],
    );
    final prefix = distanceMeters == null ? 'a partir de ' : '';
    return '${prefix}R\$ ${estimate.price.toStringAsFixed(2).replaceAll('.', ',')}';
  }
}

class PlaceLocation {
  final double lat;
  final double lng;
  final String? formattedAddress;

  const PlaceLocation({
    required this.lat,
    required this.lng,
    this.formattedAddress,
  });
}

/// Ponto geográfico simples (latitude/longitude).
class MapPoint {
  final double lat;
  final double lng;

  const MapPoint(this.lat, this.lng);
}

class NearbyDriver {
  final String id;
  final String name;
  final String vehicle;
  final double lat;
  final double lng;

  const NearbyDriver({
    required this.id,
    required this.name,
    required this.vehicle,
    required this.lat,
    required this.lng,
  });

  factory NearbyDriver.fromJson(Map<String, dynamic> json) => NearbyDriver(
    id: json['id'] as String,
    name: json['name'] as String? ?? 'Motorista',
    vehicle: json['vehicle'] as String? ?? 'carro',
    lat: (json['lat'] as num).toDouble(),
    lng: (json['lng'] as num).toDouble(),
  );
}

/// Negócio/ponto de interesse real retornado pela Overpass API (OSM).
/// Gratuito, sem chave API.
class PoiResult {
  final String id;
  final String name;
  final String category;
  final String osmType;
  final double lat;
  final double lng;
  final int distanceM;
  final String address;
  final String? phone;
  final String? openingHours;
  final String? website;
  final bool? isOpenNow;

  const PoiResult({
    required this.id,
    required this.name,
    required this.category,
    required this.osmType,
    required this.lat,
    required this.lng,
    required this.distanceM,
    required this.address,
    this.phone,
    this.openingHours,
    this.website,
    this.isOpenNow,
  });

  factory PoiResult.fromJson(Map<String, dynamic> json) => PoiResult(
    id: json['id'] as String,
    name: json['name'] as String,
    category: json['category'] as String? ?? '',
    osmType: json['osmType'] as String? ?? 'place',
    lat: (json['lat'] as num).toDouble(),
    lng: (json['lng'] as num).toDouble(),
    distanceM: (json['distanceM'] as num).round(),
    address: json['address'] as String? ?? '',
    phone: json['phone'] as String?,
    openingHours: json['openingHours'] as String?,
    website: json['website'] as String?,
    isOpenNow: json['isOpenNow'] as bool?,
  );

  String get distanceLabel {
    if (distanceM < 1000) return '${distanceM}m';
    return '${(distanceM / 1000).toStringAsFixed(1).replaceAll('.', ',')} km';
  }

  String get emoji {
    switch (osmType) {
      case 'restaurant': return '🍽️';
      case 'fast_food': return '🍔';
      case 'cafe': return '☕';
      case 'bakery': return '🥖';
      case 'pharmacy': return '💊';
      case 'hospital': return '🏥';
      case 'clinic':
      case 'doctors': return '🩺';
      case 'dentist': return '🦷';
      case 'clothes':
      case 'fashion':
      case 'boutique': return '👗';
      case 'shoes': return '👟';
      case 'supermarket': return '🛒';
      case 'convenience':
      case 'grocery': return '🛍️';
      case 'bank': return '🏦';
      case 'atm': return '💳';
      case 'fuel': return '⛽';
      default: return '📍';
    }
  }
}

/// Serviço de mapas do VeloDireto (custo zero por padrão).
///
/// Toda busca passa pelo backend (`/geo/...`), que usa OpenStreetMap
/// (Nominatim + OSRM) sem chave nem cobrança. O Google Maps é apenas
/// renderização no aparelho (SDK nativo) e fallback de servidor
/// opt-in via `MAPS_PROVIDER=google` no backend.
class MapsService {
  /// Coordenadas do centro de Imperatriz, MA — usadas como fallback
  /// quando a localização real do usuário não está disponível.
  static const double _imperiatrizLat = -5.5266;
  static const double _imperiatrizLng = -47.4777;

  /// Raio padrão de busca em metros (50 km cobre Imperatriz e região).
  static const double defaultSearchRadiusMeters = 50000.0;

  MapsService({http.Client? client, this.tokenProvider})
    : _client = client ?? http.Client();

  final http.Client _client;
  final TokenProvider? tokenProvider;
  String? _searchSession;
  DateTime? _sessionStarted;
  int _sessionRequests = 0;
  DateTime? _nearbyUnavailableUntil;
  bool _nearbyNetworkWarningLogged = false;

  /// Última resposta NLP do backend (salva para o widget consumir após searchPlaces).
  Map<String, dynamic>? _lastNlp;
  Map<String, dynamic>? get lastNlp => _lastNlp;

  String _sessionForSearch() {
    if (_searchSession == null || _sessionRequests >= 49 ||
        DateTime.now().difference(_sessionStarted!).inSeconds >= 170) {
      _searchSession = const Uuid().v4();
      _sessionStarted = DateTime.now();
      _sessionRequests = 0;
    }
    _sessionRequests++;
    return _searchSession!;
  }

  void endSearchSession() {
    _searchSession = null;
    _sessionStarted = null;
    _sessionRequests = 0;
  }

  // As buscas de endereco/rota passam pelo backend OSM (custo zero)
  // e nao exigem chave de servidor no app.
  bool get isConfigured => true;

  Future<List<NearbyDriver>> getNearbyDrivers({
    required double lat,
    required double lng,
  }) async {
    final token = tokenProvider?.call();
    if (token == null || token.isEmpty) return [];
    final unavailableUntil = _nearbyUnavailableUntil;
    if (unavailableUntil != null && DateTime.now().isBefore(unavailableUntil)) {
      return [];
    }
    try {
      final response = await _client
          .get(
            Uri.parse('${ApiConfig.baseUrl}/geo/providers/nearby').replace(
              queryParameters: {'lat': '$lat', 'lng': '$lng', 'radiusKm': '10'},
            ),
            headers: {'Authorization': 'Bearer $token'},
          )
          .timeout(const Duration(seconds: 8));
      if (response.statusCode == 401) {
        // Token expirou no servidor (producao): força re-login em vez de
        // repetir a chamada a cada 5s.
        throw const NearbyDriversAuthError();
      }
      if (response.statusCode != 200) {
        AppLogger.warn(
          'MapsService',
          'NearbyDrivers HTTP ${response.statusCode}: ${response.body}',
        );
        return [];
      }
      _nearbyUnavailableUntil = null;
      _nearbyNetworkWarningLogged = false;
      final data = jsonDecode(response.body) as List;
      return data
          .map((item) => NearbyDriver.fromJson(item as Map<String, dynamic>))
          .toList();
    } on NearbyDriversAuthError {
      rethrow;
    } catch (error) {
      _nearbyUnavailableUntil = DateTime.now().add(const Duration(seconds: 30));
      if (!_nearbyNetworkWarningLogged) {
        AppLogger.warn('MapsService', 'NearbyDrivers indisponível; nova tentativa em 30s: $error');
        _nearbyNetworkWarningLogged = true;
      }
      return [];
    }
  }

  /// Autocomplete Mapbox Search Box via backend, com fallback Geocoding.
  /// Resultados temporários; chamadas sujeitas à cobrança da Mapbox.
  Future<List<PlacePrediction>> searchPlaces(
    String input, {
    String? language,
    String? region,
    double? biasLat,
    double? biasLng,
    double radiusMeters = defaultSearchRadiusMeters,
  }) async {
    if (input.trim().length < 3) return [];
    // Usa Imperatriz como fallback quando não há localização real disponível,
    // garantindo que resultados sempre sejam relevantes para a cidade.
    final effectiveLat = biasLat ?? _imperiatrizLat;
    final effectiveLng = biasLng ?? _imperiatrizLng;
    return _searchPlacesOnBackend(
      input,
      language: language,
      region: region,
      biasLat: effectiveLat,
      biasLng: effectiveLng,
      radiusMeters: radiusMeters,
    );
  }

  /// Resolve a seleção com a sessão que produziu a sugestão.
  Future<PlaceLocation?> getPlaceDetails(String placeId, {String? sessionToken}) async {
    try {
      return await _getPlaceDetailsOnBackend(placeId, sessionToken: sessionToken);
    } finally {
      endSearchSession();
    }
  }

  /// Busca negócios reais (restaurantes, farmácias, lojas, etc.) via
  /// Overpass API — 100% gratuita, sem chave API.
  ///
  /// Só retorna resultados quando o texto tem intenção de negócio
  /// detectável (ex: "farmácia", "restaurante", "roupa").
  Future<List<PoiResult>> searchPOIs(
    String input, {
    double? lat,
    double? lng,
    double radiusMeters = defaultSearchRadiusMeters,
  }) async {
    if (input.trim().length < 3) return [];
    final token = tokenProvider?.call();
    if (token == null || token.isEmpty) return [];
    final effectiveLat = lat ?? _imperiatrizLat;
    final effectiveLng = lng ?? _imperiatrizLng;
    try {
      final response = await _client.get(
        Uri.parse('${ApiConfig.baseUrl}/geo/pois').replace(
          queryParameters: {
            'input': input,
            'lat': '$effectiveLat',
            'lng': '$effectiveLng',
            'radius': '${radiusMeters.round()}',
          },
        ),
        headers: {'Authorization': 'Bearer $token'},
      );
      if (response.statusCode != 200) return [];
      final data = jsonDecode(response.body) as Map<String, dynamic>;
      return (data['pois'] as List? ?? [])
          .map((item) => PoiResult.fromJson(item as Map<String, dynamic>))
          .toList();
    } catch (_) {
      return [];
    }
  }

    Future<List<PlacePrediction>> _searchPlacesOnBackend(
    String input, {
    String? language,
    String? region,
    double? biasLat,
    double? biasLng,
    double radiusMeters = defaultSearchRadiusMeters,
  }) async {
    final token = tokenProvider?.call();
    if (token == null || token.isEmpty) return [];
    // Garante que bias e radius são sempre enviados — sem isso o backend
    // retorna resultados de qualquer lugar do Brasil.
    final lat = biasLat ?? _imperiatrizLat;
    final lng = biasLng ?? _imperiatrizLng;

    // Suggestions belong to one session and are never persisted.
    final session = _sessionForSearch();
    final sw = Stopwatch()..start();

    try {
      final response = await _client.get(
        Uri.parse('${ApiConfig.baseUrl}/geo/places/autocomplete').replace(
          queryParameters: {
            'input': input,
            'sessionToken': session,
            'language': language ?? 'pt-BR',
            'region': region ?? 'br',
            'lat': '$lat',
            'lng': '$lng',
            'radius': '${radiusMeters.round()}',
          },
        ),
        headers: {'Authorization': 'Bearer $token'},
      );
      sw.stop();
      if (response.statusCode != 200) {
        AppLogger.warn(
          'SMART_SEARCH',
          'HTTP ${response.statusCode} para query "$input" (${sw.elapsedMilliseconds}ms)',
        );
        return [];
      }
      final data = jsonDecode(response.body) as Map<String, dynamic>;
      final provider = data['provider'] as String? ?? 'desconhecido';
      final isCatalog = provider == 'catalog';
      final providerLabel = isCatalog
          ? '💚 BANCO LOCAL (Custo Zero)'
          : provider == 'google'
              ? '🌐 GOOGLE PLACES API'
              : '🗺️ MAPBOX';

      // Salva o NLP do backend para o widget exibir chip de intenção
      if (data['nlp'] is Map) {
        _lastNlp = Map<String, dynamic>.from(data['nlp'] as Map);
      } else {
        _lastNlp = null;
      }

      // Workers antigos retornam `suggestions`; versões novas retornam
      // `predictions`. Aceitar ambos evita que o autocomplete fique vazio
      // enquanto o worker publicado é atualizado.
      final rawPredictions = data['predictions'] as List?;
      final rawSuggestions = data['suggestions'] as List?;
      final predictionsJson = rawPredictions ?? (rawSuggestions ?? []).map((item) {
        final suggestion = Map<String, dynamic>.from(item as Map);
        return {
          'place_id': 'osm:${suggestion['placeId']}',
          'description': suggestion['description'] ?? '',
          'structured_formatting': {
            'main_text': suggestion['description'] ?? '',
            'secondary_text': '',
          },
          'types': ['geocode'],
          'source': 'mapbox',
          'meta': {
            'lat': suggestion['lat'],
            'lng': suggestion['lng'],
            'kind': 'address',
          },
        };
      }).toList();
      final predictions = predictionsJson
          .map((item) => PlacePrediction.fromJson(item as Map<String, dynamic>))
          .take(10)
          .toList();

      final nlpKind = _lastNlp?['kind'] ?? 'desconhecido';
      final nlpCategory = _lastNlp?['category'] ?? '-';
      final nlpSource = _lastNlp?['source'] ?? '-';

      AppLogger.info(
        'SMART_SEARCH',
        'Query: "$input" | Provedor: $providerLabel | Resultados: ${predictions.length} | NLP: {kind: $nlpKind, cat: $nlpCategory, src: $nlpSource} | Latência: ${sw.elapsedMilliseconds}ms',
      );

      return predictions;
    } catch (error) {
      sw.stop();
      AppLogger.warn(
        'SMART_SEARCH',
        'Falha na busca para "$input" (${sw.elapsedMilliseconds}ms): $error',
      );
      _lastNlp = null;
      return [];
    }
  }

  Future<PlaceLocation?> _getPlaceDetailsOnBackend(String placeId, {String? sessionToken}) async {
    final token = tokenProvider?.call();
    if (token?.isEmpty ?? true) return null;
    try {
      final response = await _client.get(
        Uri.parse('${ApiConfig.baseUrl}/geo/places/details').replace(
          queryParameters: {
            'placeId': placeId,
            if (sessionToken != null && sessionToken.isNotEmpty)
              'sessionToken': sessionToken,
          },
        ),
        headers: {'Authorization': 'Bearer $token'},
      );
      if (response.statusCode != 200) return null;
      final data = jsonDecode(response.body) as Map<String, dynamic>;
      return PlaceLocation(
        lat: (data['lat'] as num).toDouble(),
        lng: (data['lng'] as num).toDouble(),
        formattedAddress: data['address'] as String?,
      );
    } catch (_) {
      return null;
    }
  }

  /// Converte um endereço em coordenadas (Geocoding).
  Future<PlaceLocation?> geocodeAddress(String address) async {
    if (address.trim().isEmpty) return null;
    final predictions = await _searchPlacesOnBackend(address);
    if (predictions.isEmpty) return null;
    final prediction = predictions.first;
    if (prediction.location != null) {
      endSearchSession();
      return prediction.location;
    }
    return getPlaceDetails(prediction.placeId,
        sessionToken: prediction.meta?['sessionToken'] as String?);
  }

  /// Converte coordenadas em endereço (Geocoding reverso).
  Future<String?> reverseGeocode(double lat, double lng) async {
    return _reverseGeocodeOnBackend(lat, lng);
  }

  Future<String?> _reverseGeocodeOnBackend(double lat, double lng) async {
    final token = tokenProvider?.call();
    if (token == null || token.isEmpty) return null;
    try {
      final response = await _client.get(
        Uri.parse(
          '${ApiConfig.baseUrl}/geo/reverse',
        ).replace(queryParameters: {'lat': '$lat', 'lng': '$lng'}),
        headers: {'Authorization': 'Bearer $token'},
      );
      if (response.statusCode != 200) return null;
      final data = jsonDecode(response.body) as Map<String, dynamic>;
      return data['address'] as String?;
    } catch (_) {
      return null;
    }
  }

  /// Busca a rota entre dois pontos (OSRM via backend, custo zero).
  /// Retorna a lista de pontos decodificados da polilinha.
  Future<List<MapPoint>> getRoute({
    required double originLat,
    required double originLng,
    required double destLat,
    required double destLng,
  }) async {
    final token = tokenProvider?.call();
    if (token == null || token.isEmpty) return [];
    try {
      final response = await _client.get(
        Uri.parse('${ApiConfig.baseUrl}/geo/directions').replace(
          queryParameters: {
            'originLat': '$originLat',
            'originLng': '$originLng',
            'destLat': '$destLat',
            'destLng': '$destLng',
          },
        ),
        headers: {'Authorization': 'Bearer $token'},
      );
      if (response.statusCode != 200) {
        AppLogger.warn(
          'MapsService',
          'Directions HTTP ${response.statusCode}: ${response.body}',
        );
        return [];
      }
      final data = jsonDecode(response.body) as Map<String, dynamic>;
      final encoded = data['encoded'] as String?;
      if (encoded != null) return decodePolyline(encoded);
      final points = data['points'] as List?;
      return (points ?? const []).whereType<Map>().map((point) => MapPoint(
        (point['lat'] as num).toDouble(),
        (point['lng'] as num).toDouble(),
      )).toList();
    } catch (_) {
      return [];
    }
  }

  /// Decodifica polilinha (mesmo algoritmo Google/OSRM).
  static List<MapPoint> decodePolyline(String encoded) {
    final points = <MapPoint>[];
    var index = 0;
    var lat = 0;
    var lng = 0;

    while (index < encoded.length) {
      var b = 0;
      var shift = 0;
      var result = 0;
      do {
        b = encoded.codeUnitAt(index++) - 63;
        result |= (b & 0x1f) << shift;
        shift += 5;
      } while (b >= 0x20);
      lat += (result & 1) != 0 ? ~(result >> 1) : (result >> 1);

      shift = 0;
      result = 0;
      do {
        b = encoded.codeUnitAt(index++) - 63;
        result |= (b & 0x1f) << shift;
        shift += 5;
      } while (b >= 0x20);
      lng += (result & 1) != 0 ? ~(result >> 1) : (result >> 1);

      points.add(MapPoint(lat / 1e5, lng / 1e5));
    }

    return points;
  }

  void dispose() {
    _client.close();
  }
}
```

## File: lib/services/navigation_service.dart
```dart
import 'package:flutter/foundation.dart'
    show TargetPlatform, defaultTargetPlatform;
import 'package:shared_preferences/shared_preferences.dart';
import 'package:url_launcher/url_launcher.dart';

enum NavigationApp { inApp, googleMaps, waze, appleMaps, system }

Uri buildNavigationUri({
  required NavigationApp app,
  required double latitude,
  required double longitude,
  required String label,
  TargetPlatform platform = TargetPlatform.android,
}) {
  final destination = '$latitude,$longitude';
  return switch (app) {
    NavigationApp.googleMaps => Uri.https('www.google.com', '/maps/dir/', {
      'api': '1',
      'destination': destination,
      'travelmode': 'driving',
    }),
    NavigationApp.waze => Uri.https('waze.com', '/ul', {
      'll': destination,
      'navigate': 'yes',
    }),
    NavigationApp.appleMaps => Uri.https('maps.apple.com', '/', {
      'daddr': destination,
      'dirflg': 'd',
    }),
    NavigationApp.system =>
      platform == TargetPlatform.iOS
          ? Uri.https('maps.apple.com', '/', {
              'daddr': destination,
              'dirflg': 'd',
            })
          : Uri.parse(
              'geo:$destination?q=$destination(${Uri.encodeComponent(label)})',
            ),
    NavigationApp.inApp => throw ArgumentError.value(
      app,
      'app',
      'In-app navigation does not open an external URL',
    ),
  };
}

class NavigationService {
  static const _preferenceKey = 'driver_navigation_app';

  Future<NavigationApp> preference() async {
    final prefs = await SharedPreferences.getInstance();
    return NavigationApp.values
            .where((app) => app.name == prefs.getString(_preferenceKey))
            .firstOrNull ??
        NavigationApp.inApp;
  }

  Future<void> savePreference(NavigationApp app) async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.setString(_preferenceKey, app.name);
  }

  Future<bool> navigate({
    required NavigationApp app,
    required double latitude,
    required double longitude,
    required String label,
  }) async {
    if (app == NavigationApp.inApp) return true;
    final uri = buildNavigationUri(
      app: app,
      latitude: latitude,
      longitude: longitude,
      label: label,
      platform: defaultTargetPlatform,
    );
    return launchUrl(uri, mode: LaunchMode.externalApplication);
  }
}
```

## File: lib/services/nlp_service.dart
```dart
import 'dart:convert';
import 'dart:async';
import 'dart:math' as math;

import 'package:http/http.dart' as http;

import '../utils/app_logger.dart';
import '../constants/api_config.dart';
import 'maps_service.dart';

/// Resultado da análise NLP da query do usuário.
class NlpAnalysis {
  final String originalQuery;
  final String correctedQuery;
  final String intent;
  final String category;
  final List<String> suggestions;
  final double confidence;
  final List<Map<String, dynamic>> addresses;

  /// Raio (m) usado na busca geolocalizada no backend.
  final double radius;

  const NlpAnalysis({
    required this.originalQuery,
    required this.correctedQuery,
    required this.intent,
    required this.suggestions,
    required this.confidence,
    this.addresses = const [],
    this.category = '',
    this.radius = 0,
  });

  factory NlpAnalysis.fromJson(Map<String, dynamic> json) => NlpAnalysis(
        originalQuery: json['originalQuery'] as String? ?? '',
        correctedQuery: json['correctedQuery'] as String? ?? '',
        intent: json['intent'] as String? ?? '',
        category: json['category'] as String? ?? '',
        suggestions:
            (json['suggestions'] as List? ?? []).whereType<String>().toList(),
        confidence: (json['confidence'] as num?)?.toDouble() ?? 0.0,
        addresses: (json['addresses'] as List? ?? [])
            .whereType<Map>()
            .map((e) => Map<String, dynamic>.from(e))
            .toList(),
        radius: (json['radius'] as num?)?.toDouble() ?? 0,
      );
}

/// Serviço de NLP com Cloudflare AI (Workers AI).
///
/// Usa os endpoints `/api/v1/ai/analyze` e `/api/v1/ai/search` para:
/// 1. Corrigir consultas mal escritas (ex: "sorvete portem" → "sorveteria")
/// 2. Mapear intenções do usuário (ex: "quero sorvete" → categoria "food")
/// 3. Entender contexto em linguagem natural via LLM (Llama 3.2)
/// 4. Retornar endereços REAIS (OpenStreetMap) onde o serviço está disponível
class NlpService {
  NlpService({http.Client? client, this.tokenProvider, this.userLat, this.userLng})
      : _client = client ?? http.Client();

  final http.Client _client;
  final TokenProvider? tokenProvider;

  /// Posição do usuário para ordenar endereços por distância (opcional;
  /// fallback: centro de Imperatriz, MA).
  final double? userLat;
  final double? userLng;

  void dispose() => _client.close();

  static const Duration _timeout = Duration(seconds: 10);

  Map<String, String> _authHeaders() {
    final token = tokenProvider?.call();
    return (token == null || token.isEmpty)
        ? const {}
        : {'Authorization': 'Bearer $token'};
  }

  /// Análise NLP da consulta (correção + intenção) via Cloudflare AI.
  /// Sem token válido o backend responde 401 → cai para análise local.
  Future<NlpAnalysis> analyzeQuery(String query) async {
    try {
      final uri = Uri.parse('${ApiConfig.baseUrl}/ai/analyze')
          .replace(queryParameters: {'q': query});
      final response = await _client
          .get(uri, headers: _authHeaders())
          .timeout(_timeout);

      if (response.statusCode == 200) {
        final data = jsonDecode(response.body) as Map<String, dynamic>;
        return NlpAnalysis.fromJson(data);
      }

      AppLogger.warn('NlpService', 'HTTP ${response.statusCode}: ${response.body}');
      return fallbackAnalysis(query);
    } catch (e, s) {
      AppLogger.error('NlpService', 'Falha ao analisar query', error: e, stack: s);
      return fallbackAnalysis(query);
    }
  }

  /// Busca endereços REAIS onde há o serviço pedido, via IA no backend
  /// (`/ai/search`): LLM classifica a consulta + Overpass/OSM devolve
  /// estabelecimentos reais com coordenadas (nada é inventado pelo modelo).
  ///
  /// `originLat/Lng`: posição do usuário, usada para ordenar por distância.
  Future<List<PlacePrediction>> searchAiPlaces(
    String query, {
    double? originLat,
    double? originLng,
  }) async {
    try {
      final lat = originLat ?? userLat ?? -5.5266;
      final lng = originLng ?? userLng ?? -47.4777;
      final uri = Uri.parse('${ApiConfig.baseUrl}/ai/search')
          .replace(queryParameters: {
        'q': query,
        'lat': '$lat',
        'lng': '$lng',
        'radius': '30000',
      });
      final response = await _client
          .get(uri, headers: _authHeaders())
          .timeout(_timeout);

      if (response.statusCode != 200) {
        AppLogger.warn(
            'NlpService', 'Search HTTP ${response.statusCode}: ${response.body}');
        return [];
      }

      final data = jsonDecode(response.body) as Map<String, dynamic>;
      final addresses = (data['addresses'] as List? ?? [])
          .whereType<Map>()
          .map((e) => Map<String, dynamic>.from(e))
          .toList();

      return addresses.map<PlacePrediction>((addr) {
        final name = (addr['name'] as String?) ?? '';
        final address = (addr['address'] as String?) ?? '';
        final addrLat = (addr['lat'] as num?)?.toDouble();
        final addrLng = (addr['lng'] as num?)?.toDouble();
        final category = (addr['category'] as String?) ?? 'other';

        // Distância real até o usuário (haversine) para exibir/ordenar.
        int? distanceM;
        if (addrLat != null && addrLng != null) {
          distanceM = _haversineMeters(lat, lng, addrLat, addrLng);
        }

        final meta = <String, dynamic>{'category': category};
        if (addrLat != null) meta['lat'] = addrLat;
        if (addrLng != null) meta['lng'] = addrLng;

        return PlacePrediction(
          placeId: 'ai:${addrLat ?? 0}:${addrLng ?? 0}:$name',
          description: address.isNotEmpty ? address : name,
          mainText: name.isNotEmpty ? name : address,
          secondaryText: address,
          distanceMeters: distanceM,
          types: [category],
          meta: meta,
        );
      }).toList();
    } catch (e, s) {
      AppLogger.error('NlpService', 'Falha ao buscar lugares (IA)', error: e, stack: s);
      return [];
    }
  }

  /// Distância haversine em metros (sem depender do backend).
  static int _haversineMeters(
    double lat1,
    double lng1,
    double lat2,
    double lng2,
  ) {
    const r = 6371000.0;
    final dLat = _degToRad(lat2 - lat1);
    final dLng = _degToRad(lng2 - lng1);
    final a = math.sin(dLat / 2) * math.sin(dLat / 2) +
        math.cos(_degToRad(lat1)) *
            math.cos(_degToRad(lat2)) *
            math.sin(dLng / 2) *
            math.sin(dLng / 2);
    final c = 2 * math.atan2(math.sqrt(a), math.sqrt(1 - a));
    return (r * c).round();
  }

  static double _degToRad(double deg) => deg * math.pi / 180.0;

  NlpAnalysis fallbackAnalysis(String query) {
    final lower = query.toLowerCase();
    String intent = '';
    final suggestions = <String>[];

    if (lower.contains('sorvete') || lower.contains('gelado')) {
      intent = 'busca_sorveteria';
      suggestions.addAll(['sorveteria', 'geladaria', 'doces']);
    } else if (lower.contains('farm')) {
      intent = 'busca_farmacia';
      suggestions.addAll(['farmácia', 'drograria', '24h']);
    } else if (lower.contains('shop') || lower.contains('compra')) {
      intent = 'busca_shopping';
      suggestions.addAll(['shopping', 'centro comercial', 'lojas']);
    } else if (lower.contains('restau') || lower.contains('comer')) {
      intent = 'busca_restaurante';
      suggestions.addAll(['restaurante', 'lanchonete', 'comida']);
    } else if (lower.contains('posto') || lower.contains('gaso')) {
      intent = 'busca_posto';
      suggestions.addAll(['posto de gasolina', 'combustível', 'gasolina']);
    }

    return NlpAnalysis(
      originalQuery: query,
      correctedQuery: query,
      intent: intent,
      suggestions: suggestions,
      confidence: intent.isNotEmpty ? 0.7 : 0.4,
      addresses: [],
    );
  }
}
```

## File: lib/services/pharmacy_service.dart
```dart
import 'dart:convert';

import 'package:http/http.dart' as http;

import '../constants/api_config.dart';
import '../utils/app_logger.dart';
import 'maps_service.dart' show TokenProvider;

/// Farmácia com distância calculada no backend (haversine).
class Pharmacy {
  final String id;
  final String name;
  final String address;
  final String? neighborhood;
  final String city;
  final String? zipCode;
  final String? phone;
  final String? website;
  final String? instagram;
  final String? logoUrl;
  final String? imageUrl;
  final double lat;
  final double lng;
  final double? distanceKm;
  final bool is24h;

  const Pharmacy({
    required this.id,
    required this.name,
    required this.address,
    this.neighborhood,
    required this.city,
    this.zipCode,
    this.phone,
    this.website,
    this.instagram,
    this.logoUrl,
    this.imageUrl,
    required this.lat,
    required this.lng,
    this.distanceKm,
    this.is24h = false,
  });

  factory Pharmacy.fromJson(Map<String, dynamic> json) => Pharmacy(
        id: json['id'] as String,
        name: json['name'] as String,
        address: json['address'] as String? ?? '',
        neighborhood: json['neighborhood'] as String?,
        city: json['city'] as String? ?? 'Imperatriz',
        zipCode: json['zipCode'] as String?,
        phone: json['phone'] as String?,
        website: json['website'] as String?,
        instagram: json['instagram'] as String?,
        logoUrl: json['logoUrl'] as String?,
        imageUrl: json['imageUrl'] as String?,
        lat: (json['lat'] as num).toDouble(),
        lng: (json['lng'] as num).toDouble(),
        distanceKm: (json['distanceKm'] as num?)?.toDouble(),
        is24h: json['is24h'] as bool? ?? false,
      );

  String get distanceLabel {
    final km = distanceKm;
    if (km == null) return '';
    if (km < 1) return '${(km * 1000).round()}m';
    return '${km.toStringAsFixed(1).replaceAll('.', ',')} km';
  }
}

/// Remédio do catálogo.
class Medicine {
  final String id;
  final String name;
  final String? dosage;
  final String category;

  const Medicine({
    required this.id,
    required this.name,
    this.dosage,
    required this.category,
  });

  factory Medicine.fromJson(Map<String, dynamic> json) => Medicine(
        id: json['id'] as String,
        name: json['name'] as String,
        dosage: json['dosage'] as String?,
        category: json['category'] as String? ?? 'geral',
      );
}

/// Farmácia + preço do remédio clicado + distância.
class MedicineOffer {
  final Pharmacy pharmacy;
  final double? price;

  const MedicineOffer({required this.pharmacy, this.price});

  String get priceLabel =>
      price == null ? 'Preço e disponibilidade a consultar' : 'R\$ ${price!.toStringAsFixed(2)}';
}

/// Cliente HTTP do módulo farmácia (`/pharmacies/*` no backend).
class PharmacyService {
  PharmacyService({http.Client? client, this.tokenProvider})
      : _client = client ?? http.Client();

  final http.Client _client;
  final TokenProvider? tokenProvider;

  Map<String, String>? get _auth {
    final token = tokenProvider?.call();
    if (token == null || token.isEmpty) return null;
    return {'Authorization': 'Bearer $token'};
  }

  /// Farmácias próximas ordenadas por distância.
  Future<List<Pharmacy>> nearby({
    required double lat,
    required double lng,
    double radiusKm = 30,
  }) async {
    final auth = _auth;
    if (auth == null) return [];
    try {
      final resp = await _client.get(
        Uri.parse('${ApiConfig.baseUrl}/pharmacies/nearby').replace(
          queryParameters: {
            'lat': '$lat',
            'lng': '$lng',
            'radiusKm': '$radiusKm',
          },
        ),
        headers: auth,
      );
      if (resp.statusCode != 200) return [];
      final data = jsonDecode(resp.body) as List;
      return data
          .map((e) => Pharmacy.fromJson(e as Map<String, dynamic>))
          .toList();
    } catch (e) {
      AppLogger.warn('PharmacyService', 'nearby falhou: $e');
      return [];
    }
  }

  /// Autocomplete de remédios.
  Future<List<Medicine>> searchMedicines(String q) async {
    final auth = _auth;
    if (auth == null || q.trim().length < 2) return [];
    try {
      final resp = await _client.get(
        Uri.parse('${ApiConfig.baseUrl}/pharmacies/medicines').replace(
          queryParameters: {'q': q.trim()},
        ),
        headers: auth,
      );
      if (resp.statusCode != 200) return [];
      final data = jsonDecode(resp.body) as List;
      return data
          .map((e) => Medicine.fromJson(e as Map<String, dynamic>))
          .toList();
    } catch (_) {
      return [];
    }
  }

  /// ⭐ Ao clicar no remédio: farmácias com estoque, por distância.
  Future<List<MedicineOffer>> pharmaciesForMedicine({
    required String medicineId,
    required double lat,
    required double lng,
    double radiusKm = 30,
  }) async {
    final auth = _auth;
    if (auth == null) return [];
    try {
      final resp = await _client.get(
        Uri.parse(
          '${ApiConfig.baseUrl}/pharmacies/medicines/$medicineId/nearby',
        ).replace(
          queryParameters: {
            'lat': '$lat',
            'lng': '$lng',
            'radiusKm': '$radiusKm',
          },
        ),
        headers: auth,
      );
      if (resp.statusCode != 200) return [];
      final data = jsonDecode(resp.body) as Map<String, dynamic>;
      final list = data['pharmacies'] as List? ?? const [];
      return list.map((e) {
        final m = e as Map<String, dynamic>;
        return MedicineOffer(
          pharmacy:
              Pharmacy.fromJson(m['pharmacy'] as Map<String, dynamic>),
          price: (m['price'] as num?)?.toDouble(),
        );
      }).toList();
    } catch (e) {
      AppLogger.warn('PharmacyService', 'pharmaciesForMedicine falhou: $e');
      return [];
    }
  }

  void dispose() => _client.close();
}
```

## File: lib/services/provider_api.dart
```dart
import 'dart:async';
import 'dart:convert';
import 'package:http/http.dart' as http;
import '../constants/api_config.dart';

class ProviderApi {
  final http.Client _client;
  final String? Function() token;
  ProviderApi({required this.token, http.Client? client}) : _client = client ?? http.Client();

  Future<dynamic> request(String method, String path, [Map<String, dynamic>? body]) async {
    final req = http.Request(method, Uri.parse('${ApiConfig.baseUrl}$path'));
    req.headers['Content-Type'] = 'application/json';
    final value = token();
    if (value != null) req.headers['Authorization'] = 'Bearer $value';
    if (body != null) req.body = jsonEncode(body);
    try {
      final response = await (() async {
        return http.Response.fromStream(await _client.send(req));
      })().timeout(const Duration(seconds: 15));
      dynamic data;
      try { data = response.body.isEmpty ? null : jsonDecode(response.body); }
      catch (_) { throw Exception('Resposta inválida do servidor (${response.statusCode}).'); }
      if (response.statusCode < 200 || response.statusCode >= 300) {
        throw Exception(data is Map ? data['error'] ?? 'Falha na solicitação' : 'Falha na solicitação');
      }
      return data;
    } on TimeoutException {
      throw Exception('O servidor demorou para responder. Tente novamente.');
    } on http.ClientException {
      throw Exception('Sem conexão com o servidor. Verifique sua conexão.');
    }
  }

  void dispose() => _client.close();
}
```

## File: lib/services/push_service.dart
```dart
import 'package:firebase_messaging/firebase_messaging.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter_local_notifications/flutter_local_notifications.dart';
import 'package:go_router/go_router.dart';
import '../utils/app_logger.dart';

@pragma('vm:entry-point')
Future<void> firebaseMessagingBackgroundHandler(RemoteMessage message) async {
  AppLogger.info(
    'PushService',
    'Push em background: ${message.notification?.title} data=${message.data}',
  );
}

class PushService {
  static const String _tag = 'PushService';
  static const String _channelId = 'rides';
  static const String _channelName = 'Corridas';
  static bool _initialized = false;
  static GoRouter? _router;
  static final FlutterLocalNotificationsPlugin _localNotifications =
      FlutterLocalNotificationsPlugin();

  /// Retorna o token FCM atual (ou null). Usado pelo AuthProvider para
  /// reenviar o token apos login/registro sem duplicar logica de permissao.
  static Future<String?> getTokenForSync() async {
    try {
      return await FirebaseMessaging.instance.getToken();
    } catch (e) {
      AppLogger.warn(_tag, 'getToken falhou: $e');
      return null;
    }
  }

  static Future<void> init({
    required GoRouter router,
    required Future<void> Function(String token) syncToken,
  }) async {
    if (_initialized) return;
    _initialized = true;
    _router = router;
    await _initLocalNotifications();
    final messaging = FirebaseMessaging.instance;
    try {
      await messaging.setForegroundNotificationPresentationOptions(
        alert: true,
        badge: true,
        sound: true,
      );
    } catch (e) {
      AppLogger.warn(_tag, 'Falha foreground options: $e');
    }
    try {
      FirebaseMessaging.onBackgroundMessage(firebaseMessagingBackgroundHandler);
    } catch (e) {
      AppLogger.warn(_tag, 'Falha background handler: $e');
    }
    NotificationSettings settings;
    try {
      settings = await messaging.requestPermission(
        alert: true,
        badge: true,
        sound: true,
      );
      AppLogger.info(_tag, 'Permissao push: ${settings.authorizationStatus}');
    } catch (e) {
      AppLogger.warn(_tag, 'Falha permissao push: $e');
      return;
    }
    if (settings.authorizationStatus == AuthorizationStatus.denied) {
      AppLogger.warn(_tag, 'Push negado pelo usuario — inativo');
      return;
    }
    try {
      final token = await messaging.getToken();
      if (token != null && token.isNotEmpty) {
        AppLogger.info(_tag, 'FCM token ok (${token.substring(0, 10)}...)');
        await syncToken(token);
      }
    } catch (e) {
      AppLogger.warn(_tag, 'Falha token inicial: $e');
    }
    messaging.onTokenRefresh.listen((newToken) async {
      try {
        await syncToken(newToken);
      } catch (e) {
        AppLogger.warn(_tag, 'Falha token rotacionado: $e');
      }
    });
    FirebaseMessaging.onMessage.listen((message) {
      AppLogger.info(_tag, 'Push foreground: ${message.notification?.title}');
      _showSystemNotification(message);
    });
    FirebaseMessaging.onMessageOpenedApp.listen(_handleTap);
    try {
      final initial = await messaging.getInitialMessage();
      if (initial != null) _handleTap(initial);
    } catch (e) {
      AppLogger.warn(_tag, 'Falha getInitialMessage: $e');
    }
    if (defaultTargetPlatform == TargetPlatform.iOS) {
      try {
        final apns = await messaging.getAPNSToken();
        AppLogger.info(_tag, 'APNs token: ${apns != null ? "ok" : "pendente"}');
      } catch (e) {
        AppLogger.warn(_tag, 'APNs indisponivel: $e');
      }
    }
  }

  static Future<void> _initLocalNotifications() async {
    const android = AndroidInitializationSettings('@mipmap/ic_launcher');
    const settings = InitializationSettings(android: android);
    await _localNotifications.initialize(
      settings,
      onDidReceiveNotificationResponse: (response) {
        final serviceId = response.payload;
        if (serviceId == null || serviceId.isEmpty) return;
        _handleTapData({'serviceId': serviceId});
      },
    );
    final androidPlugin = _localNotifications
        .resolvePlatformSpecificImplementation<
          AndroidFlutterLocalNotificationsPlugin
        >();
    await androidPlugin?.createNotificationChannel(
      const AndroidNotificationChannel(
        _channelId,
        _channelName,
        description: 'Alertas de corridas e atualizações do serviço',
        importance: Importance.max,
        playSound: true,
      ),
    );
    await androidPlugin?.requestNotificationsPermission();
  }

  static Future<void> _showSystemNotification(RemoteMessage message) async {
    final title = message.notification?.title ?? 'Nova atualizacao';
    final body = message.notification?.body ?? '';
    try {
      await _localNotifications.show(
        message.hashCode,
        title,
        body,
        const NotificationDetails(
          android: AndroidNotificationDetails(
            _channelId,
            _channelName,
            channelDescription: 'Alertas de corridas e atualizações do serviço',
            importance: Importance.max,
            priority: Priority.high,
            playSound: true,
            icon: '@mipmap/ic_launcher',
          ),
        ),
        payload: message.data['serviceId']?.toString(),
      );
    } catch (e) {
      AppLogger.warn(_tag, 'Falha ao mostrar notificacao do sistema: $e');
    }
  }

  static void _handleTap(RemoteMessage message) {
    _handleTapData(message.data);
  }

  static void _handleTapData(Map<String, dynamic> data) {
    final router = _router;
    final serviceId = data['serviceId']?.toString();
    if (router == null || serviceId == null || serviceId.isEmpty) {
      AppLogger.warn(_tag, 'Tap push sem serviceId — ignorado');
      return;
    }
    AppLogger.info(_tag, 'Tap push vai para corrida $serviceId');
    try {
      final type = data['type']?.toString() ?? '';
      final providerNotification =
          type == 'DISPATCH' ||
          type == 'OFFER_ACCEPTED' ||
          type == 'RIDE_CANCELLED_COMPENSATION';
      router.go(providerNotification ? '/provider/home' : '/client/home');
    } catch (e) {
      AppLogger.warn(_tag, 'Falha navegar tap push: $e');
    }
  }
}
```

## File: lib/services/ride_location_sync.dart
```dart
import 'dart:convert';

import 'package:http/http.dart' as http;
import 'package:shared_preferences/shared_preferences.dart';
import 'package:uuid/uuid.dart';

import '../constants/api_config.dart';

class RideLocationSync {
  static const _queueLimit = 500;
  static const _batchLimit = 100;
  static const _uuid = Uuid();

  final String? Function() tokenProvider;
  final http.Client _client;
  final Map<String, Future<void>> _flushes = {};

  RideLocationSync({
    required this.tokenProvider,
    http.Client? client,
  }) : _client = client ?? http.Client();

  Future<void> record({
    required String serviceId,
    required String userId,
    required String role,
    required double lat,
    required double lng,
    required DateTime capturedAt,
  }) async {
    final key = _queueKey(serviceId, userId, role);
    final prefs = await SharedPreferences.getInstance();
    final pending = _readQueue(prefs.getString(key));
    pending.add({
      'id': _uuid.v4(),
      'lat': lat,
      'lng': lng,
      'capturedAt': capturedAt.toUtc().toIso8601String(),
    });
    if (pending.length > _queueLimit) {
      pending.removeRange(0, pending.length - _queueLimit);
    }
    await prefs.setString(key, jsonEncode(pending));
    await flush(serviceId: serviceId, userId: userId, role: role);
  }

  Future<void> flush({
    required String serviceId,
    required String userId,
    required String role,
  }) async {
    final key = _queueKey(serviceId, userId, role);
    final active = _flushes[key];
    if (active != null) return active;
    final operation = _flushQueue(key, serviceId);
    _flushes[key] = operation;
    try {
      await operation;
    } finally {
      if (identical(_flushes[key], operation)) _flushes.remove(key);
    }
  }

  Future<void> _flushQueue(String key, String serviceId) async {
    final token = tokenProvider();
    if (token == null || token.isEmpty) return;

    final prefs = await SharedPreferences.getInstance();
    while (true) {
      final pending = _readQueue(prefs.getString(key));
      if (pending.isEmpty) return;
      final batch = pending.take(_batchLimit).toList(growable: false);
      http.Response response;
      try {
        response = await _client
            .post(
              Uri.parse('${ApiConfig.baseUrl}/services/$serviceId/locations'),
              headers: {
                'Content-Type': 'application/json',
                'Authorization': 'Bearer $token',
              },
              body: jsonEncode({'points': batch}),
            )
            .timeout(const Duration(seconds: 8));
      } catch (_) {
        return;
      }
      if (response.statusCode < 200 || response.statusCode >= 300) return;

      final uploadedIds = batch.map((point) => point['id']).toSet();
      final remaining = _readQueue(prefs.getString(key))
        ..removeWhere((point) => uploadedIds.contains(point['id']));
      if (remaining.isEmpty) {
        await prefs.remove(key);
      } else {
        await prefs.setString(key, jsonEncode(remaining));
      }
    }
  }

  List<Map<String, dynamic>> _readQueue(String? value) {
    if (value == null || value.isEmpty) return [];
    try {
      return (jsonDecode(value) as List)
          .whereType<Map>()
          .map((point) => Map<String, dynamic>.from(point))
          .toList();
    } catch (_) {
      return [];
    }
  }

  String _queueKey(String serviceId, String userId, String role) =>
      'ride_location_outbox_${role}_${userId}_$serviceId';

  void dispose() => _client.close();
}
```

## File: lib/services/search_cache_service.dart
```dart
import 'dart:convert';

import 'package:shared_preferences/shared_preferences.dart';

import '../services/maps_service.dart';
import '../utils/app_logger.dart';

/// Serviço para cache local de buscas de localização.
///
/// Grava localmente no dispositivo (shared_preferences) os resultados das
/// buscas via API paga (Nominatim/Mapbox), de modo que buscas repetidas por
/// qualquer usuário do app sejam atendidas do cache sem consumir quota da API.
class SearchCacheService {
  // v2 invalida resultados antigos que não tinham as coordenadas do Mapbox.
  // Sem meta.lat/meta.lng, selecionar um item exigia uma consulta de detalhes
  // e deixava a tela de autocomplete aberta.
  static const String _cacheKey = 'search_cache_v2';

  /// Salva uma busca e seus resultados no cache local.
  Future<void> saveSearch(String query, List<PlacePrediction> results) async {
    if (query.trim().isEmpty || results.isEmpty) return;

    final SharedPreferences prefs = await SharedPreferences.getInstance();
    final List<dynamic> raw = jsonDecode(prefs.getString(_cacheKey) ?? '[]');

    final Map<String, dynamic> entry = {
      'query': query,
      'results': results.map((r) => _predictionToJson(r)).toList(),
      'createdAt': DateTime.now().millisecondsSinceEpoch,
      'hits': 0,
    };

    // Se já existe uma entrada para essa query, atualiza (reativa TTL e reordena).
    bool found = false;
    for (int i = 0; i < raw.length; i++) {
      final item = Map<String, dynamic>.from(raw[i] as Map);
      if ((item['query'] as String?)?.toLowerCase() == query.toLowerCase()) {
        // Incrementa hits, mantém resultados mais recentes.
        entry['hits'] = (item['hits'] as int? ?? 0) + 1;
        raw[i] = entry;
        found = true;
        break;
      }
    }
    if (!found) {
      raw.add(entry);
    }

    await prefs.setString(_cacheKey, jsonEncode(raw));
    AppLogger.debug('SearchCache', 'Gravado no cache: "$query" (${results.length} resultados)');
  }

  /// Recupera os resultados cacheados para uma query.
  /// Retorna `null` se não houver cache ou se a entrada expirou (TTL 7 dias).
  Future<List<PlacePrediction>?> getCachedResults(String query) async {
    if (query.trim().isEmpty) return null;

    final SharedPreferences prefs = await SharedPreferences.getInstance();
    final List<dynamic> raw = jsonDecode(prefs.getString(_cacheKey) ?? '[]');

    const ttlMs = 7 * 24 * 60 * 60 * 1000; // 7 dias

    for (final item in raw) {
      final data = Map<String, dynamic>.from(item as Map);
      if ((data['query'] as String?)?.toLowerCase() == query.toLowerCase()) {
        final createdAtMs = data['createdAt'] as int? ?? 0;
        if (DateTime.now().millisecondsSinceEpoch - createdAtMs > ttlMs) {
          AppLogger.debug('SearchCache', 'Cache expirado para "$query" (>7 dias)');
          // Remove entrada expirada em background (não aguarda).
          removeSearch(query);
          return null;
        }
        final hits = data['hits'] as int? ?? 0;
        AppLogger.debug('SearchCache', 'Cache HIT para "$query" (hits=$hits)');
        return (data['results'] as List)
            .map((e) => PlacePrediction.fromJson(e as Map<String, dynamic>))
            .toList();
      }
    }
    AppLogger.debug('SearchCache', 'Cache MISS para "$query"');
    return null;
  }

  /// Remove uma entrada específica do cache.
  Future<void> removeSearch(String query) async {
    final SharedPreferences prefs = await SharedPreferences.getInstance();
    final List<dynamic> raw = jsonDecode(prefs.getString(_cacheKey) ?? '[]');
    raw.removeWhere(
      (item) =>
          (Map<String, dynamic>.from(item as Map)['query'] as String?)?.toLowerCase() ==
          query.toLowerCase(),
    );
    await prefs.setString(_cacheKey, jsonEncode(raw));
  }

  /// Limpa entradas mais antigas que o TTL (manutenção periódica).
  Future<int> cleanupExpired() async {
    final SharedPreferences prefs = await SharedPreferences.getInstance();
    final List<dynamic> raw = jsonDecode(prefs.getString(_cacheKey) ?? '[]');
    const ttlMs = 7 * 24 * 60 * 60 * 1000;
    final before = raw.length;
    raw.removeWhere((item) {
      final data = Map<String, dynamic>.from(item as Map);
      final createdAtMs = data['createdAt'] as int? ?? 0;
      return DateTime.now().millisecondsSinceEpoch - createdAtMs > ttlMs;
    });
    if (raw.length != before) {
      await prefs.setString(_cacheKey, jsonEncode(raw));
    }
    return before - raw.length;
  }

  /// Serializa um PlacePrediction para JSON (para gravar no cache).
  static Map<String, dynamic> _predictionToJson(PlacePrediction p) => {
      'place_id': p.placeId,
      'description': p.description,
      'structured_formatting': {
        'main_text': p.mainText,
        'secondary_text': p.secondaryText,
      },
        'distance_meters': p.distanceMeters,
        'types': p.types,
        if (p.meta != null) 'meta': p.meta,
      };
}
```

## File: lib/services/spell_checker_service.dart
```dart
import '../utils/app_logger.dart';

/// Serviço de correção ortográfica para autocompletar corrigindo
/// erros comuns de digitação em buscas de localização.
///
/// Exemplo: "intme" -> "interme", "shoppig" -> "shopping"
class SpellCheckerService {
  SpellCheckerService._();

  static final SpellCheckerService instance = SpellCheckerService._();

    /// Dicionário de correções comuns (palavras relacionadas a localização
  /// e estabelecimentos). Map: erro -> correção.
  static const Map<String, String> _commonFixes = {
    'inte': 'interme',
    'intem': 'intime',
    'intima': 'intime',
    'shoppig': 'shopping',
    'shoping': 'shopping',
    'shoppin': 'shopping',
    'shooping': 'shopping',
    'farmacia': 'farmácia',
    'restorante': 'restaurante',
    'resto': 'restaurante',
    'restarau': 'restaurante',
    'suermercado': 'supermercado',
    'supermercado': 'supermercado',
    'mercado': 'mercado',
    'merkado': 'mercado',
    'estacionamento': 'estacionamento',
    'estaciona': 'estacionamento',
    'gas': 'gasolina',
    'posto': 'posto',
    'postinho': 'posto',
    'farmácia24h': 'farmácia',
    'farmacia24': 'farmácia',
    'banco': 'banco',
    'banko': 'banco',
    'cinema': 'cinema',
    'teatro': 'teatro',
    'centro': 'centro',
    'centru': 'centro',
    'universidade': 'universidade',
    'univ': 'universidade',
    'escola': 'escola',
    'colegio': 'colégio',
    'hospital': 'hospital',
    'hospial': 'hospital',
    'clinica': 'clínica',
    'clínica': 'clínica',
    'lojinha': 'loja',
    'loja': 'loja',
    'construção': 'construção',
    'construçao': 'construção',
    'material': 'material',
    'padaria': 'padaria',
    'marche': 'marche',
    'marcene': 'marcenaria',
    'marcenaria': 'marcenaria',
    'imperatriz': 'imperatriz',
  };

  /// Corrige uma query inteira (ex: "shoppig imperatriz" -> "shopping imperatriz").
  /// Aplica correções no nível de palavra individual, preservando o espaçamento.
  String correctSentence(String input) {
    if (input.trim().isEmpty) return input;
    final words = input.split(' ');
    final corrected = words.map((word) => _correctWord(word)).toList();
    final result = corrected.join(' ');
    if (result != input) {
      AppLogger.debug('SpellChecker', 'Corrigido: "$input" → "$result"');
    }
    return result;
  }

  /// Corrige uma única palavra usando distância de ediição (Levenshtein).
  /// Se a palavra estiver no dicionário de correções exatas, usa ela direto.
  /// Caso contrário, tenta encontrar o match mais próximo dentro de um "threshold".
  String _correctWord(String word) {
    if (word.isEmpty) return word;

    // 1. Correção exata (case-insensitive).
    final lower = word.toLowerCase();
    final exactMatch = _commonFixes.entries.firstWhere(
      (entry) => entry.key == lower,
      orElse: () => const MapEntry('', ''),
    );
    if (exactMatch.key.isNotEmpty) {
      return _preserveCase(word, exactMatch.value);
    }

    // 2. Correção por distância de ediição (para erros de digitação).
    var bestMatch = '';
    var bestDistance = 999;
    for (final fixed in _commonFixes.values.toSet()) {
      final distance = _levenshtein(lower, fixed.toLowerCase());
      // Threshold dinâmico: aceita distância 1 para palavras <5 chars, 2 caso contrário.
      final threshold = fixed.length < 5 ? 1 : 2;
      if (distance <= threshold && distance < bestDistance) {
        bestDistance = distance;
        bestMatch = fixed;
      }
    }
    if (bestMatch.isNotEmpty) {
      return _preserveCase(word, bestMatch);
    }

    return word;
  }

  /// Preserva a capitalização original da palavra corrigida.
  String _preserveCase(String original, String corrected) {
    if (original.isEmpty) return corrected;
    if (original[0].toUpperCase() == original[0]) {
      // Primeira letra maiúscula: "Shopping"
      return corrected[0].toUpperCase() + corrected.substring(1);
    }
    return corrected.toLowerCase();
  }

  /// Algoritmo de distância de Levenshtein (número mínimo de edições:
  /// inserção, remoção ou substituição) entre duas strings.
  static int _levenshtein(String s, String t) {
    if (s == t) return 0;
    if (s.isEmpty) return t.length;
    if (t.isEmpty) return s.length;

    final m = s.length;
    final n = t.length;
    final dp = List.generate(m + 1, (_) => List.filled(n + 1, 0));

    for (var i = 0; i <= m; i++) {
      dp[i][0] = i;
    }
    for (var j = 0; j <= n; j++) {
      dp[0][j] = j;
    }

    for (var i = 1; i <= m; i++) {
      for (var j = 1; j <= n; j++) {
        if (s[i - 1] == t[j - 1]) {
          dp[i][j] = dp[i - 1][j - 1];
        } else {
          dp[i][j] = 1 + [dp[i - 1][j], dp[i][j - 1], dp[i - 1][j - 1]].reduce((a, b) => a < b ? a : b);
        }
      }
    }
    return dp[m][n];
  }
}
```

## File: lib/services/support_service.dart
```dart
import 'dart:convert';
import 'package:http/http.dart' as http;
import '../constants/api_config.dart';

class SupportService {
  final String? Function() tokenProvider;
  SupportService(this.tokenProvider);

  Future<void> createTicket({required String subject, required String message}) async {
    final response = await http.post(
      Uri.parse('${ApiConfig.baseUrl}/support/tickets'),
      headers: {
        'Content-Type': 'application/json',
        if ((tokenProvider() ?? '').isNotEmpty) 'Authorization': 'Bearer ${tokenProvider()}',
      },
      body: jsonEncode({'subject': subject, 'message': message}),
    );
    if (response.statusCode != 201) {
      final body = response.body.isEmpty ? <String, dynamic>{} : jsonDecode(response.body);
      throw Exception(body['error'] ?? 'Não foi possível enviar a solicitação');
    }
  }
}
```

## File: lib/services/verification_service.dart
```dart
import 'dart:async';
import 'dart:convert';

import 'package:http/http.dart' as http;

import '../constants/api_config.dart';

typedef TokenProvider = String? Function();

/// Status da verificação de identidade/documentos/veículo do usuário.

class VerificationStatusInfo {



  final bool configured;
  final String? status; // null = nunca iniciada; PENDING/IN_REVIEW/APPROVED/REJECTED
  final DateTime? consentAt;
  final DateTime? reviewedAt;
  final String? rejectionReason;
  final List<String> assetTypes; // tipos já enviados
  final List<String> requiredAssets; // tipos obrigatórios para prestador


  final Map<String, String>? vehicle;

  const VerificationStatusInfo({
    required this.configured,
    this.status,
    this.consentAt,
    this.reviewedAt,
    this.rejectionReason,
    this.assetTypes = const [],
    this.requiredAssets = const [],
    this.vehicle,
  });

  factory VerificationStatusInfo.fromJson(Map<String, dynamic> json) {
    final v = json['vehicle'] as Map<String, dynamic>?;
    return VerificationStatusInfo(
      configured: json['configured'] as bool? ?? false,
      status: json['status'] as String?,
      consentAt: json['consentAt'] != null ? DateTime.tryParse(json['consentAt'] as String) : null,
      reviewedAt: json['reviewedAt'] != null ? DateTime.tryParse(json['reviewedAt'] as String) : null,
      rejectionReason: json['rejectionReason'] as String?,
      assetTypes: (json['assets'] as List? ?? [])
          .map((e) => (e as Map<String, dynamic>)['type'] as String)
          .toList(),
      requiredAssets: (json['requiredAssets'] as List? ?? [])
          .map((e) => e as String)
          .toList(),
      vehicle: v != null
          ? {
              'vehicleType': (v['vehicleType'] as String?) ?? '',
              'vehicleModel': (v['vehicleModel'] as String?) ?? '',
              'vehicleColor': (v['vehicleColor'] as String?) ?? '',
              'vehiclePlate': (v['vehiclePlate'] as String?) ?? '',
            }
          : null,
    );
  }

  bool get isApproved => status == 'APPROVED';
  bool get isPending => status == 'PENDING' || status == 'IN_REVIEW';
  bool hasAsset(String type) => assetTypes.contains(type);
}

/// Resultado da sessão de Face Liveness consultado no backend.

class LivenessResult {



  final String status; // APPROVED / REJECTED / PENDING
  final double? confidence;


  const LivenessResult({required this.status, this.confidence});


  factory LivenessResult.fromJson(Map<String, dynamic> json) => LivenessResult(
    status: json['status'] as String,
    confidence: (json['confidence'] as num?)?.toDouble(),
  );
}

/// Credenciais STS temporarias para o SDK nativo de Face Liveness.
/// Nunca devem ser persistidas no dispositivo ou enviadas para logs.
class TemporaryAwsCredentials {
  final String accessKeyId;
  final String secretAccessKey;
  final String sessionToken;
  final String region;
  final DateTime? expiration;

  const TemporaryAwsCredentials({
    required this.accessKeyId,
    required this.secretAccessKey,
    required this.sessionToken,
    required this.region,
    this.expiration,
  });

  factory TemporaryAwsCredentials.fromJson(Map<String, dynamic> json) => TemporaryAwsCredentials(
    accessKeyId: json['accessKeyId'] as String,
    secretAccessKey: json['secretAccessKey'] as String,
    sessionToken: json['sessionToken'] as String,
    region: json['region'] as String,
    expiration: json['expiration'] != null ? DateTime.tryParse(json['expiration'] as String) : null,
  );
}

/// Resultado do presign de upload direto para o S3 privado.


class PresignedUpload {




  final String assetId;
  final String uploadUrl;


  const PresignedUpload({required this.assetId, required this.uploadUrl});
}

/// Serviço do fluxo de verificação (cliente: Face Liveness;
/// prestador: documentos + veículo + vídeo) com AWS Rekognition/S3 via backend.
///
/// Nenhuma biometria ou documento transita pelo banco — somente status e
/// referências privadas (s3Key) que nunca saem do servidor.
class VerificationService {
  VerificationService({http.Client? client, this.tokenProvider})
      : _client = client ?? http.Client();

  final http.Client _client;
  final TokenProvider? tokenProvider;

  Map<String, String> get _headers {
    final tp = tokenProvider;
    return {
      'Content-Type': 'application/json',
      if (tp != null) 'Authorization': 'Bearer ${tp()}',
    };
  }

  /// Estado atual da verificação do usuário logado.
  Future<VerificationStatusInfo> getStatus() async {
    final resp = await _client.get(
      Uri.parse('${ApiConfig.baseUrl}/verification/me'),
      headers: _headers,
    );
    if (resp.statusCode != 200) {
      throw Exception(_errorBody(resp, 'Falha ao consultar verificação'));
    }
    return VerificationStatusInfo.fromJson(
      jsonDecode(resp.body) as Map<String, dynamic>,
    );
  }

  /// Cliente: inicia sessão de Face Liveness (Rekognition) com consentimento explícito.
  Future<({String verificationId, String sessionId, String status})>
      startClientLiveness({required bool consent}) async {
    final resp = await _client.post(
      Uri.parse('${ApiConfig.baseUrl}/verification/client/liveness/session'),
      headers: _headers,
      body: jsonEncode({'consent': consent}),
    );
    if (resp.statusCode != 201) {
      throw Exception(_errorBody(resp, 'Falha ao iniciar verificação facial'));
    }
    final body = jsonDecode(resp.body) as Map<String, dynamic>;
    return (
      verificationId: body['verificationId'] as String,
      sessionId: body['sessionId'] as String,
      status: body['status'] as String,
    );
  }

  /// Cliente: consulta o resultado da sessão de liveness.
  Future<LivenessResult> getLivenessResult(String sessionId) async {
    final resp = await _client.get(
      Uri.parse('${ApiConfig.baseUrl}/verification/client/liveness/$sessionId'),
      headers: _headers,
    );
    if (resp.statusCode != 200) {
      throw Exception(_errorBody(resp, 'Falha ao consultar resultado'));
    }
    return LivenessResult.fromJson(
      jsonDecode(resp.body) as Map<String, dynamic>,
    );
  }

  /// Obtém credenciais STS de curta duração para o SDK nativo.
  Future<TemporaryAwsCredentials> getLivenessCredentials() async {
    final resp = await _client.get(
      Uri.parse('${ApiConfig.baseUrl}/verification/client/liveness/credentials'),
      headers: _headers,
    );
    if (resp.statusCode != 200) {
      throw Exception(_errorBody(resp, 'Falha ao obter credenciais temporarias'));
    }
    return TemporaryAwsCredentials.fromJson(jsonDecode(resp.body) as Map<String, dynamic>);
  }

  /// Prestador: gera URL pré-assinada para upload direto ao S3 privado.
  Future<PresignedUpload> presignAsset({
    required String type,
    required String contentType,
    required int sizeBytes,
  }) async {
    final resp = await _client.post(
      Uri.parse('${ApiConfig.baseUrl}/verification/provider/assets/presign'),
      headers: _headers,
      body: jsonEncode({
        'type': type,
        'contentType': contentType,
        'sizeBytes': sizeBytes,
      }),
    );
    if (resp.statusCode != 201) {
      throw Exception(_errorBody(resp, 'Falha ao preparar envio do arquivo'));
    }
    final body = jsonDecode(resp.body) as Map<String, dynamic>;
    return PresignedUpload(
      assetId: body['assetId'] as String,
      uploadUrl: body['uploadUrl'] as String,
    );
  }

  /// Upload direto do arquivo (stream) para a URL pré-assinada do S3 privado.
  ///
  /// Usa stream para não carregar vídeos grandes (até 100MB) em memória.
  Future<void> uploadToS3({
    required String uploadUrl,
    required String contentType,
    required Stream<List<int>> bytes,
  }) async {
    final request = http.StreamedRequest('PUT', Uri.parse(uploadUrl));
    request.headers['Content-Type'] = contentType;
    final token = tokenProvider?.call();
    if (token != null && token.isNotEmpty) {
      request.headers['Authorization'] = 'Bearer $token';
    }
    final sink = request.sink;
    await sink.addStream(bytes);
    await sink.close();
    final streamed = await _client.send(request);
    if (streamed.statusCode < 200 || streamed.statusCode >= 300) {
      throw Exception('Falha no upload ao S3 (${streamed.statusCode})');
    }
    await streamed.stream.drain();
  }

  /// Prestador: envia os arquivos para análise (entra em IN_REVIEW).
  Future<String> submitProvider() async {
    final resp = await _client.post(
      Uri.parse('${ApiConfig.baseUrl}/verification/provider/submit'),
      headers: _headers,
    );
    if (resp.statusCode != 200) {
      throw Exception(_errorBody(resp, 'Falha ao enviar para análise'));
    }
    final body = jsonDecode(resp.body) as Map<String, dynamic>;
    return body['status'] as String;
  }

  /// Prestador: salva dados do veículo (PUT /providers/me).
  Future<void> updateProviderVehicle({
    String? vehicleType,
    String? vehicleModel,
    String? vehicleColor,
    String? vehiclePlate,
  }) async {
    final resp = await _client.put(
      Uri.parse('${ApiConfig.baseUrl}/providers/me'),
      headers: _headers,
      body: jsonEncode({
        if (vehicleType != null && vehicleType.isNotEmpty)
          'vehicleType': vehicleType,
        if (vehicleModel != null && vehicleModel.isNotEmpty)
          'vehicleModel': vehicleModel,
        if (vehicleColor != null && vehicleColor.isNotEmpty)
          'vehicleColor': vehicleColor,
        if (vehiclePlate != null && vehiclePlate.isNotEmpty)
          'vehiclePlate': vehiclePlate,
      }),
    );
    if (resp.statusCode != 200) {
      throw Exception(_errorBody(resp, 'Falha ao salvar dados do veículo'));
    }
  }

  String _errorBody(http.Response resp, String fallback) {
    try {
      final body = jsonDecode(resp.body) as Map<String, dynamic>;
      return (body['error'] as String?) ?? fallback;
    } catch (_) {
      return fallback;
    }
  }

  void dispose() {
    _client.close();
  }
}
```

## File: lib/services/ws_service.dart
```dart
import 'dart:async';
import 'dart:convert';
import 'dart:math' as math;
import 'package:web_socket_channel/web_socket_channel.dart';
import '../constants/api_config.dart';
import '../utils/app_logger.dart';

class WsService {
  static const String _tag = 'WsService';
  static const Duration _reconnectDelay = Duration(seconds: 3);
  static const Duration _maxReconnectDelay = Duration(minutes: 1);

  final String? Function()? _tokenProvider;
  final String? _serviceId;
  final bool _dispatchChannel;
  WebSocketChannel? _channel;
  final StreamController<Map<String, dynamic>> _eventController =
      StreamController.broadcast();
  StreamSubscription? _subscription;
  Timer? _reconnectTimer;
  Timer? _stableTimer;
  Timer? _heartbeatTimer;
  bool _connected = false;
  bool _connecting = false;
  bool _disposed = false;
  int _reconnectAttempts = 0;

  WsService({
    this._tokenProvider,
    this._serviceId,
    this._dispatchChannel = false,
  });

  bool get connected => _connected;
  Stream<Map<String, dynamic>> get events => _eventController.stream;

  void connect() async {
    if (_disposed) {
      AppLogger.warn(_tag, 'connect() chamado após dispose - ignorando');
      return;
    }
    if (_connected || _connecting) return;

    final token = _tokenProvider?.call();
    if (token == null || token.isEmpty) {
      AppLogger.warn(_tag, 'Sem token disponível - não é possível conectar');
      return;
    }

    _connecting = true;
    try {
      final baseUri = Uri.parse(ApiConfig.wsUrl);
      final basePath = baseUri.path.replaceFirst(RegExp(r'/+$'), '');
      final uri = baseUri.replace(
        path: _dispatchChannel ? '$basePath/dispatch' : baseUri.path,
        queryParameters: {
          'token': token,
          if (_serviceId != null) 'serviceId': _serviceId,
          if (_dispatchChannel) 'channel': 'dispatch',
        },
      );
      final channel = WebSocketChannel.connect(uri);
      _channel = channel;
      _subscription = channel.stream.listen(
        (raw) {
          if (_disposed) return;
          try {
            final event = jsonDecode(raw as String);
            if (event is Map<String, dynamic>) _eventController.add(event);
          } catch (_) {
            AppLogger.warn(_tag, 'Evento inválido recebido');
          }
        },
        onError: (_) => _connectionClosed(channel),
        onDone: () => _connectionClosed(channel),
      );
      await channel.ready;
      if (_disposed || _channel != channel || !_connecting) return;
      _connected = true;
      _connecting = false;
      AppLogger.info(_tag, 'Canal de corridas conectado');
      _heartbeatTimer?.cancel();
      _heartbeatTimer = Timer.periodic(const Duration(seconds: 20), (_) {
        send('ping', {'timestamp': DateTime.now().millisecondsSinceEpoch});
      });
      _stableTimer?.cancel();
      _stableTimer = Timer(const Duration(seconds: 10), resetReconnectAttempts);
    } catch (e, stack) {
      _connected = false;
      _connecting = false;
      AppLogger.error(_tag, 'Falha na conexão WS', error: e, stack: stack);
      _scheduleReconnect();
    }
  }

  void _connectionClosed(WebSocketChannel channel) {
    if (_disposed || _channel != channel) return;
    _channel = null;
    _connected = false;
    _connecting = false;
    _heartbeatTimer?.cancel();
    if (channel.closeCode == 1008) {
      _eventController.add({
        'event': 'session:invalid',
        'data': <String, dynamic>{},
      });
      return;
    }
    _scheduleReconnect();
  }

  /// Reconexão automática com backoff exponencial limitado, sem desistência permanente.
  void _scheduleReconnect() {
    _stableTimer?.cancel();
    if (_disposed || (_reconnectTimer?.isActive ?? false)) return;
    _reconnectAttempts++;
    final backoffSeconds = math.min(
      _reconnectDelay.inSeconds * (1 << math.min(_reconnectAttempts - 1, 5)),
      _maxReconnectDelay.inSeconds,
    );
    final delay = Duration(seconds: backoffSeconds);
    AppLogger.info(
      _tag,
      'Reconectando em ${delay.inSeconds}s (tentativa $_reconnectAttempts)',
    );
    _reconnectTimer?.cancel();
    _reconnectTimer = Timer(delay, connect);
  }

  /// Reseta o contador de tentativas (chamar após conexão bem-sucedida
  /// confirmada, ex: ao receber o primeiro evento).
  void resetReconnectAttempts() => _reconnectAttempts = 0;

  void dispose() {
    AppLogger.info(_tag, 'Dispose do WsService');
    _disposed = true;
    _reconnectTimer?.cancel();
    _stableTimer?.cancel();
    _heartbeatTimer?.cancel();
    _subscription?.cancel();
    _channel?.sink.close();
    _eventController.close();
  }

  void send(String type, Map<String, dynamic> data) {
    if (_connected && !_disposed) {
      _channel?.sink.add(jsonEncode({'event': type, 'data': data}));
    }
  }

  void listen(String event, void Function(Map<String, dynamic> data) handler) {
    AppLogger.debug(_tag, 'Registrando listener para evento: $event');
    _eventController.stream.listen((data) {
      final eventType = data['type'] ?? data['event'];
      if (eventType == event) {
        AppLogger.debug(_tag, '→ Disparando handler para "$event"');
        handler(data['payload'] ?? data['data'] ?? data);
      }
    });
  }
}
```

## File: lib/theme/app_theme_config.dart
```dart
import 'package:flutter/material.dart';

/// Tokens visuais compartilhados por passageiros, motoristas e fluxos públicos.
abstract final class AppThemeConfig {
  static const background = Color(0xFFF7F8FC);
  static const surfaceLow = Color(0xFFF0F0F0);
  static const surface = Colors.white;
  static const surfaceHigh = Color(0xFFE8EAF1);
  static const inputBackground = Color(0xFFF7F7FA);
  static const inputBorder = Color(0xFFE8EAF1);
  static const radiusInput = 14.0;
  static const radiusButton = 14.0;
  static const radiusCard = 22.0;
  static const buttonHeight = 52.0;
  static const iconSmall = 18.0;
  static const iconMedium = 22.0;
  static const iconLarge = 28.0;
  static const ink = Color(0xFF1D2433);
  static const muted = Color(0xFF7A8499);
  static const primary = Color(0xFF000000);
  static const primaryContainer = Color(0xFF202124);
  static const secondary = Color(0xFF1D2433);
  static const socialGoogle = Color(0xFF4285F4);
  static const socialApple = Color(0xFF1D1B2A);
  static const accent = Color(0xFF00D1FF);
  static const error = Color(0xFF9B1C1C);
  static const errorSurface = Color(0xFFFFE5E5);
  static const success = Color(0xFF20C77A);
  static const warning = Color(0xFFF6A800);
}
```

## File: lib/theme/brand_theme.dart
```dart
import 'package:flutter/material.dart';
import 'app_theme_config.dart';

abstract final class BrandColors {
  static const background = AppThemeConfig.background;
  static const surfaceLow = AppThemeConfig.surfaceLow;
  static const surface = AppThemeConfig.surface;
  static const surfaceHigh = AppThemeConfig.surfaceHigh;
  static const inputBackground = AppThemeConfig.inputBackground;
  static const inputBorder = AppThemeConfig.inputBorder;
  static const radiusInput = AppThemeConfig.radiusInput;
  static const radiusButton = AppThemeConfig.radiusButton;
  static const radiusCard = AppThemeConfig.radiusCard;
  static const buttonHeight = AppThemeConfig.buttonHeight;
  static const iconSmall = AppThemeConfig.iconSmall;
  static const iconMedium = AppThemeConfig.iconMedium;
  static const iconLarge = AppThemeConfig.iconLarge;
  static const ink = AppThemeConfig.ink;
  static const muted = AppThemeConfig.muted;
  static const primary = AppThemeConfig.primary;
  static const primaryContainer = AppThemeConfig.primaryContainer;
  static const secondary = AppThemeConfig.secondary;
  static const socialGoogle = AppThemeConfig.socialGoogle;
  static const socialApple = AppThemeConfig.socialApple;
  static const accent = AppThemeConfig.accent;
  static const error = AppThemeConfig.error;
  static const errorSurface = AppThemeConfig.errorSurface;
  static const success = AppThemeConfig.success;
  static const warning = AppThemeConfig.warning;
}

ThemeData buildBrandTheme() {
  final scheme = ColorScheme.fromSeed(
    seedColor: BrandColors.primary,
    brightness: Brightness.light,
    primary: BrandColors.primary,
    onPrimary: Colors.white,
    secondary: BrandColors.secondary,
    surface: BrandColors.background,
  );

  return ThemeData(
    useMaterial3: true,
    fontFamily: 'Roboto',
    colorScheme: scheme,
    scaffoldBackgroundColor: BrandColors.background,
    cardTheme: CardThemeData(
      color: BrandColors.surface,
      elevation: 0,
      margin: EdgeInsets.zero,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(BrandColors.radiusCard),
      ),
    ),
    navigationBarTheme: NavigationBarThemeData(
      backgroundColor: BrandColors.surface,
      indicatorColor: BrandColors.primary.withValues(alpha: 0.12),
      elevation: 0,
      height: 72,
      labelTextStyle: WidgetStatePropertyAll(
        TextStyle(
          fontSize: 12,
          fontWeight: FontWeight.w700,
          color: BrandColors.muted,
        ),
      ),
      iconTheme: WidgetStateProperty.resolveWith((states) {
        return IconThemeData(
          color: states.contains(WidgetState.selected)
              ? BrandColors.primary
              : BrandColors.muted,
          size: BrandColors.iconMedium,
        );
      }),
    ),
    iconTheme: const IconThemeData(
      color: BrandColors.ink,
      size: BrandColors.iconMedium,
    ),
    appBarTheme: const AppBarTheme(
      backgroundColor: Colors.transparent,
      foregroundColor: BrandColors.ink,
      elevation: 0,
      centerTitle: false,
    ),
    inputDecorationTheme: InputDecorationTheme(
      filled: true,
      fillColor: BrandColors.inputBackground,
      labelStyle: const TextStyle(
        color: BrandColors.muted,
        fontWeight: FontWeight.w600,
      ),
      hintStyle: const TextStyle(color: Color(0xFF9E9EA0)),
      prefixIconColor: BrandColors.primary,
      contentPadding: const EdgeInsets.symmetric(horizontal: 20, vertical: 18),
      border: OutlineInputBorder(
        borderRadius: BorderRadius.circular(BrandColors.radiusInput),
        borderSide: BorderSide.none,
      ),
      enabledBorder: OutlineInputBorder(
        borderRadius: BorderRadius.circular(BrandColors.radiusInput),
        borderSide: const BorderSide(color: BrandColors.inputBorder),
      ),
      focusedBorder: OutlineInputBorder(
        borderRadius: BorderRadius.circular(BrandColors.radiusInput),
        borderSide: const BorderSide(color: BrandColors.primary, width: 2),
      ),
    ),
    filledButtonTheme: FilledButtonThemeData(
      style: FilledButton.styleFrom(
        backgroundColor: BrandColors.primary,
        foregroundColor: Colors.white,
        minimumSize: const Size.fromHeight(BrandColors.buttonHeight),
        elevation: 1,
        shadowColor: const Color(0x33000000),
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(BrandColors.radiusButton),
        ),
        textStyle: const TextStyle(fontWeight: FontWeight.w800, fontSize: 16),
      ),
    ),
    elevatedButtonTheme: ElevatedButtonThemeData(
      style: ElevatedButton.styleFrom(
        backgroundColor: BrandColors.primary,
        foregroundColor: Colors.white,
        minimumSize: const Size.fromHeight(BrandColors.buttonHeight),
        elevation: 1,
        shadowColor: const Color(0x33000000),
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(BrandColors.radiusButton),
        ),
        textStyle: const TextStyle(fontWeight: FontWeight.w800, fontSize: 16),
      ),
    ),
  );
}

class BrandMark extends StatelessWidget {
  const BrandMark({super.key, this.compact = false});

  final bool compact;

  @override
  Widget build(BuildContext context) {
    final size = compact ? 42.0 : 56.0;
    return Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        Container(
          width: size,
          height: size,
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(compact ? 14 : 20),
            color: BrandColors.primary,
            boxShadow: const [
              BoxShadow(
                color: Color(0x33000000),
                blurRadius: 16,
                offset: Offset(0, 6),
              ),
            ],
          ),
          child: Icon(
            Icons.directions_car_filled_rounded,
            color: Colors.white,
            size: compact ? 26 : 34,
          ),
        ),
        if (!compact) ...[
          const SizedBox(width: 12),
          const Text.rich(
            TextSpan(
              text: 'Velo',
              style: TextStyle(
                color: BrandColors.primary,
                fontSize: 30,
                fontWeight: FontWeight.w900,
                letterSpacing: -0.8,
              ),
              children: [
                TextSpan(
                  text: 'Direto',
                  style: TextStyle(
                    color: BrandColors.secondary,
                    fontWeight: FontWeight.w900,
                  ),
                ),
              ],
            ),
          ),
        ],
      ],
    );
  }
}

class SoftCard extends StatelessWidget {
  const SoftCard({
    super.key,
    required this.child,
    this.padding = const EdgeInsets.all(20),
  });

  final Widget child;
  final EdgeInsetsGeometry padding;

  @override
  Widget build(BuildContext context) {
    return Material(
      color: Colors.transparent,
      child: Container(
        padding: padding,
        decoration: BoxDecoration(
          color: BrandColors.surface.withValues(alpha: 0.92),
          borderRadius: BorderRadius.circular(28),
          border: Border.all(color: Colors.white.withValues(alpha: 0.9)),
          boxShadow: const [
            BoxShadow(
              color: Color(0x140B1C30),
              blurRadius: 26,
              offset: Offset(0, 12),
            ),
          ],
        ),
        child: child,
      ),
    );
  }
}
```

## File: lib/utils/app_logger.dart
```dart
import 'dart:developer' as dev;
import 'package:flutter/foundation.dart' show kReleaseMode;

/// Níveis de log em ordem crescente de severidade.
enum LogLevel { debug, info, warn, error }

/// Logger centralizado do app.
///
/// O nível mínimo é controlado via dart-define:
///   flutter run --dart-define=LOG_LEVEL=debug   (padrão em debug)
///   flutter build web --dart-define=LOG_LEVEL=info
///
/// Em RELEASE o padrão é `error` e o `print()` é desativado — assim nenhum
/// dado de requisição (rotas, coordenadas, ids) vaza no logcat da Play Store.
/// É possível forçar mais verbosidade em release apenas com
/// --dart-define=LOG_LEVEL=warn, para diagnóstico pontual de um build.
class AppLogger {
  static const String _levelEnv = String.fromEnvironment(
    'LOG_LEVEL',
    defaultValue: 'debug',
  );

  static LogLevel get minLevel {
    // Em release, sem dart-define explícito, só erro aparece.
    if (kReleaseMode && _levelEnv == 'debug') return LogLevel.error;
    switch (_levelEnv.toLowerCase()) {
      case 'info':
        return LogLevel.info;
      case 'warn':
      case 'warning':
        return LogLevel.warn;
      case 'error':
        return LogLevel.error;
      default:
        return LogLevel.debug;
    }
  }

  static bool get isVerbose => minLevel == LogLevel.debug;

  static void _emit(
    LogLevel level,
    String name,
    String message, {
    Object? error,
    StackTrace? stack,
  }) {
    if (level.index < minLevel.index) return;
    final prefix = switch (level) {
      LogLevel.debug => '🔍 DEBUG',
      LogLevel.info => 'ℹ️  INFO',
      LogLevel.warn => '⚠️  WARN',
      LogLevel.error => '❌ ERROR',
    };
    final ts = DateTime.now().toIso8601String();
    var line = '$prefix [$name] $message';
    if (error != null) line += ' | error: $error';
    if (stack != null && isVerbose) line += '\n$stack';
    dev.log('[$ts] $line', name: 'UberApp', level: level.index * 300);
    // print() só em debug: em release o dev.log já vai para o logcat com
    // o nível correto, e print() duplicaria tudo no stdout do dispositivo.
    if (!kReleaseMode) {
      // ignore: avoid_print
      print('[$ts] $line');
    }
  }

  static void debug(
    String name,
    String message, {
    Object? error,
    StackTrace? stack,
  }) => _emit(LogLevel.debug, name, message, error: error, stack: stack);

  static void info(
    String name,
    String message, {
    Object? error,
    StackTrace? stack,
  }) => _emit(LogLevel.info, name, message, error: error, stack: stack);

  static void warn(
    String name,
    String message, {
    Object? error,
    StackTrace? stack,
  }) => _emit(LogLevel.warn, name, message, error: error, stack: stack);

  static void error(
    String name,
    String message, {
    Object? error,
    StackTrace? stack,
  }) => _emit(LogLevel.error, name, message, error: error, stack: stack);

  /// Mede a latência de uma operação assíncrona e loga o resultado.
  static Future<T> timed<T>(
    String name,
    String operation,
    Future<T> Function() fn,
  ) async {
    final sw = Stopwatch()..start();
    try {
      final result = await fn();
      sw.stop();
      debug(name, '$operation ✓ (${sw.elapsedMilliseconds}ms)');
      return result;
    } catch (e, s) {
      sw.stop();
      error(
        name,
        '$operation ✗ FALHOU (${sw.elapsedMilliseconds}ms)',
        error: e,
        stack: s,
      );
      rethrow;
    }
  }
}
```

## File: lib/widgets/account_deletion_button.dart
```dart
import 'package:flutter/material.dart';
import 'package:go_router/go_router.dart';
import 'package:provider/provider.dart';

import '../providers/auth_provider.dart';

class AccountDeletionButton extends StatefulWidget {
  const AccountDeletionButton({super.key});

  @override
  State<AccountDeletionButton> createState() => _AccountDeletionButtonState();
}

class _AccountDeletionButtonState extends State<AccountDeletionButton> {
  bool _loading = false;

  Future<void> _deleteAccount() async {
    final password = await showDialog<String>(
      context: context,
      builder: (dialogContext) => const _DeleteAccountDialog(),
    );
    if (password == null || password.isEmpty || !mounted) return;

    setState(() => _loading = true);
    try {
      await context.read<AuthProvider>().deleteAccount(password);
      if (mounted) context.go('/login');
    } catch (error) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(error.toString().replaceFirst('Exception: ', '')),
        ),
      );
      setState(() => _loading = false);
    }
  }

  @override
  Widget build(BuildContext context) => TextButton.icon(
    onPressed: _loading ? null : _deleteAccount,
    icon: _loading
        ? const SizedBox(
            width: 16,
            height: 16,
            child: CircularProgressIndicator(strokeWidth: 2),
          )
        : const Icon(Icons.delete_outline_rounded),
    label: const Text('Excluir minha conta'),
    style: TextButton.styleFrom(foregroundColor: Colors.red.shade700),
  );
}

/// Diálogo de confirmação de exclusão de conta.
///
/// O controller pertence ao ciclo de vida deste widget e só é descartado em
/// [dispose], quando a árvore do diálogo já desmontou — disposições imediatas
/// após `showDialog` retornar disparam `'_dependents.isEmpty': is not true`.
class _DeleteAccountDialog extends StatefulWidget {
  const _DeleteAccountDialog();

  @override
  State<_DeleteAccountDialog> createState() => _DeleteAccountDialogState();
}

class _DeleteAccountDialogState extends State<_DeleteAccountDialog> {
  final _passwordController = TextEditingController();

  @override
  void dispose() {
    _passwordController.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => AlertDialog(
    title: const Text('Excluir conta?'),
    content: Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        const Text(
          'Essa ação remove seus dados pessoais, encerra a sessão e cancela '
          'corridas ativas. Ela não pode ser desfeita.',
        ),
        const SizedBox(height: 16),
        TextField(
          controller: _passwordController,
          obscureText: true,
          autofocus: true,
          decoration: const InputDecoration(
            labelText: 'Digite sua senha',
            prefixIcon: Icon(Icons.lock_outline_rounded),
          ),
        ),
      ],
    ),
    actions: [
      TextButton(
        onPressed: () => Navigator.of(context).pop(),
        child: const Text('Manter conta'),
      ),
      FilledButton(
        onPressed: () => Navigator.of(context).pop(_passwordController.text),
        style: FilledButton.styleFrom(backgroundColor: Colors.red),
        child: const Text('Excluir conta'),
      ),
    ],
  );
}
```

## File: lib/widgets/address_autocomplete_field.dart
```dart
import 'dart:async';

import 'package:flutter/material.dart';
import 'package:url_launcher/url_launcher.dart';

import '../services/maps_service.dart';
import '../services/learning_service.dart';
import '../theme/brand_theme.dart';

/// Campo de busca inteligente — usa a IA do backend (Cloudflare AI) para
/// entender intenções em linguagem natural e exibe seções dinâmicas por tipo.
class AddressAutocompleteField extends StatefulWidget {
  final String label;
  final String? hint;
  final ValueChanged<PlaceLocation>? onPlaceSelected;
  final VoidCallback? onSelectionStarted;
  final TextEditingController? controller;
  final Widget? suffixIcon;
  final String? Function(String?)? validator;
  final VoidCallback? onTap;
  final VoidCallback? onLocateOnMap;
  final ValueChanged<String>? onChanged;
  final bool autofocus;
  final TokenProvider? tokenProvider;
  final double? biasLat;
  final double? biasLng;

  const AddressAutocompleteField({
    super.key,
    required this.label,
    this.hint,
    this.onPlaceSelected,
    this.onSelectionStarted,
    this.controller,
    this.suffixIcon,
    this.validator,
    this.onTap,
    this.onLocateOnMap,
    this.onChanged,
    this.autofocus = false,
    this.tokenProvider,
    this.biasLat,
    this.biasLng,
  });

  @override
  State<AddressAutocompleteField> createState() =>
      _AddressAutocompleteFieldState();
}

class _AddressAutocompleteFieldState extends State<AddressAutocompleteField> {
  late final MapsService _maps;
  late final TextEditingController _textCtrl;
  late final FocusNode _focusNode;

  Timer? _debounce;
  int _querySeq = 0;
  bool _loading = false;
  bool _resolving = false;
  bool _suppressSearchOnTextChange = false;
  bool _selectionLocked = false;
  String? _selectedText;
  String _lastQuery = '';

  // Resultados por tipo (classificados pelo backend via IA)
  List<PlacePrediction> _options = const []; // endereços (kind=address)
  List<PlacePrediction> _places = const []; // estabelecimentos (kind=place)
  List<PlacePrediction> _products =
      const []; // produtos/serviços (kind=product|service)

  // Informações NLP vindas do backend
  String? _nlpKind;
  String? _nlpCategory;
  bool _nlpOpenNow = false;
  double _nlpConfidence = 0.0;
  String? _nlpCorrectedQuery;
  String? _nlpNotice;

  @override
  void initState() {
    super.initState();
    _maps = MapsService(tokenProvider: widget.tokenProvider);
    _textCtrl = widget.controller ?? TextEditingController();
    _focusNode = FocusNode();
    _textCtrl.addListener(_onControllerChanged);
    if (_textCtrl.text.trim().length >= 3) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted) _scheduleAnalysis(_textCtrl.text);
      });
    }
  }

  @override
  void dispose() {
    _querySeq++;
    _debounce?.cancel();
    _textCtrl.removeListener(_onControllerChanged);
    _focusNode.dispose();
    if (widget.controller == null) _textCtrl.dispose();
    _maps.dispose();
    super.dispose();
  }

  void _onControllerChanged() {
    widget.onChanged?.call(_textCtrl.text);
    if (_suppressSearchOnTextChange) return;
    if (_selectionLocked) {
      if (_textCtrl.text == _selectedText) return;
      _selectionLocked = false;
      _selectedText = null;
    }
    _scheduleAnalysis(_textCtrl.text);
  }

  void _scheduleAnalysis(String query) {
    if (_selectionLocked) return;
    _debounce?.cancel();
    _querySeq++;
    final normalized = query.trim().toLowerCase();
    if (normalized.length < 3) {
      if (mounted &&
          (_options.isNotEmpty ||
              _places.isNotEmpty ||
              _products.isNotEmpty ||
              _loading)) {
        setState(() {
          _options = const [];
          _places = const [];
          _products = const [];
          _nlpKind = null;
          _nlpCategory = null;
          _loading = false;
        });
      }
      return;
    }

    if (normalized == _lastQuery &&
        (_options.isNotEmpty || _places.isNotEmpty || _products.isNotEmpty))
      return;

    if (mounted) setState(() => _loading = true);
    _debounce = Timer(const Duration(milliseconds: 350), () async {
      final seq = ++_querySeq;
      final currentText = _textCtrl.text;
      if (!mounted || seq != _querySeq || _selectionLocked) return;
      await _searchWithAI(currentText, normalized);
    });
  }

  /// Motor de busca: chama o backend que usa Cloudflare AI para interpretar a
  /// intenção (sem detecção local de palavras-chave).
  Future<void> _searchWithAI(String query, String normalized) async {
    if (_selectionLocked) return;
    final seq = ++_querySeq;

    try {
      final allResults = await _maps.searchPlaces(
        query,
        language: 'pt-BR',
        biasLat: widget.biasLat,
        biasLng: widget.biasLng,
        radiusMeters: MapsService.defaultSearchRadiusMeters,
      );
      if (!mounted || seq != _querySeq || _selectionLocked) return;

      // Classifica pelo campo `kind` retornado pelo backend
      List<PlacePrediction> addresses = allResults
          .where((p) => p.kind == PlacePredictionKind.address)
          .take(5)
          .toList(growable: false);
      List<PlacePrediction> establishments = allResults
          .where((p) => p.kind == PlacePredictionKind.place)
          .take(6)
          .toList(growable: false);
      final prods = allResults
          .where(
            (p) =>
                p.kind == PlacePredictionKind.product ||
                p.kind == PlacePredictionKind.service,
          )
          .take(4)
          .toList(growable: false);

      // Fallback: se o backend enviou resultados mas a filtragem estrita por kind não separou nenhum,
      // exibe os resultados na lista de estabelecimentos ou endereços para a tela nunca ficar em branco.
      if (allResults.isNotEmpty &&
          addresses.isEmpty &&
          establishments.isEmpty &&
          prods.isEmpty) {
        establishments = allResults.take(6).toList(growable: false);
      }

      final nlp = _maps.lastNlp;
      setState(() {
        _lastQuery = normalized;
        _options = addresses;
        _places = establishments;
        _products = prods;
        _nlpKind = nlp?['kind'] as String?;
        _nlpCategory = nlp?['category'] as String?;
        _nlpOpenNow = nlp?['openNow'] as bool? ?? false;
        _nlpConfidence = (nlp?['confidence'] as num?)?.toDouble() ?? 0.0;
        _nlpCorrectedQuery = nlp?['correctedQuery'] as String?;
        _nlpNotice = nlp?['notice'] as String?;
        _loading = false;
      });
    } catch (_) {
      if (!mounted || seq != _querySeq || _selectionLocked) return;
      setState(() {
        _options = const [];
        _places = const [];
        _products = const [];
        _loading = false;
      });
    }
  }

  Future<void> _onSelected(PlacePrediction prediction) async {
    _debounce?.cancel();
    _querySeq++;
    _selectionLocked = true;
    _selectedText = prediction.description;
    _focusNode.unfocus();
    if (mounted) {
      setState(() {
        _options = const [];
        _places = const [];
        _products = const [];
        _loading = false;
        _resolving = true;
      });
    }

    // Coordenadas já embutidas? Resolve localmente sem chamada extra
    final inline = prediction.location;
    if (inline != null) {
      _maps.endSearchSession();
      final selectedText = inline.formattedAddress ?? prediction.description;
      _selectedText = selectedText;
      setState(() {
        _loading = false;
        _resolving = false;
      });
      _suppressSearchOnTextChange = true;
      _textCtrl.value = TextEditingValue(
        text: selectedText,
        selection: TextSelection.collapsed(offset: selectedText.length),
      );
      _suppressSearchOnTextChange = false;
      LearningService.instance.registerSelection(
        query: _lastQuery.isNotEmpty ? _lastQuery : _textCtrl.text,
        intent: _nlpCategory ?? '',
        label: inline.formattedAddress ?? prediction.description,
        tokenProvider: widget.tokenProvider,
      );
      widget.onSelectionStarted?.call();
      widget.onPlaceSelected?.call(inline);
      return;
    }

    setState(() {
      _resolving = true;
      _options = const [];
    });
    final sessionToken = prediction.meta?['sessionToken'] as String?;
    final details = await _maps.getPlaceDetails(
      prediction.placeId,
      sessionToken: sessionToken,
    );
    if (!mounted) return;
    setState(() => _resolving = false);
    if (details != null) {
      final selectedText = details.formattedAddress ?? prediction.description;
      _selectedText = selectedText;
      _suppressSearchOnTextChange = true;
      _textCtrl.value = TextEditingValue(
        text: selectedText,
        selection: TextSelection.collapsed(offset: selectedText.length),
      );
      _suppressSearchOnTextChange = false;
      if (sessionToken == null) {
        LearningService.instance.registerSelection(
          query: _lastQuery.isNotEmpty ? _lastQuery : _textCtrl.text,
          intent: _nlpCategory ?? '',
          label: details.formattedAddress ?? prediction.description,
          tokenProvider: widget.tokenProvider,
        );
      }
      widget.onSelectionStarted?.call();
      widget.onPlaceSelected?.call(details);
    }
  }

  /// Ao selecionar estabelecimento/produto: mostra bottom sheet se houver
  /// ações disponíveis; senão preenche o destino direto.
  void _onPlaceOrProductSelected(PlacePrediction place) {
    final lat = (place.meta?['lat'] as num?)?.toDouble();
    final lng = (place.meta?['lng'] as num?)?.toDouble();
    if (lat == null || lng == null) return;

    if (place.actions.hasAnyAction) {
      _focusNode.unfocus();
      showModalBottomSheet(
        context: context,
        isScrollControlled: true,
        backgroundColor: Colors.transparent,
        builder: (_) => _PlaceActionsSheet(
          place: place,
          onRideHere: () {
            Navigator.pop(context);
            _selectAsDestination(place, lat, lng);
          },
        ),
      );
    } else {
      _selectAsDestination(place, lat, lng);
    }
  }

  void _selectAsDestination(PlacePrediction place, double lat, double lng) {
    final name = place.mainText ?? '';
    final address = place.description;
    final formatted = name.isEmpty ? address : '$name, $address';
    _selectionLocked = true;
    _selectedText = formatted;
    _suppressSearchOnTextChange = true;
    _textCtrl.value = TextEditingValue(
      text: name.isNotEmpty ? name : address,
      selection: TextSelection.collapsed(
        offset: (name.isNotEmpty ? name : address).length,
      ),
    );
    _suppressSearchOnTextChange = false;
    setState(() {
      _places = const [];
      _products = const [];
      _options = const [];
    });
    LearningService.instance.registerSelection(
      query: _lastQuery,
      intent: _nlpCategory ?? '',
      label: formatted,
      tokenProvider: widget.tokenProvider,
    );
    widget.onSelectionStarted?.call();
    widget.onPlaceSelected?.call(
      PlaceLocation(lat: lat, lng: lng, formattedAddress: formatted),
    );
  }

  String _categoryToLabel(String cat) => switch (cat.toLowerCase()) {
    'dentist' => 'DENTISTAS PRÓXIMOS',
    'hospital' => 'HOSPITAIS E PRONTO-SOCORROS',
    'doctor' => 'MÉDICOS E CLÍNICAS',
    'pharmacy' => 'FARMÁCIAS',
    'restaurant' => 'RESTAURANTES',
    'food' => 'RESTAURANTES E LANCHONETES',
    'pet_store' => 'PET SHOPS',
    'beauty_salon' => 'SALÕES DE BELEZA',
    'gym' => 'ACADEMIAS',
    'supermarket' => 'SUPERMERCADOS',
    'school' => 'ESCOLAS E CURSOS',
    'bank' => 'BANCOS E CAIXAS',
    _ => 'ESTABELECIMENTOS PRÓXIMOS',
  };

  @override
  Widget build(BuildContext context) {
    final prefixIconData = switch (_nlpKind) {
      'place' => Icons.storefront_rounded,
      'product' => Icons.shopping_bag_rounded,
      'service' => Icons.handyman_rounded,
      _ => Icons.place_outlined,
    };
    final prefixIconColor = switch (_nlpKind) {
      'place' => const Color(0xFF1565C0),
      'product' => const Color(0xFFE65100),
      'service' => const Color(0xFF4A148C),
      _ => BrandColors.primary,
    };

    final field = TextField(
      controller: _textCtrl,
      focusNode: _focusNode,
      autofocus: widget.autofocus,
      decoration: InputDecoration(
        labelText: widget.label,
        floatingLabelBehavior: FloatingLabelBehavior.always,
        hintText: widget.hint ?? 'O que deseja ou para onde vai?',
        prefixIcon: Icon(prefixIconData, color: prefixIconColor),
        suffixIcon: _resolving || _loading
            ? const SizedBox(
                width: 20,
                height: 20,
                child: Padding(
                  padding: EdgeInsets.all(10),
                  child: CircularProgressIndicator(strokeWidth: 2),
                ),
              )
            : widget.suffixIcon,
      ),
      onTap: () {
        widget.onTap?.call();
        _scheduleAnalysis(_textCtrl.text);
      },
    );

    final content = Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        field,

        // ── Chip de IA: mostra intenção detectada pelo Cloudflare AI ──
        if (_nlpKind != null &&
            _nlpKind != 'address' &&
            _nlpCategory != null &&
            _nlpCategory!.isNotEmpty &&
            !_loading) ...[
          const SizedBox(height: 8),
          _AiIntentChip(
            kind: _nlpKind!,
            category: _nlpCategory!,
            openNow: _nlpOpenNow,
            confidence: _nlpConfidence,
            correctedQuery: _nlpCorrectedQuery,
          ),
        ],

        // Aviso quando IA não está disponível
        if (_nlpNotice != null && _nlpNotice!.isNotEmpty) ...[
          const SizedBox(height: 6),
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 4),
            child: Text(
              _nlpNotice!,
              style: const TextStyle(fontSize: 12, color: Colors.orange),
            ),
          ),
        ],

        // ── Seção: Estabelecimentos (kind=place) ──
        if (_places.isNotEmpty) ...[
          _SectionHeader(
            icon: Icons.storefront_rounded,
            label: _nlpCategory != null && _nlpCategory!.isNotEmpty
                ? _categoryToLabel(_nlpCategory!)
                : 'ESTABELECIMENTOS PRÓXIMOS',
            color: const Color(0xFF1565C0),
          ),
          _ResultList(
            items: _places,
            borderColor: const Color(0xFFBBDEFB),
            onTap: _onPlaceOrProductSelected,
          ),
          const SizedBox(height: 8),
        ],

        // ── Seção: Produtos e Serviços (kind=product|service) ──
        if (_products.isNotEmpty) ...[
          _SectionHeader(
            icon: Icons.shopping_bag_outlined,
            label: 'PRODUTOS E SERVIÇOS',
            color: const Color(0xFFE65100),
          ),
          _ResultList(
            items: _products,
            borderColor: const Color(0xFFFFCCBC),
            onTap: _onPlaceOrProductSelected,
          ),
          const SizedBox(height: 8),
        ],

        // ── Seção: Endereços (kind=address) ──
        if (_options.isNotEmpty) ...[
          const Padding(
            padding: EdgeInsets.fromLTRB(4, 14, 4, 6),
            child: Text(
              'DESTINOS SUGERIDOS',
              style: TextStyle(
                fontSize: 11,
                fontWeight: FontWeight.w800,
                letterSpacing: 1.0,
                color: BrandColors.muted,
              ),
            ),
          ),
          ConstrainedBox(
            constraints: const BoxConstraints(maxHeight: 430),
            child: ListView.builder(
              padding: EdgeInsets.zero,
              shrinkWrap: true,
              itemCount: _options.length + 1,
              itemBuilder: (context, index) {
                if (index == _options.length) {
                  return _LocateOnMap(onTap: widget.onLocateOnMap);
                }
                final option = _options[index];
                return InkWell(
                  onTap: () => _onSelected(option),
                  child: Padding(
                    padding: const EdgeInsets.symmetric(vertical: 9),
                    child: Row(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        _PlaceIcon(types: option.types),
                        const SizedBox(width: 14),
                        Expanded(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text(
                                option.mainText ?? option.description,
                                maxLines: 2,
                                overflow: TextOverflow.ellipsis,
                                style: const TextStyle(
                                  fontSize: 14,
                                  fontWeight: FontWeight.w700,
                                  color: Color(0xFF20232B),
                                ),
                              ),
                              if (option.secondaryText != null)
                                Text(
                                  option.secondaryText!,
                                  maxLines: 2,
                                  overflow: TextOverflow.ellipsis,
                                  style: const TextStyle(
                                    fontSize: 12,
                                    height: 1.35,
                                    color: Colors.blueGrey,
                                  ),
                                ),
                              const SizedBox(height: 6),
                              Row(
                                children: [
                                  if (option.metaLabel.isNotEmpty)
                                    Expanded(
                                      child: Text(
                                        option.metaLabel,
                                        style: const TextStyle(
                                          fontSize: 11,
                                          color: Colors.blueGrey,
                                        ),
                                      ),
                                    ),
                                  _VehicleFare(
                                    icon: Icons.directions_car_filled_rounded,
                                    label: option.fareLabel(motorcycle: false),
                                    color: const Color(0xFFE97917),
                                  ),
                                  const SizedBox(width: 8),
                                  _VehicleFare(
                                    icon: Icons.two_wheeler_rounded,
                                    label: option.fareLabel(motorcycle: true),
                                    color: const Color(0xFF168A55),
                                  ),
                                ],
                              ),
                            ],
                          ),
                        ),
                      ],
                    ),
                  ),
                );
              },
            ),
          ),
        ] else if (_loading)
          const Padding(
            padding: EdgeInsets.all(20),
            child: Center(child: CircularProgressIndicator(strokeWidth: 2)),
          )
        else if (_textCtrl.text.trim().length >= 3 &&
            _places.isEmpty &&
            _products.isEmpty)
          Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              const Padding(
                padding: EdgeInsets.fromLTRB(4, 18, 4, 10),
                child: Text(
                  'Nenhum lugar encontrado nesta região.',
                  style: TextStyle(fontSize: 13, color: Colors.blueGrey),
                ),
              ),
              _LocateOnMap(onTap: widget.onLocateOnMap),
            ],
          ),
      ],
    );

    if (widget.validator == null) return content;
    return FormField<String>(
      validator: widget.validator,
      builder: (state) => Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          content,
          if (state.hasError)
            Padding(
              padding: const EdgeInsets.only(top: 4, left: 12),
              child: Text(
                state.errorText!,
                style: const TextStyle(color: Colors.red, fontSize: 12),
              ),
            ),
        ],
      ),
    );
  }
}

// ─────────────────────────────────────────────────────────────────────────────
// Widgets auxiliares
// ─────────────────────────────────────────────────────────────────────────────

/// Chip que exibe a intenção reconhecida pela IA do backend.
class _AiIntentChip extends StatelessWidget {
  final String kind;
  final String category;
  final bool openNow;
  final double confidence;
  final String? correctedQuery;

  const _AiIntentChip({
    required this.kind,
    required this.category,
    required this.openNow,
    required this.confidence,
    this.correctedQuery,
  });

  IconData get _icon => switch (kind) {
    'place' => Icons.storefront_rounded,
    'product' => Icons.shopping_bag_rounded,
    'service' => Icons.handyman_rounded,
    _ => Icons.auto_awesome,
  };

  Color get _color => switch (kind) {
    'place' => const Color(0xFF1565C0),
    'product' => const Color(0xFFE65100),
    'service' => const Color(0xFF4A148C),
    _ => const Color(0xFF6A4DE8),
  };

  @override
  Widget build(BuildContext context) {
    final label = correctedQuery != null && correctedQuery!.isNotEmpty
        ? 'IA: $correctedQuery'
        : 'IA: $category';
    return Row(
      children: [
        Chip(
          avatar: Icon(_icon, size: 16, color: Colors.white),
          label: Text(
            label,
            style: const TextStyle(
              color: Colors.white,
              fontSize: 12,
              fontWeight: FontWeight.w700,
            ),
          ),
          backgroundColor: _color,
          padding: const EdgeInsets.symmetric(horizontal: 6),
          materialTapTargetSize: MaterialTapTargetSize.shrinkWrap,
        ),
        if (openNow) ...[
          const SizedBox(width: 8),
          const Chip(
            avatar: Icon(
              Icons.check_circle,
              size: 14,
              color: Color(0xFF2E7D32),
            ),
            label: Text(
              'Abertos agora',
              style: TextStyle(
                color: Color(0xFF2E7D32),
                fontSize: 11,
                fontWeight: FontWeight.w700,
              ),
            ),
            backgroundColor: Color(0xFFE8F5E9),
            padding: EdgeInsets.symmetric(horizontal: 4),
            materialTapTargetSize: MaterialTapTargetSize.shrinkWrap,
          ),
        ],
      ],
    );
  }
}

/// Cabeçalho de seção reutilizável.
class _SectionHeader extends StatelessWidget {
  final IconData icon;
  final String label;
  final Color color;

  const _SectionHeader({
    required this.icon,
    required this.label,
    required this.color,
  });

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.fromLTRB(4, 16, 4, 8),
    child: Row(
      children: [
        Icon(icon, size: 14, color: color),
        const SizedBox(width: 6),
        Text(
          label,
          style: TextStyle(
            fontSize: 11,
            fontWeight: FontWeight.w800,
            color: color,
            letterSpacing: .6,
          ),
        ),
      ],
    ),
  );
}

/// Lista de resultados com card reutilizável (place e product).
class _ResultList extends StatelessWidget {
  final List<PlacePrediction> items;
  final Color borderColor;
  final void Function(PlacePrediction) onTap;

  const _ResultList({
    required this.items,
    required this.borderColor,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) => ClipRRect(
    borderRadius: BorderRadius.circular(14),
    child: Container(
      decoration: BoxDecoration(
        color: Colors.white,
        border: Border.all(color: borderColor),
        borderRadius: BorderRadius.circular(14),
      ),
      child: ListView.separated(
        padding: EdgeInsets.zero,
        shrinkWrap: true,
        physics: const NeverScrollableScrollPhysics(),
        itemCount: items.length,
        separatorBuilder: (_, _) => const Divider(height: 1, indent: 56),
        itemBuilder: (context, i) =>
            _PlaceCard(place: items[i], onTap: () => onTap(items[i])),
      ),
    ),
  );
}

/// Card individual de estabelecimento ou produto com status aberto/fechado.
class _PlaceCard extends StatelessWidget {
  final PlacePrediction place;
  final VoidCallback onTap;

  const _PlaceCard({required this.place, required this.onTap});

  @override
  Widget build(BuildContext context) => InkWell(
    onTap: onTap,
    child: Padding(
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          CircleAvatar(
            radius: 20,
            backgroundColor: BrandColors.surfaceLow,
            child: _PlaceIcon(types: place.types),
          ),
          const SizedBox(width: 12),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  place.mainText ?? place.description,
                  style: const TextStyle(
                    fontSize: 15,
                    fontWeight: FontWeight.w600,
                    color: Color(0xFF1A1A2E),
                  ),
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                ),
                const SizedBox(height: 3),
                Text(
                  place.secondaryText ?? place.description,
                  style: TextStyle(fontSize: 13, color: BrandColors.muted),
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                ),
                if (place.distanceLabel.isNotEmpty ||
                    place.openStatusLabel != null)
                  Padding(
                    padding: const EdgeInsets.only(top: 4),
                    child: Row(
                      children: [
                        if (place.distanceLabel.isNotEmpty) ...[
                          Icon(
                            Icons.near_me,
                            size: 12,
                            color: BrandColors.muted.withValues(alpha: 0.7),
                          ),
                          const SizedBox(width: 3),
                          Text(
                            place.distanceLabel,
                            style: TextStyle(
                              fontSize: 12,
                              color: BrandColors.muted.withValues(alpha: 0.7),
                            ),
                          ),
                          const SizedBox(width: 8),
                        ],
                        if (place.openStatusLabel != null)
                          Container(
                            padding: const EdgeInsets.symmetric(
                              horizontal: 7,
                              vertical: 2,
                            ),
                            decoration: BoxDecoration(
                              color: place.openNow == true
                                  ? const Color(0xFFE8F5E9)
                                  : const Color(0xFFFFEBEE),
                              borderRadius: BorderRadius.circular(10),
                            ),
                            child: Text(
                              place.openStatusLabel!,
                              style: TextStyle(
                                fontSize: 11,
                                fontWeight: FontWeight.w700,
                                color: place.openNow == true
                                    ? const Color(0xFF2E7D32)
                                    : const Color(0xFFC62828),
                              ),
                            ),
                          ),
                      ],
                    ),
                  ),
              ],
            ),
          ),
          // Ícone de ação disponível
          if (place.actions.hasAnyAction)
            const Padding(
              padding: EdgeInsets.only(left: 8),
              child: Icon(
                Icons.chevron_right,
                color: Colors.blueGrey,
                size: 20,
              ),
            ),
        ],
      ),
    ),
  );
}

/// Bottom sheet com ações contextuais ao selecionar estabelecimento/produto.
class _PlaceActionsSheet extends StatelessWidget {
  final PlacePrediction place;
  final VoidCallback onRideHere;

  const _PlaceActionsSheet({required this.place, required this.onRideHere});

  @override
  Widget build(BuildContext context) {
    final name = place.mainText ?? place.description;
    final address = place.secondaryText ?? '';
    final actions = place.actions;

    return Transform.translate(
      offset: const Offset(0, -50),
      child: Container(
        decoration: const BoxDecoration(
          color: Colors.white,
          borderRadius: BorderRadius.vertical(top: Radius.circular(24)),
        ),
        padding: const EdgeInsets.fromLTRB(24, 16, 24, 32),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            // Handle
            Center(
              child: Container(
                width: 40,
                height: 4,
                decoration: BoxDecoration(
                  color: Colors.grey.shade300,
                  borderRadius: BorderRadius.circular(2),
                ),
              ),
            ),
            const SizedBox(height: 20),
            Text(
              name,
              style: const TextStyle(
                fontSize: 18,
                fontWeight: FontWeight.w800,
                color: Color(0xFF1A1A2E),
              ),
            ),
            if (address.isNotEmpty) ...[
              const SizedBox(height: 4),
              Text(
                address,
                style: const TextStyle(fontSize: 13, color: Colors.blueGrey),
              ),
            ],
            if (place.openStatusLabel != null) ...[
              const SizedBox(height: 8),
              Container(
                padding: const EdgeInsets.symmetric(
                  horizontal: 10,
                  vertical: 4,
                ),
                decoration: BoxDecoration(
                  color: place.openNow == true
                      ? const Color(0xFFE8F5E9)
                      : const Color(0xFFFFEBEE),
                  borderRadius: BorderRadius.circular(12),
                ),
                child: Text(
                  place.openStatusLabel!,
                  style: TextStyle(
                    fontSize: 13,
                    fontWeight: FontWeight.w700,
                    color: place.openNow == true
                        ? const Color(0xFF2E7D32)
                        : const Color(0xFFC62828),
                  ),
                ),
              ),
            ],
            const SizedBox(height: 24),
            const Divider(height: 1),
            const SizedBox(height: 16),

            // Ação: Pedir corrida
            if (actions.rideHere)
              _ActionButton(
                icon: Icons.directions_car_rounded,
                label: 'Pedir corrida até aqui',
                color: BrandColors.primary,
                onTap: onRideHere,
              ),

            // Ação: WhatsApp
            if (actions.whatsapp != null)
              _ActionButton(
                icon: Icons.message_rounded,
                label: 'Abrir WhatsApp',
                color: const Color(0xFF25D366),
                onTap: () => launchUrl(Uri.parse(actions.whatsapp!)),
              ),

            // Ação: Ligar
            if (actions.phone != null)
              _ActionButton(
                icon: Icons.phone_rounded,
                label: 'Ligar: ${actions.phone}',
                color: const Color(0xFF1565C0),
                onTap: () => launchUrl(Uri.parse('tel:${actions.phone}')),
              ),

            // Ação: Pedido online
            if (actions.orderUrl != null)
              _ActionButton(
                icon: Icons.shopping_cart_rounded,
                label: 'Fazer pedido online',
                color: const Color(0xFFE65100),
                onTap: () => launchUrl(Uri.parse(actions.orderUrl!)),
              ),

            // Ação: Site
            if (actions.websiteUrl != null)
              _ActionButton(
                icon: Icons.language_rounded,
                label: 'Ver site',
                color: Colors.blueGrey,
                onTap: () => launchUrl(Uri.parse(actions.websiteUrl!)),
              ),
          ],
        ),
      ),
    );
  }
}

class _ActionButton extends StatelessWidget {
  final IconData icon;
  final String label;
  final Color color;
  final VoidCallback onTap;

  const _ActionButton({
    required this.icon,
    required this.label,
    required this.color,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) => InkWell(
    onTap: onTap,
    borderRadius: BorderRadius.circular(14),
    child: Padding(
      padding: const EdgeInsets.symmetric(vertical: 12),
      child: Row(
        children: [
          CircleAvatar(
            radius: 20,
            backgroundColor: color.withValues(alpha: 0.12),
            child: Icon(icon, color: color, size: 22),
          ),
          const SizedBox(width: 16),
          Text(
            label,
            style: TextStyle(
              fontSize: 15,
              fontWeight: FontWeight.w700,
              color: color,
            ),
          ),
        ],
      ),
    ),
  );
}

class _LocateOnMap extends StatelessWidget {
  final VoidCallback? onTap;
  const _LocateOnMap({this.onTap});

  @override
  Widget build(BuildContext context) => InkWell(
    onTap: onTap,
    child: const Padding(
      padding: EdgeInsets.fromLTRB(0, 14, 0, 16),
      child: Row(
        children: [
          CircleAvatar(
            radius: 20,
            backgroundColor: Color(0xFFEAF0FF),
            child: Icon(Icons.map_rounded, color: Color(0xFF8F00FF)),
          ),
          SizedBox(width: 12),
          Text(
            'Localizar no mapa',
            style: TextStyle(
              fontSize: 14,
              fontWeight: FontWeight.w800,
              color: Color(0xFF8F00FF),
            ),
          ),
        ],
      ),
    ),
  );
}

class _PlaceIcon extends StatelessWidget {
  final List<String> types;
  const _PlaceIcon({required this.types});

  @override
  Widget build(BuildContext context) {
    final type = types.join(' ');
    final icon = type.contains('restaurant') || type.contains('food')
        ? Icons.restaurant_rounded
        : type.contains('pharmacy')
        ? Icons.local_pharmacy_rounded
        : type.contains('hospital') || type.contains('doctor')
        ? Icons.local_hospital_rounded
        : type.contains('dentist')
        ? Icons.medical_services_rounded
        : type.contains('pet')
        ? Icons.pets_rounded
        : type.contains('supermarket') || type.contains('grocery')
        ? Icons.shopping_cart_rounded
        : type.contains('bank')
        ? Icons.account_balance_rounded
        : type.contains('school')
        ? Icons.school_rounded
        : type.contains('gas_station')
        ? Icons.local_gas_station_rounded
        : type.contains('beauty') || type.contains('hair')
        ? Icons.face_retouching_natural_rounded
        : type.contains('gym') || type.contains('sports')
        ? Icons.fitness_center_rounded
        : type.contains('route') || type.contains('street_address')
        ? Icons.route_rounded
        : type.contains('establishment') || type.contains('point_of_interest')
        ? Icons.storefront_rounded
        : Icons.place_outlined;
    return Icon(icon, size: 21, color: BrandColors.primary);
  }
}

class _VehicleFare extends StatelessWidget {
  final IconData icon;
  final String label;
  final Color color;

  const _VehicleFare({
    required this.icon,
    required this.label,
    required this.color,
  });

  @override
  Widget build(BuildContext context) => Container(
    padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
    decoration: BoxDecoration(
      color: color.withValues(alpha: 0.10),
      borderRadius: BorderRadius.circular(8),
    ),
    child: Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        Icon(icon, size: 19, color: color),
        const SizedBox(width: 5),
        Text(
          label,
          style: TextStyle(
            fontSize: 13,
            fontWeight: FontWeight.w900,
            color: color,
          ),
        ),
      ],
    ),
  );
}
```

## File: lib/widgets/block_renderer.dart
```dart
import 'package:flutter/material.dart';

import '../models/home_layout.dart';

/// Monta um bloco. Recebe o contexto e a definição vinda do banco.
typedef BlockBuilder = Widget Function(BuildContext context, LayoutBlock block);

/// Desenha uma tela a partir dos blocos vindos do banco.
///
/// A tela informa como montar cada tipo de bloco: os valores (controladores,
/// callbacks) continuam no código — só a *apresentação* vem do servidor. Isso
/// evita um "app dentro do app", onde qualquer campo novo exigiria build.
class BlockRenderer extends StatelessWidget {
  const BlockRenderer({
    super.key,
    required this.layout,
    required this.builders,
    this.hasDestination = false,
    this.isAvailable = false,
  });

  final HomeLayout layout;
  final Map<String, BlockBuilder> builders;
  final bool hasDestination;
  final bool isAvailable;

  @override
  Widget build(BuildContext context) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        for (final block in layout.blocks)
          if (block.isVisible(
            hasDestination: hasDestination,
            isAvailable: isAvailable,
          ))
            _slot(context, block),
      ],
    );
  }

  Widget _slot(BuildContext context, LayoutBlock block) {
    final builder = builders[block.type];
    // Tipo desconhecido é ignorado em silencio: o app pode ser mais antigo que
    // o painel, e um bloco novo nunca pode derrubar a tela.
    if (builder == null) return const SizedBox.shrink();
    return builder(context, block);
  }
}

/// Widgets reutilizáveis dos blocos genéricos. Cada um é 100% configurável por
/// `props` — o código não carrega nenhum texto, cor ou tamanho.
class LayoutBlocks {
  const LayoutBlocks._();

  /// Linha informativa estática para layouts genéricos de perfil.
  static Widget listRow(BuildContext context, LayoutBlock block) {
    final icon = switch (block.props['icon']) {
      'person' => Icons.person_outline,
      'vehicle' => Icons.directions_car_outlined,
      'location' => Icons.location_on_outlined,
      'info' => Icons.info_outline,
      _ => Icons.chevron_right,
    };
    final subtitle = block.props['subtitle'];
    return ListTile(
      contentPadding: EdgeInsets.zero,
      leading: Icon(icon),
      title: Text(block.title ?? block.textOr('', 'text')),
      subtitle: subtitle is String && subtitle.isNotEmpty ? Text(subtitle) : null,
      trailing: block.props['showChevron'] == false
          ? null
          : const Icon(Icons.chevron_right),
    );
  }

  /// Banner informativo configurado no painel.
  static Widget banner(BuildContext context, LayoutBlock block) {
    final theme = Theme.of(context);
    final background = block.colorOr(
      theme.colorScheme.primaryContainer,
      'backgroundColor',
    );
    final foreground = block.colorOr(
      theme.colorScheme.onPrimaryContainer,
      'textColor',
    );
    final message = block.textOr('', 'text');
    return Container(
      width: double.infinity,
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(
        color: background,
        borderRadius: BorderRadius.circular(10),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          if (block.title?.isNotEmpty == true)
            Text(
              block.title!,
              style: theme.textTheme.titleSmall?.copyWith(
                color: foreground,
                fontWeight: FontWeight.w700,
              ),
            ),
          if (message.isNotEmpty) ...[
            if (block.title?.isNotEmpty == true) ...[const SizedBox(height: 4)],
            Text(
              message,
              style: theme.textTheme.bodyMedium?.copyWith(color: foreground),
            ),
          ],
        ],
      ),
    );
  }

  /// Título do AppBar. Não entra na Column: use [BlockRenderer.appBarTitle].
  static String? appBarTitle(HomeLayout layout) {
    return layout.screenTitle;
  }

  /// `text_block`: texto estático com um de cinco estilos.
  static Widget text(BuildContext context, LayoutBlock block) {
    final style = switch (block.props['style']) {
      'headline' => Theme.of(context).textTheme.headlineSmall,
      'subtitle' => Theme.of(context).textTheme.titleMedium,
      'caption' => Theme.of(context).textTheme.bodySmall,
      'button' => Theme.of(context).textTheme.labelLarge,
      _ => Theme.of(context).textTheme.bodyMedium,
    };
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 4),
      child: Text(block.textOr('', 'text'), style: style),
    );
  }

  /// `spacer`: espaço vertical configurável (`size` em pixels).
  static Widget spacer(LayoutBlock block) {
    final size = (block.props['size'] is num)
        ? (block.props['size'] as num).toDouble()
        : 16.0;
    return SizedBox(height: size.clamp(0.0, 200.0));
  }

  /// `divider`.
  static Widget divider(BuildContext context, LayoutBlock block) {
    final height = (block.props['height'] is num)
        ? (block.props['height'] as num).toDouble()
        : 1.0;
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 12),
      child: Divider(
        height: height.clamp(0.0, 20.0),
        color: Theme.of(context).dividerColor,
      ),
    );
  }

  /// Teclado declarado no servidor, dentro dos limites aceitos pelo Flutter.
  static TextInputType keyboardOf(LayoutBlock block) {
    final props = block.props;
    if (props['keyboard'] == 'number') {
      return const TextInputType.numberWithOptions(decimal: true);
    }
    if (props['keyboard'] == 'email') return TextInputType.emailAddress;
    if (props['keyboard'] == 'phone') return TextInputType.phone;
    if (props['keyboard'] == 'plate') return TextInputType.text;
    return TextInputType.text;
  }

  /// Caixa alta configurável (`uppercase`) — usado em placa.
  static TextCapitalization capitalizationOf(LayoutBlock block) =>
      block.props['uppercase'] == true
      ? TextCapitalization.characters
      : TextCapitalization.none;
}
```

## File: lib/widgets/mapbox_map_widget_types.dart
```dart
import 'package:flutter/material.dart';

/// Tipos compartilhados entre o MapboxMapWidget nativo e o stub Web,
/// sem importar o SDK (que não compila para Web).
class MapboxMarker {
  final Object position;
  final bool isDestination; // true = vermelho, false = roxo
  final String? id;
  final String? title;

  const MapboxMarker({
    required this.position,
    this.isDestination = false,
    this.id,
    this.title,
  });
}

/// Linha de rota extra (ex: motorista->passageiro em azul, viagem em verde).
class MapboxRouteLine {
  final List<Object> points;
  final Color color;
  final double width;

  const MapboxRouteLine({
    required this.points,
    required this.color,
    this.width = 5.0,
  });
}

/// Marcador de veículo (carro/moto) com suporte a caminho do asset e direção (heading).
class MapboxVehicleMarker extends MapboxMarker {
  final String assetPath;
  final double? heading;
  final bool pulsing;

  const MapboxVehicleMarker({
    required super.position,
    required this.assetPath,
    this.heading,
    this.pulsing = false,
    super.id,
    super.title,
  });
}
```

## File: lib/widgets/mapbox_map_widget_web.dart
```dart
import 'package:flutter/material.dart';
import 'package:flutter_map/flutter_map.dart';
import 'package:latlong2/latlong.dart';

import '../constants/api_config.dart';
import 'mapbox_map_widget_types.dart';

export 'mapbox_map_widget_types.dart';

/// Tipos stub que replicam a API do `mapbox_maps_flutter` para Web.
///
/// O plugin `mapbox_maps_flutter` não tem suporte a Web, então criamos
/// versões leves destes tipos para que o mesmo código compile tanto
/// no mobile (SDK nativo) quanto na Web (FlutterMap).
///
/// - [Position] — coordenada Mapbox (ordem GeoJSON: lng, lat).
/// - [MapboxMap] — wrapper sobre [MapController] com método
///   [flyTo] compatível com a SDK nativa.
/// - [Point], [CameraOptions], [MapAnimationOptions] — suportam apenas
///   os campos usados pelo app (`center` / `zoom` / `duration`).
class Position {
  final num lng;
  final num lat;
  Position(this.lng, this.lat);
}

class Point {
  final Position coordinates;
  const Point({required this.coordinates});
}

class CameraOptions {
  final Point? center;
  final double? zoom;
  const CameraOptions({this.center, this.zoom});
}

class MapAnimationOptions {
  final double? duration;
  const MapAnimationOptions({this.duration});
}

/// Stub de controlador de mapa para Web.
///
/// Envolve um [MapController] do flutter_map e expõe [flyTo],
/// compatível com a assinatura do SDK nativo.
class MapboxMap {
  final MapController controller;
  MapboxMap(this.controller);

  /// Move a câmera — espelha `MapboxMap.flyTo`.
  Future<void> flyTo(
    CameraOptions options, [
    MapAnimationOptions? animationOptions,
  ]) async {
    final center = options.center?.coordinates;
    if (center == null) return;
    final target = LatLng(center.lat.toDouble(), center.lng.toDouble());
    final zoom = options.zoom ?? controller.camera.zoom;
    controller.move(target, zoom);
  }
}

/// Web fallback real do [MapboxMapWidget] nativo.
///
/// Renderiza um `FlutterMap` com tiles raster do Mapbox Streets
/// (mesmo estilo do SDK nativo). Quando não há token público,
/// usa tiles OpenStreetMap como fallback de custo zero.
class MapboxMapWidget extends StatefulWidget {
  final Position initialCenter;
  final double initialZoom;
  final List<MapboxMarker> markers;
  final List<Position> routePoints;
  final Color routeColor;
  final void Function(Position point)? onTap;
  final bool myLocationEnabled;
  final Position? myLocation;
  final void Function(MapboxMap controller)? onMapCreated;
  final List<MapboxRouteLine>? extraRoutes;

  const MapboxMapWidget({
    super.key,
    required this.initialCenter,
    this.initialZoom = 14,
    this.markers = const [],
    this.routePoints = const [],
    this.routeColor = const Color(0xFF8F00FF),
    this.onTap,
    this.myLocationEnabled = false,
    this.myLocation,
    this.onMapCreated,
    this.extraRoutes,
  });

  @override
  State<MapboxMapWidget> createState() => _MapboxMapWidgetWebState();
}

class _MapboxMapWidgetWebState extends State<MapboxMapWidget> {
  late final MapController _controller = MapController();

  @override
  void initState() {
    super.initState();
    widget.onMapCreated?.call(MapboxMap(_controller));
  }

  String _tileUrl() {
    final styleId = ApiConfig.mapboxStyle.replaceFirst('mapbox://styles/', '');
    final token = ApiConfig.mapboxPublicToken;
    return 'https://api.mapbox.com/styles/v1/$styleId'
        '/tiles/256/{z}/{x}/{y}@2x?access_token=$token';
  }

  LatLng _ll(Object p) {
    if (p is Position) return LatLng(p.lat.toDouble(), p.lng.toDouble());
    final lat = (p as dynamic).latitude as num;
    final lng = (p as dynamic).longitude as num;
    return LatLng(lat.toDouble(), lng.toDouble());
  }

  @override
  Widget build(BuildContext context) {
    return FlutterMap(
      mapController: _controller,
      options: MapOptions(
        initialCenter: _ll(widget.initialCenter),
        initialZoom: widget.initialZoom,
        maxZoom: 19,
        minZoom: 3,
        onTap: widget.onTap == null
            ? null
            : (_, point) =>
                  widget.onTap!(Position(point.longitude, point.latitude)),
      ),
      children: [
        if (ApiConfig.hasMapboxToken)
          TileLayer(
            urlTemplate: _tileUrl(),
            userAgentPackageName: 'com.velodireto.app',
            maxZoom: 19,
          )
        else
          const ColoredBox(
            color: Color(0xFFEDE7F6),
            child: Center(child: Text('Configure MAPBOX_PUBLIC_TOKEN')),
          ),
        if (widget.routePoints.length >= 2)
          PolylineLayer(
            polylines: [
              Polyline(
                points: widget.routePoints.map(_ll).toList(),
                color: widget.routeColor,
                strokeWidth: 5,
                borderColor: Colors.white.withValues(alpha: 0.4),
                borderStrokeWidth: 2,
              ),
            ],
          ),
        if ((widget.extraRoutes ?? const []).any((r) => r.points.length >= 2))
          PolylineLayer(
            polylines: [
              for (final r in widget.extraRoutes!)
                if (r.points.length >= 2)
                  Polyline(
                    points: r.points.map(_ll).toList(),
                    color: r.color,
                    strokeWidth: 5,
                    borderColor: Colors.white.withValues(alpha: 0.4),
                    borderStrokeWidth: 2,
                  ),
            ],
          ),
        if (widget.markers.isNotEmpty ||
            (widget.myLocationEnabled && widget.myLocation != null))
          MarkerLayer(
            markers: [
              if (widget.myLocationEnabled && widget.myLocation != null)
                _dot(
                  point: _ll(widget.myLocation!),
                  color: const Color(0xFF8F00FF),
                  size: 28,
                  borderWidth: 3,
                  borderColor: Colors.white,
                ),
              for (final m in widget.markers)
                _dot(
                  point: _ll(m.position),
                  color: m is MapboxVehicleMarker
                      ? Colors.white
                      : (m.isDestination
                            ? Colors.red
                            : const Color(0xFF8F00FF)),
                  backgroundOpacity: m is MapboxVehicleMarker ? 0.70 : 0.18,
                  size: m is MapboxVehicleMarker ? 34 : 28,
                  borderWidth: 3,
                  borderColor: Colors.white,
                  child: m is MapboxVehicleMarker
                      ? Image.asset(m.assetPath, width: 28, height: 28)
                      : null,
                ),
            ],
          ),
        RichAttributionWidget(
          attributions: [
            if (ApiConfig.hasMapboxToken)
              const TextSourceAttribution('© Mapbox'),
          ],
        ),
      ],
    );
  }

  Marker _dot({
    required LatLng point,
    required Color color,
    double size = 28,
    double borderWidth = 3,
    Color borderColor = Colors.white,
    double backgroundOpacity = 0.18,
    Widget? child,
  }) => Marker(
    point: point,
    width: size,
    height: size,
    child: Container(
      decoration: BoxDecoration(
        color: color.withValues(alpha: backgroundOpacity),
        shape: BoxShape.circle,
        border: Border.all(color: borderColor, width: borderWidth),
      ),
      child:
          child ??
          const Center(
            child: Icon(Icons.location_on, color: Color(0xFF8F00FF), size: 16),
          ),
    ),
  );
}

/// Converte [LatLng] (latlong2) em [Position] (stub Mapbox Web).
Position positionFromLatLng(dynamic point) {
  final p = point as LatLng;
  return Position(p.longitude, p.latitude);
}
```

## File: lib/widgets/mapbox_map_widget.dart
```dart
export 'mapbox_map_widget_web.dart';
```

## File: lib/widgets/mapbox_web_fallback_stub.dart
```dart
import 'package:flutter/material.dart';
import 'package:mapbox_maps_flutter/mapbox_maps_flutter.dart' show Position;

import '../constants/api_config.dart';
import 'mapbox_web_fallback.dart' show MapboxWebFallback;
import 'mapbox_map_widget.dart' show MapboxMarker, MapboxRouteLine;

// Re-exporta os tipos usados pelas telas para não precisarem importar
// o SDK nativo (que quebraria o build Web).
export 'mapbox_map_widget.dart'
    show MapboxMarker, MapboxRouteLine, MapboxVehicleMarker, positionFromLatLng;

/// Fachada de mapa multiplataforma.
///
/// - Android/iOS: SDK nativo Mapbox via `MapboxMapWidget`.
/// - Web: `MapboxWebFallback` (flutter_map + tiles raster Mapbox Streets,
///   com fallback OSM quando não há token público).
///
/// Importar *este* arquivo (e não `mapbox_maps_flutter` direto) permite
/// compilar para Web sem quebrar — o SDK nativo não tem suporte a Web e
/// seus platform views lançam `UnimplementedError` no Chrome.
class CrossPlatformMap extends StatelessWidget {
  final Position initialCenter;
  final double initialZoom;
  final List<MapboxMarker> markers;
  final List<Position> routePoints;
  final Color routeColor;
  final void Function(Position point)? onTap;
  final bool myLocationEnabled;
  final Position? myLocation;
  final List<MapboxRouteLine>? extraRoutes;
  final void Function(dynamic controller)? onMapCreated;

  const CrossPlatformMap({
    super.key,
    required this.initialCenter,
    this.initialZoom = 14,
    this.markers = const [],
    this.routePoints = const [],
    this.routeColor = const Color(0xFF8F00FF),
    this.onTap,
    this.myLocationEnabled = false,
    this.myLocation,
    this.extraRoutes,
    this.onMapCreated,
  });

  @override
  Widget build(BuildContext context) {
    return MapboxWebFallback(
      initialCenter: initialCenter,
      initialZoom: initialZoom,
      markers: markers,
      routePoints: routePoints,
      routeColor: routeColor,
      onTap: onTap,
      myLocationEnabled: myLocationEnabled,
      myLocation: myLocation,
      extraRoutes: extraRoutes,
    );
  }
}

/// Indica se o mapa vetorial nativo está disponível nesta plataforma.
/// Útil para logs/telemetria; API pública mantida para compatibilidade.
bool get isNativeMapboxAvailable => !ApiConfig.hasMapboxToken ? false : false;
```

## File: lib/widgets/mapbox_web_fallback.dart
```dart
import 'package:flutter/material.dart';
import 'package:flutter_map/flutter_map.dart';
import 'package:latlong2/latlong.dart';
import 'package:mapbox_maps_flutter/mapbox_maps_flutter.dart' show Position;

import '../constants/api_config.dart';
import 'mapbox_map_widget.dart' show MapboxMarker, MapboxRouteLine;

/// Fallback Web do mapa Mapbox (raster tiles).
///
/// O mapbox_maps_flutter nao tem suporte a Web, entao aqui usamos
/// flutter_map com tiles Mapbox Streets (mesmo estilo do SDK nativo).
/// API intencionalmente igual a [MapboxMapWidget] nativo.
class MapboxWebFallback extends StatelessWidget {
  final Position initialCenter;
  final double initialZoom;
  final List<MapboxMarker> markers;
  final List<Position> routePoints;
  final Color routeColor;
  final void Function(Position point)? onTap;
  final bool myLocationEnabled;
  final Position? myLocation;
  final List<MapboxRouteLine>? extraRoutes;

  const MapboxWebFallback({
    super.key,
    required this.initialCenter,
    this.initialZoom = 14,
    this.markers = const [],
    this.routePoints = const [],
    this.routeColor = const Color(0xFF8F00FF),
    this.onTap,
    this.myLocationEnabled = false,
    this.myLocation,
    this.extraRoutes,
  });

  static LatLng _ll(Object p) {
    if (p is Position) return LatLng(p.lat.toDouble(), p.lng.toDouble());
    final lat = (p as dynamic).latitude as num;
    final lng = (p as dynamic).longitude as num;
    return LatLng(lat.toDouble(), lng.toDouble());
  }

  String get _tileUrl {
    // mapboxStyle = 'mapbox://styles/mapbox/streets-v12' -> id 'mapbox/streets-v12'
    var styleId = ApiConfig.mapboxStyle.replaceFirst('mapbox://styles/', '');
    if (styleId.isEmpty) styleId = 'mapbox/streets-v12';
    final token = ApiConfig.mapboxPublicToken;
    return 'https://api.mapbox.com/styles/v1/$styleId'
        '/tiles/256/{z}/{x}/{y}@2x?access_token=$token';
  }

  @override
  Widget build(BuildContext context) {
    return FlutterMap(
      options: MapOptions(
        initialCenter: _ll(initialCenter),
        initialZoom: initialZoom,
        maxZoom: 19,
        minZoom: 3,
        onTap: onTap == null
            ? null
            : (_, ll) => onTap!(Position(ll.longitude, ll.latitude)),
      ),
      children: [
        if (ApiConfig.hasMapboxToken)
          TileLayer(
            urlTemplate: _tileUrl,
            userAgentPackageName: 'com.velodireto.app',
            maxZoom: 19,
          )
        else
          const ColoredBox(
            color: Color(0xFFEDE7F6),
            child: Center(child: Text('Configure MAPBOX_PUBLIC_TOKEN')),
          ),
        if (routePoints.length >= 2)
          PolylineLayer(
            polylines: [
              Polyline(
                points: routePoints.map(_ll).toList(),
                color: routeColor,
                strokeWidth: 5,
                borderColor: Colors.white.withValues(alpha: 0.4),
                borderStrokeWidth: 2,
              ),
            ],
          ),
        if ((extraRoutes ?? const []).any((r) => r.points.length >= 2))
          PolylineLayer(
            polylines: [
              for (final r in extraRoutes!)
                if (r.points.length >= 2)
                  Polyline(
                    points: r.points.map(_ll).toList(),
                    color: r.color,
                    strokeWidth: 5,
                    borderColor: Colors.white.withValues(alpha: 0.4),
                    borderStrokeWidth: 2,
                  ),
            ],
          ),
        MarkerLayer(
          markers: [
            if (myLocationEnabled && myLocation != null)
              _dot(point: _ll(myLocation!), color: const Color(0xFF8F00FF)),
            for (final m in markers)
              _dot(
                point: _ll(m.position),
                color: m.isDestination
                    ? Colors.red
                    : const Color(0xFF8F00FF),
              ),
          ],
        ),
        RichAttributionWidget(
          attributions: [
            if (ApiConfig.hasMapboxToken)
              const TextSourceAttribution('© Mapbox'),
          ],
        ),
      ],
    );
  }

  Marker _dot({required LatLng point, required Color color}) => Marker(
        point: point,
        width: 28,
        height: 28,
        child: Container(
          decoration: BoxDecoration(
            color: color,
            shape: BoxShape.circle,
            border: Border.all(color: Colors.white, width: 3),
            boxShadow: const [
              BoxShadow(color: Colors.black26, blurRadius: 4),
            ],
          ),
        ),
      );
}
```

## File: lib/widgets/notifying_driver_card.dart
```dart
import 'package:flutter/material.dart';

import '../models/service_model.dart';
import '../theme/brand_theme.dart';

/// Card exibido ao passageiro enquanto a corrida está sendo notificada.
///
/// Mostra o veículo do prestador que recebeu a notificação e, logo abaixo,
/// um círculo pulsante indicando que o prestador ainda não respondeu.
/// Não aparece quando a corrida já tem motorista atribuído.
class NotifyingDriverCard extends StatefulWidget {
  final List<NotifiedDriver> drivers;
  /// Texto do estágio exibido no cabeçalho (ex.: "Aguardando resposta").
  final String statusLabel;

  const NotifyingDriverCard({
    super.key,
    required this.drivers,
    required this.statusLabel,
  });

  @override
  State<NotifyingDriverCard> createState() => _NotifyingDriverCardState();
}

class _NotifyingDriverCardState extends State<NotifyingDriverCard>
    with SingleTickerProviderStateMixin {
  late final AnimationController _pulse;

  @override
  void initState() {
    super.initState();
    _pulse = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 1600),
    )..repeat();
  }

  @override
  void dispose() {
    _pulse.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    if (widget.drivers.isEmpty) return const SizedBox.shrink();
    return Container(
      width: double.infinity,
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(
        color: const Color(0xFFF7F9FD),
        borderRadius: BorderRadius.circular(18),
        border: Border.all(color: const Color(0xFFDCE5F4)),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              const Text(
                'MOTORISTA NOTIFICADO',
                style: TextStyle(
                  fontSize: 11,
                  fontWeight: FontWeight.w800,
                  letterSpacing: 1,
                  color: BrandColors.muted,
                ),
              ),
              const Spacer(),
              Text(
                widget.statusLabel,
                style: const TextStyle(
                  fontSize: 11,
                  fontWeight: FontWeight.w800,
                  color: BrandColors.primary,
                ),
              ),
            ],
          ),
          const SizedBox(height: 12),
          ...widget.drivers.map(_driverRow),
          _pulseFooter(),
        ],
      ),
    );
  }

  Widget _driverRow(NotifiedDriver driver) {
    final color = driver.isMoto ? BrandColors.success : BrandColors.warning;
    final description = [
      driver.vehicleColor,
      driver.vehicleModel,
    ].whereType<String>().where((value) => value.isNotEmpty).join(' • ');
    return Padding(
      padding: const EdgeInsets.only(bottom: 10),
      child: Row(
        children: [
          Container(
            width: 52,
            height: 44,
            padding: const EdgeInsets.all(5),
            decoration: BoxDecoration(
              color: Colors.white,
              borderRadius: BorderRadius.circular(12),
            ),
            child: Image.asset(
              driver.isMoto
                  ? 'assets/map_markers/motorcycle.png'
                  : 'assets/map_markers/car.png',
              fit: BoxFit.contain,
            ),
          ),
          const SizedBox(width: 12),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  driver.name,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: const TextStyle(
                    fontSize: 15,
                    fontWeight: FontWeight.w900,
                    color: BrandColors.ink,
                  ),
                ),
                Text(
                  [
                    driver.isMoto ? 'Moto' : 'Carro',
                    if (description.isNotEmpty) description,
                    if (driver.vehiclePlate != null &&
                        driver.vehiclePlate!.isNotEmpty)
                      driver.vehiclePlate!,
                  ].join(' • '),
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: const TextStyle(
                    fontSize: 12,
                    color: BrandColors.muted,
                  ),
                ),
              ],
            ),
          ),
          // Ponto pulsante por motorista: confirma que a notificação saiu.
          _PulseDot(color: color, animation: _pulse),
        ],
      ),
    );
  }

  /// Rodapé com círculo pulsante grande + texto do estágio.
  Widget _pulseFooter() {
    return Column(
      children: [
        SizedBox(
          width: 64,
          height: 64,
          child: AnimatedBuilder(
            animation: _pulse,
            builder: (context, _) {
              // Três ondas defasadas criam o efeito pulsante/"embaçado".
              return Stack(
                alignment: Alignment.center,
                children: List.generate(3, (index) {
                  final t = (_pulse.value + index / 3) % 1;
                  final alpha = ((1 - t) * 0.35).clamp(0.0, 1.0);
                  return Transform.scale(
                    scale: 0.55 + t * 0.85,
                    child: Container(
                      width: 44,
                      height: 44,
                      decoration: BoxDecoration(
                        shape: BoxShape.circle,
                        color: BrandColors.primary.withValues(alpha: alpha),
                        boxShadow: [
                          BoxShadow(
                            color: BrandColors.primary.withValues(
                              alpha: (alpha * 0.5).clamp(0.0, 1.0),
                            ),
                            blurRadius: 18,
                            spreadRadius: 4,
                          ),
                        ],
                      ),
                    ),
                  );
                }),
              );
            },
          ),
        ),
        const SizedBox(height: 8),
        const Text(
          'Notificando o prestador…',
          textAlign: TextAlign.center,
          style: TextStyle(
            fontSize: 13,
            fontWeight: FontWeight.w800,
            color: BrandColors.ink,
          ),
        ),
        const SizedBox(height: 2),
        const Text(
          'Assim que ele aceitar, o veículo aparece no mapa.',
          textAlign: TextAlign.center,
          style: TextStyle(fontSize: 11, color: BrandColors.muted),
        ),
      ],
    );
  }
}

/// Ponto pulsante compacto usado ao lado de cada motorista notificado.
class _PulseDot extends StatelessWidget {
  final Color color;
  final Animation<double> animation;

  const _PulseDot({required this.color, required this.animation});

  @override
  Widget build(BuildContext context) => SizedBox(
    width: 22,
    height: 22,
    child: AnimatedBuilder(
      animation: animation,
      builder: (context, _) {
        final t = animation.value;
        return Stack(
          alignment: Alignment.center,
          children: [
            Container(
              width: 8 + 14 * t,
              height: 8 + 14 * t,
              decoration: BoxDecoration(
                shape: BoxShape.circle,
                color: color.withValues(alpha: (0.45 * (1 - t)).clamp(0, 1)),
              ),
            ),
            Container(
              width: 8,
              height: 8,
              decoration: BoxDecoration(shape: BoxShape.circle, color: color),
            ),
          ],
        );
      },
    ),
  );
}
```

## File: lib/widgets/osm_map.dart
```dart
import 'dart:math' as math;

import 'package:flutter/material.dart';

// Web usa flutter_map (mapbox_maps_flutter não tem suporte a Web).
// Mobile (Android/iOS) usa o SDK nativo via MapboxMapWidget.
import 'package:flutter_map/flutter_map.dart';
import 'package:latlong2/latlong.dart';

import '../constants/api_config.dart';
import 'mapbox_map_widget_types.dart';

export 'package:flutter_map/flutter_map.dart'
    show MapController, Marker, Polyline;
export 'package:latlong2/latlong.dart' show LatLng;
export 'mapbox_map_widget_types.dart'
    show MapboxMarker, MapboxRouteLine, MapboxVehicleMarker;

/// Enquadra todos os pontos importantes sem deixar origem ou destino fora da
/// viewport. O try/catch cobre a primeira montagem, quando o mapa ainda não
/// recebeu dimensões do layout.
void fitMapToPoints(
  MapController controller,
  Iterable<LatLng> points, {
  EdgeInsets padding = const EdgeInsets.all(56),
  double maxZoom = 16,
}) {
  final visiblePoints = points.toList(growable: false);
  if (visiblePoints.length < 2) return;
  WidgetsBinding.instance.addPostFrameCallback((_) {
    // O callback de frame pode ser executado antes de todos os descendentes
    // terminarem o layout. Aguarde o próximo ciclo para que o MapInteractive-
    // Viewer não receba setState durante o build.
    Future<void>.delayed(Duration.zero, () {
      try {
        controller.fitCamera(
          CameraFit.bounds(
            bounds: LatLngBounds.fromPoints(visiblePoints),
            padding: padding,
            maxZoom: maxZoom,
          ),
        );
      } catch (_) {
        // O mapa pode ainda estar montando ou ter sido desmontado.
      }
    });
  });
}

/// Mapa Mapbox.
///
/// - Android/iOS: SDK nativo via [MapboxMapWidget].
/// - Web: fallback raster com tiles Mapbox Streets (mapbox_maps_flutter
///   não tem suporte a Web), mesma API de marcadores/rota/toque.
class OsmMap extends StatelessWidget {
  final MapController controller;
  final LatLng initialCenter;
  final double initialZoom;
  final List<Marker> markers;
  final List<MapboxVehicleMarker> vehicleMarkers;
  final List<LatLng> routePoints;
  final Color routeColor;
  final double routeStrokeWidth;
  final void Function(LatLng point)? onTap;
  final bool myLocationEnabled;
  final LatLng? myLocation;
  final List<Polyline> extraPolylines;

  /// Inclinação da câmera em graus (0 = visão de cima / 2D).
  ///
  /// O `flutter_map` não tem pitch nativo (só rotação), então a inclinação é
  /// aplicada como projeção em perspectiva sobre a viewport — a borda
  /// superior (horizonte) encolhe e a inferior (primeiro plano) cresce,
  /// dando a leitura 3D de navegação. [_MapPitchView] compensa a projeção com
  /// escala/deslocamento para o mapa continuar cobrindo toda a área.
  final double pitch;

  const OsmMap({
    super.key,
    required this.controller,
    required this.initialCenter,
    this.initialZoom = 15,
    this.markers = const [],
    this.vehicleMarkers = const [],
    this.routePoints = const [],
    this.extraPolylines = const [],
    this.routeColor = const Color(0xFF8F00FF),
    this.routeStrokeWidth = 5,
    this.onTap,
    this.myLocationEnabled = false,
    this.myLocation,
    this.pitch = 0.0,
  });

  @override
  Widget build(BuildContext context) {
    final map = _buildMap();
    if (pitch <= 0.5) return map;
    return _MapPitchView(pitch: pitch, child: map);
  }

  Widget _buildMap() {
    // Estilo visual de alta resolução com fallback limpo (Mapbox ou OpenStreetMap)
    final token = ApiConfig.mapboxPublicToken;
    final bool useMapbox = ApiConfig.hasMapboxToken && token.length > 30;
    final tileUrl = useMapbox
        ? 'https://api.mapbox.com/styles/v1/mapbox/streets-v12/tiles/256/{z}/{x}/{y}@2x?access_token=$token'
        // O endpoint oficial do OSM pode bloquear tráfego de emuladores.
        // Carto usa os mesmos dados do OSM e é um fallback mais estável.
        : 'https://a.basemaps.cartocdn.com/rastertiles/voyager/{z}/{x}/{y}.png';

    return FlutterMap(
      mapController: controller,
      options: MapOptions(
        initialCenter: initialCenter,
        initialZoom: initialZoom,
        maxZoom: 19,
        minZoom: 3,
        onTap: onTap == null ? null : (_, point) => onTap!(point),
      ),
      children: [
        // ── Tile Layer Elegante (Mapbox Streets com token, Carto Voyager HD de alta estética) ──
        TileLayer(
          urlTemplate: tileUrl,
          userAgentPackageName: 'com.velodireto.app',
          maxZoom: 19,
        ),

        // ── Polylines extra (tracking) ──
        if (extraPolylines.isNotEmpty) PolylineLayer(polylines: extraPolylines),

        // ── Rota principal ──
        if (routePoints.length >= 2)
          PolylineLayer(
            polylines: [
              Polyline(
                points: routePoints,
                color: routeColor,
                strokeWidth: routeStrokeWidth,
                borderColor: Colors.white.withValues(alpha: 0.4),
                borderStrokeWidth: (routeStrokeWidth / 2.5).clamp(1.0, 3.0),
              ),
            ],
          ),

        // ── Marcadores ──
        MarkerLayer(
          markers: [
            if (myLocationEnabled && myLocation != null)
              Marker(
                point: myLocation!,
                width: 48,
                height: 48,
                child: Container(
                  decoration: BoxDecoration(
                    color: const Color(0xFF8F00FF).withValues(alpha: .18),
                    shape: BoxShape.circle,
                    border: Border.all(
                      color: const Color(0xFF8F00FF),
                      width: 2,
                    ),
                  ),
                  child: const Center(
                    child: Icon(
                      Icons.my_location_rounded,
                      color: Color(0xFF8F00FF),
                      size: 22,
                    ),
                  ),
                ),
              ),
            ...markers,
            ...vehicleMarkers.map(
              (vehicle) => Marker(
                point: vehicle.position is LatLng
                    ? vehicle.position as LatLng
                    : initialCenter,
                width: vehicle.pulsing ? 68 : 42,
                height: vehicle.pulsing ? 68 : 42,
                child: vehicle.pulsing
                    ? _PulsingVehicle(assetPath: vehicle.assetPath)
                    : Image.asset(vehicle.assetPath, width: 36, height: 36),
              ),
            ),
          ],
        ),

        // ── Atribuição obrigatória ──
        RichAttributionWidget(
          attributions: [
            const TextSourceAttribution('© Mapbox'),
            const TextSourceAttribution('© OpenStreetMap contributors'),
          ],
        ),
      ],
    );
  }
}

class _PulsingVehicle extends StatefulWidget {
  final String assetPath;
  const _PulsingVehicle({required this.assetPath});

  @override
  State<_PulsingVehicle> createState() => _PulsingVehicleState();
}

class _PulsingVehicleState extends State<_PulsingVehicle>
    with SingleTickerProviderStateMixin {
  late final AnimationController _controller = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 1200),
  )..repeat(reverse: true);

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => AnimatedBuilder(
    animation: _controller,
    builder: (_, child) => Stack(
      alignment: Alignment.center,
      children: [
        Transform.scale(
          scale: .78 + (_controller.value * .34),
          child: Container(
            width: 48,
            height: 48,
            decoration: BoxDecoration(
              shape: BoxShape.circle,
              color: const Color(0xFF8F00FF).withValues(alpha: .20),
              border: Border.all(color: const Color(0xFF8F00FF), width: 2),
            ),
          ),
        ),
        child!,
      ],
    ),
    child: Image.asset(widget.assetPath, width: 36, height: 36),
  );
}

/// Marcador de endereço no estilo Uber/99 (balão com texto de endereço + pino).
Marker osmRouteAddressPin({
  required LatLng point,
  required String label,
  required String addressText,
  required bool isOrigin,
  VoidCallback? onTap,
}) {
  return Marker(
    point: point,
    width: 220,
    height: 70,
    alignment: Alignment.topCenter,
    child: GestureDetector(
      onTap: onTap,
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          Container(
            padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
            decoration: BoxDecoration(
              color: Colors.white,
              borderRadius: BorderRadius.circular(10),
              boxShadow: const [
                BoxShadow(
                  color: Colors.black26,
                  blurRadius: 6,
                  offset: Offset(0, 3),
                ),
              ],
            ),
            child: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                Container(
                  width: 8,
                  height: 8,
                  decoration: BoxDecoration(
                    color: isOrigin ? Colors.black : Colors.black,
                    shape: isOrigin ? BoxShape.circle : BoxShape.rectangle,
                  ),
                ),
                const SizedBox(width: 8),
                Flexible(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Text(
                        '$label ',
                        style: const TextStyle(
                          fontSize: 10,
                          fontWeight: FontWeight.w600,
                          color: Colors.black54,
                        ),
                      ),
                      Text(
                        addressText,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: const TextStyle(
                          fontSize: 12,
                          fontWeight: FontWeight.w800,
                          color: Colors.black,
                        ),
                      ),
                    ],
                  ),
                ),
                const SizedBox(width: 4),
                const Icon(
                  Icons.chevron_right_rounded,
                  size: 16,
                  color: Colors.black87,
                ),
              ],
            ),
          ),
          const SizedBox(height: 2),
          Container(
            width: 12,
            height: 12,
            decoration: BoxDecoration(
              color: isOrigin ? Colors.black : Colors.black,
              shape: isOrigin ? BoxShape.circle : BoxShape.rectangle,
              border: Border.all(color: Colors.white, width: 2),
              boxShadow: const [
                BoxShadow(color: Colors.black26, blurRadius: 4),
              ],
            ),
          ),
        ],
      ),
    ),
  );
}

/// Marcador simples com ícone Material.
Marker osmPin({
  required LatLng point,
  required IconData icon,
  required Color color,
  double size = 40,
}) {
  return Marker(
    point: point,
    width: size,
    height: size,
    child: Icon(icon, color: color, size: size),
  );
}

/// Marcador de veiculo com imagem do asset (carro/moto).
/// No nativo vira anotação circular; na Web usa a imagem do asset.
Marker osmVehiclePin({
  required String id,
  required LatLng point,
  required String assetPath,
  double size = 34,
}) {
  return Marker(
    point: point,
    width: size,
    height: size,
    child: Image.asset(
      assetPath,
      width: size,
      height: size,
      errorBuilder: (context, error, stackTrace) => Icon(
        assetPath.contains('motorcycle')
            ? Icons.two_wheeler_rounded
            : Icons.directions_car_filled_rounded,
        color: const Color(0xFF252936),
        size: size,
      ),
    ),
  );
}

/// Ampliação que a inclinação [pitch] aplica ao mapa de altura [height]
/// (1.0 = visão 2D).
///
/// A perspectiva encolhe a borda superior, então o plano é ampliado para
/// continuar cobrindo toda a viewport. Quem enquadra rotas/marcadores deve
/// abrir o zoom na mesma proporção: `zoom - log2(fator)`.
double mapPitchZoomFactor({required double pitch, required double height}) {
  if (pitch <= 0.5) return 1.0;

  final theta = pitch.clamp(0.0, 65.0) * math.pi / 180.0;
  final sin = math.sin(theta);
  final cos = math.cos(theta);

  // "Câmera" a 1.8 alturas do plano: quanto maior a distância, mais suave a
  // perspectiva (e menor a escala extra necessária).
  final ratio = (height / 2) / (height * 1.8);

  var scale = 1 + sin * 0.5;
  for (var attempt = 0; attempt < 32; attempt++) {
    final near = 1 + sin * scale * ratio; // divisor da borda superior
    final far = 1 - sin * scale * ratio; // divisor da borda inferior
    if (far > 0.05) {
      final top = cos * scale / near;
      final bottom = cos * scale / far;
      // A borda superior precisa cobrir a largura e as duas bordas juntas
      // precisam cobrir a altura da viewport.
      if (scale / near >= 1.0 && top + bottom >= 2.0) break;
    }
    scale *= 1.05;
  }
  return scale;
}

/// Matriz de inclinação (pitch) aplicada ao mapa por [_MapPitchView].
///
/// Combina `translação · perspectiva · rotação(θ) · escala(k)`, com `k` vindo
/// de [mapPitchZoomFactor], em torno do centro da viewport de altura [height].
/// O deslocamento vertical ancora a borda superior do plano no topo da tela.
///
/// Exposta para testes — com `pitch` em 0 devolve a identidade.
Matrix4 mapPitchMatrix({required double pitch, required double height}) {
  // 2D puro: nada a projetar.
  if (pitch <= 0.5) return Matrix4.identity();

  final theta = pitch.clamp(0.0, 65.0) * math.pi / 180.0;
  final distance = height * 1.8;
  final ratio = (height / 2) / distance;
  final scale = mapPitchZoomFactor(pitch: pitch, height: height);

  // Borda superior projetada, em unidades de meia-altura (1 = borda da tela).
  final top = math.cos(theta) * scale / (1 + math.sin(theta) * scale * ratio);
  final dy = -(height / 2) * (1 - top);

  return Matrix4.identity()
    ..translateByDouble(0.0, dy, 0.0, 1.0)
    ..setEntry(3, 2, 1 / distance)
    ..rotateX(-theta)
    ..scaleByDouble(scale, scale, 1.0, 1.0);
}

/// Inclinação (pitch) 3D do mapa por projeção em perspectiva.
///
/// O `flutter_map` só desenha em visão de cima, então a inclinação é obtida
/// projetando a viewport em um plano inclinado: a borda superior (horizonte)
/// encolhe e a inferior (primeiro plano) cresce — a mesma leitura de câmera de
/// navegação do Uber/Google Maps.
///
/// A matriz aplicada é `translação · perspectiva · rotação(θ) · escala(k)`.
/// Como a projeção encolhe o topo, o plano precisaria de uma faixa vazia na
/// borda superior; por isso `k` é calculado como o menor valor que faz a
/// projeção cobrir 100% da viewport (largura na borda superior e altura
/// total), e o deslocamento vertical ancora a borda superior no topo da tela.
/// O excesso que sobra embaixo é recortado pelo [ClipRect].
class _MapPitchView extends StatelessWidget {
  const _MapPitchView({required this.pitch, required this.child});

  /// Inclinação em graus (0 = 2D, 90 = horizonte na altura do olho).
  final double pitch;
  final Widget child;

  @override
  Widget build(BuildContext context) {
    return LayoutBuilder(
      builder: (context, constraints) {
        final height = constraints.maxHeight;
        if (!constraints.hasBoundedHeight || height <= 1) return child;

        final matrix = mapPitchMatrix(pitch: pitch, height: height);

        return ClipRect(
          child: Transform(
            transform: matrix,
            alignment: Alignment.center,
            child: child,
          ),
        );
      },
    );
  }
}
```

## File: lib/widgets/pix_payment_dialog.dart
```dart
import 'dart:convert';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

class PixPaymentDialog extends StatelessWidget {
  final String? qrCodeBase64;
  final String qrCodeText;
  final double amount;
  final VoidCallback onPaymentConfirmed;

  const PixPaymentDialog({
    super.key,
    this.qrCodeBase64,
    required this.qrCodeText,
    required this.amount,
    required this.onPaymentConfirmed,
  });

  @override
  Widget build(BuildContext context) {
    return Dialog(
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(24)),
      child: Padding(
        padding: const EdgeInsets.all(24),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Row(
              mainAxisAlignment: MainAxisAlignment.spaceBetween,
              children: [
                const Row(
                  children: [
                    Icon(Icons.pix_rounded, color: Color(0xFF32BCAD), size: 28),
                    SizedBox(width: 8),
                    Text(
                      'Pagamento Pix',
                      style: TextStyle(
                        fontSize: 18,
                        fontWeight: FontWeight.bold,
                      ),
                    ),
                  ],
                ),
                IconButton(
                  icon: const Icon(Icons.close_rounded),
                  onPressed: () => Navigator.of(context).pop(),
                ),
              ],
            ),
            const SizedBox(height: 16),
            Text(
              'Valor total: R\$ ${amount.toStringAsFixed(2)}',
              style: const TextStyle(
                fontSize: 22,
                fontWeight: FontWeight.w900,
                color: Color(0xFF8F00FF),
              ),
            ),
            const SizedBox(height: 16),
            Container(
              padding: const EdgeInsets.all(12),
              decoration: BoxDecoration(
                color: Colors.white,
                borderRadius: BorderRadius.circular(16),
                border: Border.all(color: Colors.grey.shade300),
                boxShadow: [
                  BoxShadow(
                    color: Colors.black.withValues(alpha: 0.05),
                    blurRadius: 10,
                    offset: const Offset(0, 4),
                  ),
                ],
              ),
              child: qrCodeBase64 == null || qrCodeBase64!.isEmpty
                  ? Container(
                      width: 200,
                      height: 200,
                      color: Colors.grey.shade100,
                      child: const Center(
                        child: Icon(
                          Icons.qr_code_2_rounded,
                          size: 80,
                          color: Color(0xFF32BCAD),
                        ),
                      ),
                    )
                  : Image.memory(
                      base64Decode(
                        qrCodeBase64!.contains(',')
                            ? qrCodeBase64!.split(',').last
                            : qrCodeBase64!,
                      ),
                      width: 200,
                      height: 200,
                      fit: BoxFit.contain,
                      errorBuilder: (context, error, stackTrace) =>
                          const SizedBox(
                            width: 200,
                            height: 200,
                            child: Icon(Icons.qr_code_2_rounded, size: 80),
                          ),
                    ),
            ),
            const SizedBox(height: 16),
            const Text(
              'Escaneie o QR Code acima no app do seu banco ou copie o código Pix abaixo:',
              textAlign: TextAlign.center,
              style: TextStyle(fontSize: 13, color: Colors.black87),
            ),
            const SizedBox(height: 12),
            ElevatedButton.icon(
              onPressed: () {
                Clipboard.setData(ClipboardData(text: qrCodeText));
                ScaffoldMessenger.of(context).showSnackBar(
                  const SnackBar(
                    content: Text('✓ Código Pix Copia e Cola copiado!'),
                    backgroundColor: Color(0xFF32BCAD),
                  ),
                );
              },
              icon: const Icon(Icons.copy_rounded, size: 18),
              label: const Text('Copiar Código Pix'),
              style: ElevatedButton.styleFrom(
                backgroundColor: const Color(0xFF32BCAD),
                foregroundColor: Colors.white,
                minimumSize: const Size.fromHeight(48),
                shape: RoundedRectangleBorder(
                  borderRadius: BorderRadius.circular(16),
                ),
              ),
            ),
            const SizedBox(height: 10),
            OutlinedButton(
              onPressed: () {
                Navigator.of(context).pop();
                onPaymentConfirmed();
              },
              style: OutlinedButton.styleFrom(
                minimumSize: const Size.fromHeight(44),
                shape: RoundedRectangleBorder(
                  borderRadius: BorderRadius.circular(16),
                ),
              ),
              child: const Text('Já fiz o pagamento'),
            ),
          ],
        ),
      ),
    );
  }
}
```

## File: lib/widgets/ride_category_selector.dart
```dart
import 'package:flutter/material.dart';

class RideCategory {
  final String id;
  final String name;
  final String description;
  final String iconAsset;
  final IconData fallbackIcon;
  final double priceMultiplier;
  final int etaMinutes;

  const RideCategory({
    required this.id,
    required this.name,
    required this.description,
    required this.iconAsset,
    required this.fallbackIcon,
    required this.priceMultiplier,
    required this.etaMinutes,
  });
}

class RideCategorySelector extends StatelessWidget {
  final String selectedCategoryId;
  final double basePrice;
  final ValueChanged<RideCategory> onCategorySelected;

  const RideCategorySelector({
    super.key,
    required this.selectedCategoryId,
    required this.basePrice,
    required this.onCategorySelected,
  });

  static const List<RideCategory> categories = [
    RideCategory(
      id: 'uberx',
      name: 'Velo Padrão',
      description: 'Carros confortáveis e econômicos',
      iconAsset: 'assets/map_markers/car.png',
      fallbackIcon: Icons.directions_car_rounded,
      priceMultiplier: 1.0,
      etaMinutes: 3,
    ),
    RideCategory(
      id: 'comfort',
      name: 'Velo Comfort',
      description: 'Carros novos com espaço extra',
      iconAsset: 'assets/map_markers/car.png',
      fallbackIcon: Icons.airline_seat_recline_extra_rounded,
      priceMultiplier: 1.25,
      etaMinutes: 5,
    ),
    RideCategory(
      id: 'moto',
      name: 'Velo Moto',
      description: 'Viagens rápidas e super baratas',
      iconAsset: 'assets/map_markers/motorcycle.png',
      fallbackIcon: Icons.two_wheeler_rounded,
      priceMultiplier: 0.65,
      etaMinutes: 2,
    ),
    RideCategory(
      id: 'flash',
      name: 'Velo Flash',
      description: 'Entrega rápida de objetos e encomendas',
      iconAsset: 'assets/map_markers/car.png',
      fallbackIcon: Icons.local_shipping_rounded,
      priceMultiplier: 0.85,
      etaMinutes: 4,
    ),
  ];

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.symmetric(vertical: 8),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        mainAxisSize: MainAxisSize.min,
        children: [

          const Padding(
            padding: EdgeInsets.symmetric(horizontal: 16, vertical: 4),
            child: Text(
              'Escolha a modalidade',
              style: TextStyle(
                fontSize: 16,
                fontWeight: FontWeight.bold,
                color: Colors.black87,
              ),
            ),
          ),
          const SizedBox(height: 6),
          ListView.separated(
            shrinkWrap: true,
            physics: const NeverScrollableScrollPhysics(),
            itemCount: categories.length,
            separatorBuilder: (context, index) => const Divider(height: 1, indent: 64),
            itemBuilder: (context, index) {
              final category = categories[index];
              final isSelected = category.id == selectedCategoryId;
              final calculatedPrice = (basePrice * category.priceMultiplier).toStringAsFixed(2);

              return Material(
                color: isSelected ? Colors.black.withValues(alpha: 0.08) : Colors.transparent,
                child: ListTile(
                  onTap: () => onCategorySelected(category),
                  contentPadding: const EdgeInsets.symmetric(horizontal: 16, vertical: 4),
                  leading: Container(
                    width: 48,
                    height: 48,
                    decoration: BoxDecoration(
                      color: isSelected ? const Color(0xFF8F00FF) : Colors.grey.shade100,
                      shape: BoxShape.circle,
                    ),
                    child: Icon(
                      category.fallbackIcon,
                      color: isSelected ? Colors.white : Colors.black87,
                      size: 24,
                    ),
                  ),
                  title: Row(
                    children: [
                      Text(
                        category.name,
                        style: TextStyle(
                          fontWeight: isSelected ? FontWeight.w800 : FontWeight.w600,
                          fontSize: 15,
                          color: isSelected ? const Color(0xFF8F00FF) : Colors.black,
                        ),
                      ),
                      const SizedBox(width: 8),
                      Container(
                        padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
                        decoration: BoxDecoration(
                          color: Colors.grey.shade200,
                          borderRadius: BorderRadius.circular(10),
                        ),
                        child: Text(
                          '${category.etaMinutes} min',
                          style: const TextStyle(fontSize: 11, fontWeight: FontWeight.bold),
                        ),
                      ),
                    ],
                  ),
                  subtitle: Text(
                    category.description,
                    style: TextStyle(fontSize: 12, color: Colors.grey.shade600),
                  ),
                  trailing: Text(
                    'R\$ $calculatedPrice',
                    style: TextStyle(
                      fontSize: 16,
                      fontWeight: FontWeight.w900,
                      color: isSelected ? const Color(0xFF8F00FF) : Colors.black87,
                    ),
                  ),
                ),
              );
            },
          ),
        ],
      ),
    );
  }
}
```

## File: lib/widgets/screen_layout_body.dart
```dart
import 'package:flutter/material.dart';
import 'package:http/http.dart' as http;

import '../constants/api_config.dart';
import '../models/home_layout.dart';
import '../services/layout_service.dart';
import '../utils/app_logger.dart';
import 'block_renderer.dart';

typedef ScreenAction = Future<void> Function(Map<String, dynamic> values);

/// Loads a registered screen layout and composes its blocks around native,
/// screen-owned widgets and callbacks.
class ScreenLayoutBody extends StatefulWidget {
  const ScreenLayoutBody({
    super.key,
    required this.screenKey,
    required this.tokenProvider,
    required this.child,
    this.client,
    this.actions = const {},
    this.controllers = const {},
    this.validators = const {},
    this.builders = const {},
    this.isAvailable = false,
    this.renderScreenTitle = true,
    this.expandNativeContent = true,
    this.requireDatabaseLayout,
    this.useChildWhenUnconfigured = false,
    this.onLayoutLoaded,
  });

  final String screenKey;
  final String? Function() tokenProvider;
  final Widget child;
  final http.Client? client;
  final Map<String, ScreenAction> actions;
  final Map<String, TextEditingController> controllers;
  final Map<String, String? Function(String?)> validators;
  final Map<String, BlockBuilder> builders;
  final bool isAvailable;
  final bool renderScreenTitle;
  final bool expandNativeContent;
  final bool? requireDatabaseLayout;
  final bool useChildWhenUnconfigured;
  final ValueChanged<HomeLayout>? onLayoutLoaded;

  @override
  State<ScreenLayoutBody> createState() => _ScreenLayoutBodyState();
}

class _ScreenLayoutBodyState extends State<ScreenLayoutBody> {
  late final LayoutService _layouts;
  late Future<HomeLayout> _layout;
  final _formKey = GlobalKey<FormState>();
  final Map<String, String?> _values = {};
  final Map<String, TextEditingController> _generatedControllers = {};
  bool _actionBusy = false;

  bool get _requiresDatabaseLayout =>
      widget.requireDatabaseLayout ?? ApiConfig.requireDatabaseLayouts;

  @override
  void initState() {
    super.initState();
    _layouts = LayoutService(
      widget.client ?? http.Client(),
      tokenProvider: widget.tokenProvider,
    );
    _layout = _loadLayout();
  }

  Future<HomeLayout> _loadLayout() async {
    final layout = await _layouts.loadScreen(widget.screenKey);
    if (mounted) widget.onLayoutLoaded?.call(layout);
    return layout;
  }

  @override
  void didUpdateWidget(covariant ScreenLayoutBody oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.screenKey != widget.screenKey) {
      _values.clear();
      for (final controller in _generatedControllers.values) {
        controller.dispose();
      }
      _generatedControllers.clear();
      _layout = _loadLayout();
    }
  }

  @override
  void dispose() {
    for (final controller in _generatedControllers.values) {
      controller.dispose();
    }
    _layouts.dispose();
    super.dispose();
  }

  Map<String, BlockBuilder> get _blockBuilders => {
    'native_content': (_, _) => widget.expandNativeContent
        ? Expanded(child: widget.child)
        : widget.child,
    'screen_title': (_, block) => widget.renderScreenTitle
        ? Padding(
            padding: const EdgeInsets.only(bottom: 12),
            child: Text(
              block.title ?? block.textOr(widget.screenKey, 'text'),
              style: Theme.of(context).textTheme.titleLarge,
            ),
          )
        : const SizedBox.shrink(),
    'text_block': LayoutBlocks.text,
    'banner': LayoutBlocks.banner,
    'list_row': LayoutBlocks.listRow,
    'spacer': (_, block) => LayoutBlocks.spacer(block),
    'divider': LayoutBlocks.divider,
    'field': (_, block) => _field(block),
    'select': (_, block) => _select(block),
    'action_button': (_, block) => _actionButton(block),
    ...widget.builders,
  };

  Widget _field(LayoutBlock block) {
    final name = block.props['name'];
    if (name is! String || name.isEmpty) return const SizedBox.shrink();
    final initialValue = block.props['defaultValue'];
    final controller =
        widget.controllers[name] ??
        _generatedControllers.putIfAbsent(
          name,
          () => TextEditingController(
            text: initialValue is String ? initialValue : '',
          ),
        );
    return TextFormField(
      controller: controller,
      maxLength: (block.props['maxLength'] as num?)?.toInt(),
      maxLines: (block.props['maxLines'] as num?)?.toInt() ?? 1,
      obscureText: block.props['obscureText'] == true,
      keyboardType: LayoutBlocks.keyboardOf(block),
      textCapitalization: LayoutBlocks.capitalizationOf(block),
      decoration: InputDecoration(
        labelText: block.textOr('', 'label'),
        helperText: block.props['helper'] as String?,
      ),
      validator:
          widget.validators[name] ??
          (value) =>
              block.props['required'] == true && (value?.trim().isEmpty ?? true)
              ? block.textOr('Campo obrigatório', 'error')
              : null,
    );
  }

  Widget _select(LayoutBlock block) {
    final name = block.props['name'];
    if (name is! String) return const SizedBox.shrink();
    final options = RideOption.listFrom(block.props, 'options');
    if (options.isEmpty) return const SizedBox.shrink();
    final enabledOptions = options;
    if (enabledOptions.isEmpty) return const SizedBox.shrink();
    final configuredDefault = block.props['defaultValue'];
    final value =
        _values[name] ??
        (configuredDefault is String ? configuredDefault : null);
    return DropdownButtonFormField<String>(
      initialValue: enabledOptions.any((option) => option.key == value)
          ? value
          : null,
      decoration: InputDecoration(labelText: block.textOr('', 'label')),
      items: [
        for (final option in enabledOptions)
          DropdownMenuItem(value: option.key, child: Text(option.label)),
      ],
      onChanged: (next) => setState(() {
        _values[name] = next;
        if (_generatedControllers[name] case final controller?) {
          controller.text = next ?? '';
        }
      }),
      validator: (selected) =>
          selected == null && block.props['required'] == true
          ? block.textOr('Selecione uma opção', 'error')
          : null,
    );
  }

  Widget _actionButton(LayoutBlock block) {
    final actionId = block.props['actionId'] ?? block.props['action'];
    final handler = actionId is String ? widget.actions[actionId] : null;
    return FilledButton(
      onPressed: handler == null || _actionBusy
          ? null
          : () async {
              if (!_formKey.currentState!.validate()) return;
              setState(() => _actionBusy = true);
              try {
                final values = <String, dynamic>{
                  ..._values,
                  for (final entry in widget.controllers.entries)
                    entry.key: entry.value.text,
                  for (final entry in _generatedControllers.entries)
                    entry.key: entry.value.text,
                };
                await handler(Map.unmodifiable(values));
              } catch (error) {
                AppLogger.warn(
                  'ScreenLayoutBody',
                  'Ação $actionId falhou: $error',
                );
                if (mounted) {
                  ScaffoldMessenger.of(context).showSnackBar(
                    SnackBar(
                      content: Text(
                        error.toString().replaceFirst('Exception: ', ''),
                      ),
                    ),
                  );
                }
              } finally {
                if (mounted) setState(() => _actionBusy = false);
              }
            },
      child: Text(
        _actionBusy
            ? block.textOr('Aguarde…', 'labelSaving')
            : block.textOr('Continuar', 'label'),
      ),
    );
  }

  @override
  Widget build(BuildContext context) => FutureBuilder<HomeLayout>(
    future: _layout,
    builder: (context, snapshot) {
      if (snapshot.connectionState != ConnectionState.done) {
        return const Center(child: CircularProgressIndicator());
      }
      if (snapshot.hasError ||
          snapshot.data == null ||
          (_requiresDatabaseLayout &&
            (snapshot.data!.source != 'db' ||
              snapshot.data!.blocks.isEmpty)) ||
          (snapshot.data!.blocks.isEmpty &&
            !_requiresDatabaseLayout &&
            !(widget.useChildWhenUnconfigured &&
              snapshot.data!.source == 'none'))) {
        return Center(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              const Text('Esta tela não está configurada para a versão atual.'),
              TextButton(
                onPressed: () => setState(
                  () => _layout = _layouts.loadScreen(widget.screenKey),
                ),
                child: const Text('Tentar novamente'),
              ),
            ],
          ),
        );
      }
      if (snapshot.data!.blocks.isEmpty && !_requiresDatabaseLayout) {
        return widget.child;
      }
      return Form(
        key: _formKey,
        child: BlockRenderer(
          layout: snapshot.data!,
          builders: _blockBuilders,
          isAvailable: widget.isAvailable,
        ),
      );
    },
  );
}
```

## File: lib/widgets/verification_status_bar.dart
```dart
import 'package:flutter/material.dart';
import 'package:go_router/go_router.dart';
import 'package:provider/provider.dart';

import '../providers/auth_provider.dart';
import '../services/verification_service.dart';
import '../theme/brand_theme.dart';

/// Franja compacta de estado de verificación (identidad / documentos / vehículo).
///
/// No bloquea nada: solo informa y lleva a la pantalla de verificación al tocar,
/// cuando el estado requiere acción (pendiente o rechazada).
class VerificationStatusBar extends StatefulWidget {
  const VerificationStatusBar({super.key});

  @override
  State<VerificationStatusBar> createState() => _VerificationStatusBarState();
}

class _VerificationStatusBarState extends State<VerificationStatusBar> {
  late final VerificationService _service;
  VerificationStatusInfo? _status;
  bool _loading = true;

  @override
  void initState() {
    super.initState();
    _service = VerificationService(
      tokenProvider: () => context.read<AuthProvider>().token,
    );
    _refresh();
  }

  @override
  void dispose() {
    _service.dispose();
    super.dispose();
  }

  Future<void> _refresh() async {
    try {
      final status = await _service.getStatus();
      if (!mounted) return;
      setState(() => _status = status);
    } catch (_) {
      // Sin red / no existente -> ocultamos la franja.
    } finally {
      if (mounted) setState(() => _loading = false);
    }
  }

  void _open() {
    final isProvider = context.read<AuthProvider>().isProvider;
    context.go(isProvider ? '/provider/verification' : '/client/verification');
  }

  @override
  Widget build(BuildContext context) {
    final auth = context.read<AuthProvider>();
    if (!auth.isProvider) return const SizedBox.shrink(); // Cliente não precisa de verificação
    if (_loading || _status == null) return const SizedBox.shrink();
    final status = _status!;
    final Color color;
    final String text;
    final IconData icon;
    if (status.isApproved) {
      return const SizedBox.shrink(); // aprovado: não ocupa espaço
    } else if (status.isPending || status.status == null) {
      color = BrandColors.primary;
      icon = Icons.verified_user_rounded;
      text = status.isPending ? 'Verificación en análisis' : 'Completa tu verificación';
    } else {
      color = Colors.red.shade700;
      icon = Icons.error_rounded;
      text = 'Verificación rechazada — revisar';
    }
    return GestureDetector(
      onTap: _open,
      child: Container(
        padding: const EdgeInsets.fromLTRB(14, 12, 14, 12),
        decoration: BoxDecoration(
          color: color.withValues(alpha: .12),
          borderRadius: BorderRadius.circular(12),
        ),
        child: Row(
          children: [
            Icon(icon, size: 22, color: color),
            const SizedBox(width: 10),
            Expanded(
              child: Text(
                text,
                style: TextStyle(
                  fontSize: 13.5,
                  fontWeight: FontWeight.w700,
                  color: color,
                ),
              ),
            ),
            Icon(Icons.chevron_right_rounded, size: 18, color: color),
          ],
        ),
      ),
    );
  }
}
```

## File: lib/main.dart
```dart
import 'dart:ui';
import 'package:firebase_core/firebase_core.dart';
import 'package:flutter/material.dart';
import 'package:flutter_dotenv/flutter_dotenv.dart';
import 'package:provider/provider.dart';
import 'package:go_router/go_router.dart';
import 'firebase_options.dart';
import 'providers/auth_provider.dart';
import 'providers/service_provider.dart';
import 'services/push_service.dart';
import 'constants/api_config.dart';
import 'screens/shared/login_screen.dart';
import 'screens/shared/register_screen.dart';
import 'screens/client/client_home.dart';
import 'screens/client/client_profile.dart';
import 'screens/client/ride_rating.dart';
import 'screens/client/wallet_screen.dart';
import 'screens/client/card_registration_screen.dart';
import 'screens/client/notifications_screen.dart';
import 'screens/provider/provider_home.dart';
import 'screens/provider/provider_profile.dart';
import 'screens/client/food_screen.dart';
import 'screens/client/pharmacy_screen.dart';
import 'screens/verification/client_verification_screen.dart';
import 'screens/verification/provider_verification_screen.dart';
import 'utils/app_logger.dart';
import 'theme/brand_theme.dart';

void main() async {
  WidgetsFlutterBinding.ensureInitialized();

  await dotenv.load(fileName: '.env');

  // ── Firebase (FCM para notificações de despacho/status do backend) ──
  // google-services.json e firebase_options.dart já estão configurados.
  // iOS: falta GoogleService-Info.plist + capability Push Notifications +
  // APNs key no Firebase Console — sem isso, push no iPhone NAO chega
  // (Android funciona). Ver docs/PUSH_SETUP.md.
  // Em plataformas sem config (ex.: web sem projeto Firebase), falha suave.
  bool firebaseOk = false;
  try {
    await Firebase.initializeApp(
      options: DefaultFirebaseOptions.currentPlatform,
    );
    firebaseOk = true;
    AppLogger.info('Main', 'Firebase inicializado');
  } catch (e) {
    AppLogger.warn(
      'Main',
      'Firebase não inicializado (plataforma sem config?): $e',
    );
  }

  // ── Captura global de erros do framework Flutter (build/layout/paint) ──
  FlutterError.onError = (details) {
    final exceptionText = details.exceptionAsString();
    // Flutter 3.44 can report this first-frame timing assertion when the
    // debug engine is restarted or detached; it is not an app exception.
    if (exceptionText.contains('debugFrameWasSentToEngine') ||
        exceptionText.contains("semantics.parentDataDirty")) {
      return;
    }
    AppLogger.error(
      'FlutterError',
      'Exceção no framework: $exceptionText',
      error: details.exception,
      stack: details.stack,
    );
    // Mantém o comportamento padrão (dumpar no console do devtools).
    FlutterError.presentError(details);
  };

  // ── Captura global de erros assíncronos não tratados ──
  PlatformDispatcher.instance.onError = (e, stack) {
    AppLogger.error(
      'AsyncError',
      'Exceção assíncrona não tratada',
      error: e,
      stack: stack,
    );
    return true; // marca como tratada para não crashar o app
  };

  // ── Inicializa autenticação (restaura sessão do SharedPreferences) ──
  globalAuthProvider = AuthProvider();
  await globalAuthProvider.init();

  AppLogger.info(
    'Main',
    'VeloDireto iniciando | baseUrl: ${ApiConfig.baseUrl}',
  );

  runApp(
    MultiProvider(
      providers: [
        ChangeNotifierProvider.value(value: globalAuthProvider),
        ChangeNotifierProvider<ServiceProvider>(
          create: (context) {
            final auth = context.read<AuthProvider>();
            return ServiceProvider(
              () => auth.token,
              userIdProvider: () => auth.user?.id,
            );
          },
        ),
      ],
      child: const MyApp(),
    ),
  );

  // ── Push (FCM): listeners de foreground/background/tap + envio do token.
  // DEPOIS do runApp: o PushService usa o navigatorKey do router para
  // snackbar/navegação por tap — antes do runApp não há contexto montado.
  // Antes: ninguém chamava nada — token era obtido no AuthProvider mas
  // nenhuma mensagem era escutada. PushService.init registra tudo de uma vez.
  // Só inicializa se o Firebase subiu (evita crash no iOS sem plist / web).
  if (firebaseOk) {
    try {
      await PushService.init(
        router: _router,
        syncToken: (fcmToken) =>
            globalAuthProvider.syncTokenToBackend(fcmToken),
      );
    } catch (e) {
      AppLogger.warn('Main', 'Push não inicializado: $e');
    }
  } else {
    AppLogger.warn('Main', 'Push desativado (Firebase indisponível)');
  }
}

/// Provider de autenticação global, inicializado no main antes do runApp
/// (compartilhado entre o MultiProvider e o refreshListenable do GoRouter).
late final AuthProvider globalAuthProvider;

final _router = GoRouter(
  initialLocation: '/login',
  // Reavalia os redirects sempre que o estado de autenticação mudar.
  refreshListenable: globalAuthProvider,
  observers: [_RouteLogger()],
  redirect: (context, state) {
    final auth = context.read<AuthProvider>();
    final loc = state.uri.toString();
    final loggingIn = loc == '/login' || loc == '/register';
    if (auth.user == null) return loggingIn ? null : '/login';
    if (auth.isProvider) {
      return loc.startsWith('/provider') ? null : '/provider/home';
    }
    return loc.startsWith('/client') ? null : '/client/home';
  },
  routes: [
    GoRoute(path: '/login', builder: (context, state) => const LoginScreen()),
    GoRoute(
      path: '/register',
      builder: (context, state) => const RegisterScreen(),
    ),
    GoRoute(
      path: '/client/home',
      builder: (context, state) => const ClientHomeScreen(),
    ),
    GoRoute(
      path: '/client/profile',
      builder: (context, state) => const ClientProfileScreen(),
    ),
    GoRoute(
      path: '/client/history',
      builder: (context, state) => const ClientHistoryScreen(),
    ),
    GoRoute(
      path: '/client/verification',
      builder: (context, state) => const ClientVerificationScreen(),
    ),
    GoRoute(
      path: '/client/ride/:id',
      // Compatibilidade com links/notificações antigas: o acompanhamento
      // agora acontece dentro da Home do passageiro.
      redirect: (_, _) => '/client/home',
    ),
    GoRoute(
      path: '/client/food',
      builder: (context, state) => const FoodScreen(),
    ),
    GoRoute(
      path: '/client/pharmacies',
      builder: (context, state) => const PharmacyScreen(),
    ),
    GoRoute(
      path: '/client/rating/:id',
      builder: (context, state) =>
          RideRatingScreen(serviceId: state.pathParameters['id']!),
    ),
    GoRoute(
      path: '/client/wallet',
      builder: (context, state) => const WalletScreen(),
    ),
    GoRoute(
      path: '/client/card-registration',
      builder: (context, state) => const CardRegistrationScreen(),
    ),
    GoRoute(
      path: '/client/notifications',
      builder: (context, state) => const NotificationsScreen(),
    ),
    GoRoute(
      path: '/provider/home',
      builder: (context, state) => const ProviderHomeScreen(),
    ),
    GoRoute(
      path: '/provider/wallet',
      builder: (context, state) =>
          const ProviderHomeScreen(key: ValueKey('wallet'), tab: 1),
    ),
    GoRoute(
      path: '/provider/activity',
      builder: (context, state) =>
          const ProviderHomeScreen(key: ValueKey('activity'), tab: 2),
    ),
    GoRoute(
      path: '/provider/settings',
      builder: (context, state) =>
          const ProviderHomeScreen(key: ValueKey('settings'), tab: 3),
    ),
    GoRoute(
      path: '/provider/verification',
      builder: (context, state) => const ProviderVerificationScreen(),
    ),
    GoRoute(
      path: '/provider/profile',
      builder: (context, state) => const ProviderProfileScreen(),
    ),
  ],
);

/// Loga toda navegação de rota para facilitar debug de fluxo.
class _RouteLogger extends NavigatorObserver {
  @override
  void didPush(Route route, Route? previousRoute) {
    AppLogger.debug(
      'Router',
      'Navegação: push → ${route.settings.name ?? route.runtimeType}',
    );
  }

  @override
  void didPop(Route route, Route? previousRoute) {
    AppLogger.debug(
      'Router',
      'Navegação: pop ← ${route.settings.name ?? route.runtimeType}',
    );
  }

  @override
  void didReplace({Route? newRoute, Route? oldRoute}) {
    AppLogger.debug(
      'Router',
      'Navegação: replace → ${newRoute?.settings.name}',
    );
  }
}

class MyApp extends StatelessWidget {
  const MyApp({super.key});

  @override
  Widget build(BuildContext context) {
    return MaterialApp.router(
      debugShowCheckedModeBanner: false,
      title: 'VeloDireto',
      theme: buildBrandTheme(),
      routerConfig: _router,
    );
  }
}
```

## File: analysis_options.yaml
```yaml
# This file configures the analyzer, which statically analyzes Dart code to
# check for errors, warnings, and lints.
#
# The issues identified by the analyzer are surfaced in the UI of Dart-enabled
# IDEs (https://dart.dev/tools#ides-and-editors). The analyzer can also be
# invoked from the command line by running `flutter analyze`.

# The following line activates a set of recommended lints for Flutter apps,
# packages, and plugins designed to encourage good coding practices.
include: package:flutter_lints/flutter.yaml

linter:
  # The lint rules applied to this project can be customized in the
  # section below to disable rules from the `package:flutter_lints/flutter.yaml`
  # included above or to enable additional rules. A list of all available lints
  # and their documentation is published at https://dart.dev/lints.
  #
  # Instead of disabling a lint rule for the entire project in the
  # section below, it can also be suppressed for a single line of code
  # or a specific dart file by using the `// ignore: name_of_lint` and
  # `// ignore_for_file: name_of_lint` syntax on the line or in the file
  # producing the lint.
  rules:
    # avoid_print: false  # Uncomment to disable the `avoid_print` rule
    # prefer_single_quotes: true  # Uncomment to enable the `prefer_single_quotes` rule

# Additional information about this file can be found at
# https://dart.dev/guides/language/analysis-options
```

## File: pubspec.yaml
```yaml
name: flowai
description: "Flowai - Mobilidade local"
publish_to: 'none'
version: 1.0.0+1
environment:
  sdk: ^3.12.2

dependencies:
  flutter:
    sdk: flutter
  cupertino_icons: ^1.0.8
  http: ^1.6.0
  web_socket_channel: ^3.0.3
  shared_preferences: ^2.5.5
  provider: ^6.1.5+1
  intl: ^0.20.3
  geolocator: ^14.0.3
  sensors_plus: ^6.1.1
  uuid: ^4.6.0
  go_router: ^17.5.0
  mapbox_maps_flutter: ^2.30.1
  # Fallback Web: mapbox_maps_flutter nao tem suporte a Web,
  # entao o fallback raster usa flutter_map + latlong2.
  flutter_map: ^8.3.2
  latlong2: ^0.10.1
  image_picker: ^1.2.0
  firebase_core: ^4.14.0
  firebase_messaging: ^16.6.0
  flutter_dotenv: ^5.2.1
  flutter_local_notifications: ^19.4.2
  share_plus: ^13.3.0
  url_launcher: ^6.3.2
  flutter_svg: ^2.3.0
  font_awesome_flutter: ^11.0.0
  webview_flutter: ^4.14.1

dev_dependencies:
  flutter_test:
    sdk: flutter
  flutter_lints: ^6.0.0
  flutter_launcher_icons: ^0.14.4

flutter_launcher_icons:
  android: true
  ios: false
  image_path: assets/icon/icon-1024.png
  adaptive_icon_background: '#FFFFFF'
  adaptive_icon_foreground: assets/icon/icon-1024.png

flutter:
  uses-material-design: true
  assets:
    - .env
    - assets/map_markers/car.png
    - assets/map_markers/motorcycle.png
    - assets/login/login_background.jpeg
    - assets/branding/flowai_logo.png
    - assets/branding/flowai_app_icon.png
```
