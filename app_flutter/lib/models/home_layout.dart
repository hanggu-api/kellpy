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

  static List<RideOption> prioritizePixPaymentOption(
    List<RideOption> methods, {
    required bool enabled,
  }) {
    if (!enabled) return methods;
    final available = [...methods];
    final pixIndex = available.indexWhere((method) => method.key == 'PIX');
    final pix = pixIndex >= 0
        ? available.removeAt(pixIndex)
        : const RideOption(
            key: 'PIX',
            label: 'Pix',
            icon: 'pix',
            color: Color(0xFF1565C0),
          );
    available.insert(0, pix);
    return available;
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
