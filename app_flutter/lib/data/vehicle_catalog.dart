import 'package:flutter/material.dart';

import 'package:flowai/theme/app_appearance.dart';

/// Catálogo local de veículos usado no cadastro/perfil do motorista.
///
/// Centraliza marcas → modelos, cores (nome + amostra) e anos para que
/// todos os dropdowns bebam da mesma fonte. Quando trocar de tipo
/// (carro/moto) ou de marca, o modelo deve ser limpo pelo chamador.
class VehicleColorOption {
  final String name;
  final Color sample;
  const VehicleColorOption(this.name, this.sample);
}

class VehicleCatalog {
  VehicleCatalog._();

  /// Marcas por tipo de veículo.
  static const Map<String, List<String>> brandsByType = {
    'moto': ['Honda', 'Yamaha', 'Suzuki', 'Bajaj', 'Dafra', 'Kawasaki'],
    'carro': [
      'Chevrolet',
      'Fiat',
      'Volkswagen',
      'Toyota',
      'Hyundai',
      'Honda',
      'Renault',
      'Nissan',
      'Jeep',
      'Ford',
    ],
  };

  /// Modelos por marca (motos + carros mais comuns no Brasil).
  static const Map<String, List<String>> modelsByBrand = {
    // ── Motos ──
    'Honda': [
      'CG 160 Fan',
      'CG 160 Titan',
      'Biz 125',
      'Pop 110i',
      'NXR 160 Bros',
      'XRE 190',
      'CB 300F Twister',
      'PCX 160',
      'Civic',
      'City',
      'HR-V',
      'WR-V',
    ],
    'Yamaha': [
      'Factor 125',
      'Factor 150',
      'Fazer 250',
      'Crosser 150',
      'Lander 250',
      'NMax 160',
      'Neo 125',
      'Fluo 125',
    ],
    'Suzuki': ['Burgman 125', 'GSX 150', 'Gixxer 250', 'V-Strom 160'],
    'Bajaj': [
      'Pulsar N150',
      'Pulsar N250',
      'Dominar 160',
      'Dominar 200',
      'Dominar 400',
    ],
    'Dafra': ['NH 150', 'NH 190', 'Cruisym 150', 'Maxsym 400'],
    'Kawasaki': ['Ninja 300', 'Z400', 'Versys-X 300'],
    // ── Carros ──
    'Chevrolet': ['Onix', 'Onix Plus', 'Tracker', 'Spin', 'Montana'],
    'Fiat': ['Argo', 'Mobi', 'Cronos', 'Pulse', 'Fastback', 'Strada', 'Toro'],
    'Volkswagen': ['Gol', 'Polo', 'Virtus', 'Nivus', 'T-Cross', 'Saveiro'],
    'Toyota': ['Corolla', 'Corolla Cross', 'Yaris', 'Hilux', 'Etios'],
    'Hyundai': ['HB20', 'HB20S', 'Creta', 'Tucson'],
    'Renault': ['Kwid', 'Sandero', 'Logan', 'Duster', 'Oroch'],
    'Nissan': ['Versa', 'Kicks', 'Frontier'],
    'Jeep': ['Renegade', 'Compass', 'Commander'],
    'Ford': ['Ka', 'EcoSport', 'Ranger'],
  };

  /// Cores básicas com nome + amostra para exibir bolinha ao lado do nome.
  /// Inclui verde, amarelo e marrom como pedido.
  static const List<VehicleColorOption> colors = [
    VehicleColorOption('Preto', AppAppearance.ink),
    VehicleColorOption('Branco', AppAppearance.background),
    VehicleColorOption('Prata', AppAppearance.colorFFC0C0C0),
    VehicleColorOption('Cinza', AppAppearance.colorFF808080),
    VehicleColorOption('Vermelho', AppAppearance.deliveryDecline),
    VehicleColorOption('Azul', AppAppearance.colorFF1976D2),
    VehicleColorOption('Verde', AppAppearance.colorFF2E7D32),
    VehicleColorOption('Amarelo', AppAppearance.colorFFFFC107),
    VehicleColorOption('Marrom', AppAppearance.colorFF795548),
    VehicleColorOption('Bege', AppAppearance.colorFFD7CCC8),
    VehicleColorOption('Dourado', AppAppearance.colorFFB8860B),
    VehicleColorOption('Laranja', AppAppearance.colorFFF57C00),
    VehicleColorOption('Rosa', AppAppearance.colorFFEC407A),
    VehicleColorOption('Roxo', AppAppearance.colorFF7B1FA2),
    VehicleColorOption('Vinho', AppAppearance.colorFF6D1A2D),
  ];

  /// Somente os nomes, para dropdowns simples / validação no backend.
  static List<String> get colorNames => colors.map((c) => c.name).toList();

  /// Anos do modelo a partir do ano vigente + 1 (cobre modelo novo).
  /// [minimumYear] restringe a lista para não incluir anos anteriores ao mínimo.
  static List<String> years({int count = 17, int? minimumYear}) {
    final current = DateTime.now().year;
    final newestYear = current + 1;
    final oldestYear = minimumYear ?? newestYear - count + 1;
    if (oldestYear > newestYear) return const [];
    return List<String>.generate(
      newestYear - oldestYear + 1,
      (i) => '${newestYear - i}',
    );
  }

  /// Marcas disponíveis para o tipo ('carro' | 'moto'). Fora disso, todas.
  static List<String> brandsForType(String? type) {
    if (type == null) {
      final all = <String>{};
      for (final list in brandsByType.values) {
        all.addAll(list);
      }
      final sorted = all.toList()..sort();
      return sorted;
    }
    return brandsByType[type] ?? const [];
  }

  /// Modelos da marca. Se a marca atende carro+moto (ex. Honda), o [type]
  /// filtra por palavras-chave para não misturar CG 160 com Civic.
  static List<String> modelsForBrand(String? brand, {String? type}) {
    if (brand == null) return const [];
    final all = modelsByBrand[brand] ?? const [];
    if (type == null || all.isEmpty) return all;
    if (brand != 'Honda') return all;
    const motoKeywords = [
      'CG',
      'Biz',
      'Pop',
      'Bros',
      'XRE',
      'Twister',
      'PCX',
      'NXR',
      'CB ',
    ];
    final isMoto = type == 'moto';
    return all
        .where((m) => motoKeywords.any((k) => m.contains(k)) == isMoto)
        .toList();
  }

  static VehicleColorOption? colorOf(String? name) {
    if (name == null) return null;
    for (final c in colors) {
      if (c.name == name) return c;
    }
    return null;
  }
}
