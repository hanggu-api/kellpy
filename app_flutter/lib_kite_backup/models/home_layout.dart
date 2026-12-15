import 'package:flutter/material.dart';

import 'package:flowai/theme/app_appearance.dart';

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

  /// Regras desconhecidas não escondem o bloco, para o servidor nunca apagar
  /// a Home.
  bool isVisible({required bool hasDestination, required bool isAvailable}) {
    if (visibleWhen['requiresDestination'] == true && !hasDestination) {
      return false;
    }
    if (visibleWhen['requiresNoDestination'] == true && hasDestination) {
      return false;
    }
    if (visibleWhen['requiresAvailable'] == true && !isAvailable) {
      return false;
    }
    return true;
  }
}

class LayoutDocumentNode {
  const LayoutDocumentNode({
    required this.type,
    required this.props,
    required this.children,
    required this.visibleWhen,
  });

  static const supportedTypes = {
    'column',
    'row',
    'stack',
    'scroll_view',
    'padding',
    'container',
    'expanded',
    'positioned',
    'safe_area',
    'spacer',
    'divider',
    'text',
    'native_slot',
  };
  static const supportedNativeSlots = {
    'map',
    'destination',
    'destination_search',
    'route_summary',
    'ride_options',
    'payment_selector',
    'ride_preferences',
    'ride_actions',
    'destination_panel',
    'notifications',
    'bottom_navigation',
    'client_discovery',
    'native_content',
    'ride_map',
    'ride_status_panel',
    'ride_pickup_photo',
    'ride_chat',
    'ride_chat_header',
    'ride_chat_messages',
    'ride_chat_composer',
    'provider_network_header',
    'provider_network_navigation',
    'store_order_status',
    'store_order_summary',
    'store_profile',
    'store_order_conversations',
    'store_order_details',
  };
  static const requiredClientHomeSlots = {
    'map',
    'destination',
    'destination_search',
    'route_summary',
    'ride_options',
    'payment_selector',
    'ride_preferences',
    'ride_actions',
    'destination_panel',
    'notifications',
    'bottom_navigation',
  };
  static const supportedVisibilityStates = {
    'destinationSearchOpen',
    'destinationPanelOpen',
    'hasDestination',
    'editingLocations',
    'showBottomNavigation',
    'trackingChatOpen',
    'pickupPhotoVisible',
  };

  final String type;
  final Map<String, dynamic> props;
  final List<LayoutDocumentNode> children;
  final Map<String, dynamic> visibleWhen;

  factory LayoutDocumentNode.fromJson(Object? value) {
    return _parse(value, depth: 0, parentType: null, counter: _NodeCounter());
  }

  static LayoutDocumentNode _parse(
    Object? value, {
    required int depth,
    required String? parentType,
    required _NodeCounter counter,
  }) {
    if (depth > 16 || ++counter.value > 180 || value is! Map) {
      throw const FormatException(
        'Documento de layout inválido ou muito grande',
      );
    }

    final json = Map<String, dynamic>.from(value);
    final type = json['type'];
    if (type is! String || !supportedTypes.contains(type)) {
      throw const FormatException('Componente de layout não suportado');
    }
    if (type == 'positioned' && parentType != 'stack') {
      throw const FormatException('positioned deve ser filho de stack');
    }
    if (type == 'expanded' && parentType != 'column' && parentType != 'row') {
      throw const FormatException('expanded deve ser filho de row ou column');
    }

    final propsRaw = json['props'];
    if (propsRaw != null && propsRaw is! Map) {
      throw const FormatException('props do layout deve ser um objeto');
    }
    final props = LayoutBlock.mapOrEmpty(propsRaw);
    final visibleRaw = json['visibleWhen'];
    if (visibleRaw != null && visibleRaw is! Map) {
      throw const FormatException('visibleWhen do layout deve ser um objeto');
    }
    final visibleWhen = LayoutBlock.mapOrEmpty(visibleRaw);
    if (visibleWhen.keys.any(
      (key) =>
          !supportedVisibilityStates.contains(key) || visibleWhen[key] is! bool,
    )) {
      throw const FormatException('Condição de visibilidade não suportada');
    }

    final childrenRaw = json['children'];
    if (childrenRaw != null && childrenRaw is! List) {
      throw const FormatException('children do layout deve ser uma lista');
    }
    final childValues = childrenRaw as List? ?? const [];
    if (childValues.length > 80) {
      throw const FormatException('Layout excede o limite de componentes');
    }
    if ((type == 'native_slot' ||
            type == 'spacer' ||
            type == 'divider' ||
            type == 'text') &&
        childValues.isNotEmpty) {
      throw const FormatException('Componente não aceita children');
    }
    if ((type == 'padding' ||
            type == 'expanded' ||
            type == 'positioned' ||
            type == 'safe_area' ||
            type == 'scroll_view') &&
        childValues.length != 1) {
      throw const FormatException('Componente exige exatamente um filho');
    }
    if (type == 'native_slot' &&
        !supportedNativeSlots.contains(props['name'])) {
      throw const FormatException('Componente nativo não registrado');
    }
    if (type == 'native_slot' && !counter.slots.add(props['name'] as String)) {
      throw const FormatException('Componente nativo duplicado');
    }

    return LayoutDocumentNode(
      type: type,
      props: props,
      visibleWhen: visibleWhen,
      children: [
        for (final child in childValues)
          _parse(child, depth: depth + 1, parentType: type, counter: counter),
      ],
    );
  }

  bool isVisible(Map<String, bool> states) {
    for (final condition in visibleWhen.entries) {
      if (states[condition.key] != condition.value) return false;
    }
    return true;
  }

  Set<String> get nativeSlots => {
    if (type == 'native_slot') props['name'] as String,
    for (final child in children) ...child.nativeSlots,
  };

  LayoutDocumentNode? findNativeSlot(String name) {
    if (type == 'native_slot' && props['name'] == name) return this;
    for (final child in children) {
      final match = child.findNativeSlot(name);
      if (match != null) return match;
    }
    return null;
  }
}

class _NodeCounter {
  int value = 0;
  final slots = <String>{};
}

/// Payload da Home com árvore JSON opcional e blocos legados.
class HomeLayout {
  static const int supportedSchemaVersion = 3;

  const HomeLayout({
    required this.key,
    required this.title,
    required this.version,
    this.schemaVersion = supportedSchemaVersion,
    this.minAppVersion,
    required this.source,
    required this.blocks,
    this.document,
    this.manifest,
    this.updatedAt,
  });

  final String key;
  final String title;
  final int version;
  final int schemaVersion;
  final String? minAppVersion;

  /// `db` quando veio do banco; `default` quando o backend usou o padrão;
  /// `none` quando a tela não tem layout cadastrado (app usa a versão fixa).
  final String source;
  final DateTime? updatedAt;
  final List<LayoutBlock> blocks;
  final LayoutDocumentNode? document;
  final ScreenManifest? manifest;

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
      schemaVersion:
          (json['schemaVersion'] as num?)?.toInt() ?? supportedSchemaVersion,
      minAppVersion: json['minAppVersion'] as String?,
      source: json['source'] as String? ?? 'default',
      updatedAt: DateTime.tryParse(json['updatedAt'] as String? ?? ''),
      blocks: blocks,
      document: json['document'] == null
          ? null
          : LayoutDocumentNode.fromJson(json['document']),
      manifest: json['manifest'] == null
          ? null
          : ScreenManifest.fromJson(json['manifest']),
    );
  }
}

class ScreenManifest {
  const ScreenManifest({
    required this.schemaVersion,
    required this.key,
    required this.title,
    required this.audience,
    required this.actions,
    required this.bindings,
    required this.nativeSlots,
    required this.requiredNativeSlots,
    required this.fallbackPolicy,
  });

  final int schemaVersion;
  final String key;
  final String title;
  final String audience;
  final Set<String> actions;
  final Set<String> bindings;
  final Set<String> nativeSlots;
  final Set<String> requiredNativeSlots;
  final String fallbackPolicy;

  factory ScreenManifest.fromJson(Object? value) {
    if (value is! Map) {
      throw const FormatException('Manifesto de tela inválido');
    }
    final json = Map<String, dynamic>.from(value);
    const allowedKeys = {
      'schemaVersion',
      'key',
      'title',
      'audience',
      'actions',
      'bindings',
      'nativeSlots',
      'requiredNativeSlots',
      'fallbackPolicy',
    };
    if (json.keys.any((key) => !allowedKeys.contains(key))) {
      throw const FormatException(
        'Manifesto de tela contém campos desconhecidos',
      );
    }
    Set<String> values(String key) {
      final raw = json[key];
      if (raw is! List || raw.any((item) => item is! String)) {
        throw FormatException('Manifesto de tela contém $key inválido');
      }
      return raw.cast<String>().toSet();
    }

    final schemaVersion = (json['schemaVersion'] as num?)?.toInt();
    final key = json['key'];
    final title = json['title'];
    final audience = json['audience'];
    final fallbackPolicy = json['fallbackPolicy'];
    if (schemaVersion == null ||
        key is! String ||
        title is! String ||
        audience is! String ||
        !const {
          'PUBLIC',
          'CLIENT',
          'PROVIDER',
          'STORE_OWNER',
          'DELIVERY_DRIVER',
        }.contains(audience) ||
        !const {'local_safe', 'unavailable'}.contains(fallbackPolicy)) {
      throw const FormatException('Manifesto de tela contém valores inválidos');
    }
    final nativeSlots = values('nativeSlots');
    final requiredNativeSlots = values('requiredNativeSlots');
    if (!nativeSlots.containsAll(requiredNativeSlots)) {
      throw const FormatException('Manifesto exige slots não registrados');
    }
    return ScreenManifest(
      schemaVersion: schemaVersion,
      key: key,
      title: title,
      audience: audience,
      actions: values('actions'),
      bindings: values('bindings'),
      nativeSlots: nativeSlots,
      requiredNativeSlots: requiredNativeSlots,
      fallbackPolicy: fallbackPolicy,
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
      case 'point_of_sale':
        return Icons.point_of_sale_rounded;
      case 'cash':
        return Icons.payments_rounded;
      case 'credit_card':
        return Icons.credit_card_rounded;
      default:
        return Icons.account_balance_wallet_rounded;
    }
  }

  static Color parseHex(String raw, {Color fallback = AppAppearance.ink}) {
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
          ? AppAppearance.ink
          : parseHex(rawColor, fallback: AppAppearance.ink),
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
