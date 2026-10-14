import 'package:flutter/material.dart';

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
    'moto': [
      'Honda',
      'Yamaha',
      'Suzuki',
      'Bajaj',
      'Dafra',
      'Kawasaki',
    ],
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
    'Suzuki': [
      'Burgman 125',
      'GSX 150',
      'Gixxer 250',
      'V-Strom 160',
    ],
    'Bajaj': [
      'Pulsar N150',
      'Pulsar N250',
      'Dominar 160',
      'Dominar 200',
      'Dominar 400',
    ],
    'Dafra': [
      'NH 150',
      'NH 190',
      'Cruisym 150',
      'Maxsym 400',
    ],
    'Kawasaki': [
      'Ninja 300',
      'Z400',
      'Versys-X 300',
    ],
    // ── Carros ──
    'Chevrolet': [
      'Onix',
      'Onix Plus',
      'Tracker',
      'Spin',
      'Montana',
    ],
    'Fiat': [
      'Argo',
      'Mobi',
      'Cronos',
      'Pulse',
      'Fastback',
      'Strada',
      'Toro',
    ],
    'Volkswagen': [
      'Gol',
      'Polo',
      'Virtus',
      'Nivus',
      'T-Cross',
      'Saveiro',
    ],
    'Toyota': [
      'Corolla',
      'Corolla Cross',
      'Yaris',
      'Hilux',
      'Etios',
    ],
    'Hyundai': [
      'HB20',
      'HB20S',
      'Creta',
      'Tucson',
    ],
    'Renault': [
      'Kwid',
      'Sandero',
      'Logan',
      'Duster',
      'Oroch',
    ],
    'Nissan': [
      'Versa',
      'Kicks',
      'Frontier',
    ],
    'Jeep': [
      'Renegade',
      'Compass',
      'Commander',
    ],
    'Ford': [
      'Ka',
      'EcoSport',
      'Ranger',
    ],
  };

  /// Cores básicas com nome + amostra para exibir bolinha ao lado do nome.
  /// Inclui verde, amarelo e marrom como pedido.
  static const List<VehicleColorOption> colors = [
    VehicleColorOption('Preto', Color(0xFF111111)),
    VehicleColorOption('Branco', Color(0xFFFFFFFF)),
    VehicleColorOption('Prata', Color(0xFFC0C0C0)),
    VehicleColorOption('Cinza', Color(0xFF808080)),
    VehicleColorOption('Vermelho', Color(0xFFD32F2F)),
    VehicleColorOption('Azul', Color(0xFF1976D2)),
    VehicleColorOption('Verde', Color(0xFF2E7D32)),
    VehicleColorOption('Amarelo', Color(0xFFFFC107)),
    VehicleColorOption('Marrom', Color(0xFF795548)),
    VehicleColorOption('Bege', Color(0xFFD7CCC8)),
    VehicleColorOption('Dourado', Color(0xFFB8860B)),
    VehicleColorOption('Laranja', Color(0xFFF57C00)),
    VehicleColorOption('Rosa', Color(0xFFEC407A)),
    VehicleColorOption('Roxo', Color(0xFF7B1FA2)),
    VehicleColorOption('Vinho', Color(0xFF6D1A2D)),
  ];

  /// Somente os nomes, para dropdowns simples / validação no backend.
  static List<String> get colorNames => colors.map((c) => c.name).toList();

  /// Últimos [count] anos a partir do ano vigente + 1 (cobre modelo novo).
  /// Padrão 17 anos para garantir "pelo menos 15" (atual+1 até atual-15).
  static List<String> years({int count = 17}) {
    final current = DateTime.now().year;
    return List<String>.generate(count, (i) => '${current + 1 - i}');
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
        .where((m) =>
            motoKeywords.any((k) => m.contains(k)) == isMoto)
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
