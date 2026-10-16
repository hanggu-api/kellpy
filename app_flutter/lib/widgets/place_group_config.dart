import 'package:flutter/material.dart';

import '../services/maps_service.dart';

/// Config visual por grupo (Parte 2).
///
/// Mesmo scaffold para todos, só muda título da seção, ação e ícone.
/// Farmácia A e Farmácia B usam o MESMO layout, mudando só o banco.
class PlaceGroupConfig {
  final String catalogTitle;
  final String itemAction;
  final IconData itemIcon;
  final double imageAspectRatio;

  const PlaceGroupConfig({
    required this.catalogTitle,
    required this.itemAction,
    required this.itemIcon,
    required this.imageAspectRatio,
  });

  static PlaceGroupConfig of(PlaceGroup group) => switch (group) {
    PlaceGroup.food => const PlaceGroupConfig(
      catalogTitle: 'Cardápio',
      itemAction: 'Adicionar à sacola',
      itemIcon: Icons.restaurant_menu_rounded,
      imageAspectRatio: 1.2,
    ),
    PlaceGroup.pharmacy => const PlaceGroupConfig(
      catalogTitle: 'Produtos da farmácia',
      itemAction: 'Adicionar à sacola',
      itemIcon: Icons.medication_rounded,
      imageAspectRatio: 1.5,
    ),
    PlaceGroup.fuel => const PlaceGroupConfig(
      catalogTitle: 'Combustíveis e serviços',
      itemAction: 'Consultar preços',
      itemIcon: Icons.local_gas_station_rounded,
      imageAspectRatio: 1.7,
    ),
    PlaceGroup.hotel => const PlaceGroupConfig(
      catalogTitle: 'Hospedagem e serviços',
      itemAction: 'Consultar disponibilidade',
      itemIcon: Icons.hotel_rounded,
      imageAspectRatio: 1.2,
    ),
    PlaceGroup.generic => const PlaceGroupConfig(
      catalogTitle: 'Produtos e serviços',
      itemAction: 'Consultar',
      itemIcon: Icons.inventory_2_outlined,
      imageAspectRatio: 1.7,
    ),
  };
}

/// Item do catálogo (prato / remédio / combustível / quarto).
class PlaceCatalogItem {
  final String productKey;
  final String name;
  final String description;
  final String image;
  final String price;
  final String? priceOriginal;
  final String category;
  final int? priceCents;
  final List<PlaceMenuOptionGroupData> optionGroups;

  const PlaceCatalogItem({
    this.productKey = '',
    required this.name,
    required this.description,
    required this.image,
    required this.price,
    required this.category,
    this.priceOriginal,
    this.priceCents,
    this.optionGroups = const [],
  });
}
