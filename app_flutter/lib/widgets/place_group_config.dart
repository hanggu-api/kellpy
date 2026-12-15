import 'package:flutter/material.dart';

import '../models/store.dart';
import '../services/maps_service.dart';

/// Config visual por grupo (Parte 2).
///
/// Mesmo scaffold para todos, só muda título da seção, ação e ícone.
/// Farmácia A e Farmácia B usam o MESMO layout, mudando só o banco.
class PlaceGroupConfig {
  final String catalogTitle;
  final String catalogDescription;
  final String searchHint;
  final String emptyCatalogTitle;
  final String emptyCatalogMessage;
  final String itemAction;
  final IconData itemIcon;
  final double imageAspectRatio;

  const PlaceGroupConfig({
    required this.catalogTitle,
    required this.catalogDescription,
    required this.searchHint,
    required this.emptyCatalogTitle,
    required this.emptyCatalogMessage,
    required this.itemAction,
    required this.itemIcon,
    required this.imageAspectRatio,
  });

  static PlaceGroupConfig of(PlaceGroup group) => switch (group) {
    PlaceGroup.food => const PlaceGroupConfig(
      catalogTitle: 'Cardápio',
      catalogDescription: 'Escolha o que vai pedir.',
      searchHint: 'Buscar no cardápio',
      emptyCatalogTitle: 'Cardápio ainda não disponível',
      emptyCatalogMessage:
          'Este estabelecimento ainda não cadastrou produtos para consulta pelo app.',
      itemAction: 'Adicionar à sacola',
      itemIcon: Icons.restaurant_menu_rounded,
      imageAspectRatio: 1.2,
    ),
    PlaceGroup.pharmacy => const PlaceGroupConfig(
      catalogTitle: 'Produtos da farmácia',
      catalogDescription: 'Encontre produtos para o seu cuidado.',
      searchHint: 'Buscar produtos da farmácia',
      emptyCatalogTitle: 'Produtos ainda não disponíveis',
      emptyCatalogMessage:
          'Esta farmácia ainda não cadastrou produtos para consulta pelo app.',
      itemAction: 'Adicionar à sacola',
      itemIcon: Icons.medication_rounded,
      imageAspectRatio: 1.5,
    ),
    PlaceGroup.fuel => const PlaceGroupConfig(
      catalogTitle: 'Combustíveis e serviços',
      catalogDescription: 'Consulte combustíveis e serviços disponíveis.',
      searchHint: 'Buscar combustíveis e serviços',
      emptyCatalogTitle: 'Combustíveis e serviços ainda não disponíveis',
      emptyCatalogMessage:
          'Este posto ainda não publicou combustíveis ou serviços para consulta no app.',
      itemAction: 'Consultar preços',
      itemIcon: Icons.local_gas_station_rounded,
      imageAspectRatio: 1.7,
    ),
    PlaceGroup.hotel => const PlaceGroupConfig(
      catalogTitle: 'Hospedagem e serviços',
      catalogDescription: 'Conheça as opções de hospedagem.',
      searchHint: 'Buscar hospedagem e serviços',
      emptyCatalogTitle: 'Hospedagem e serviços ainda não disponíveis',
      emptyCatalogMessage:
          'Este hotel ainda não publicou opções de hospedagem ou serviços para consulta no app.',
      itemAction: 'Consultar disponibilidade',
      itemIcon: Icons.hotel_rounded,
      imageAspectRatio: 1.2,
    ),
    PlaceGroup.generic => const PlaceGroupConfig(
      catalogTitle: 'Produtos e serviços',
      catalogDescription: 'Confira os produtos e serviços desta loja.',
      searchHint: 'Buscar produtos e serviços',
      emptyCatalogTitle: 'Produtos e serviços ainda não disponíveis',
      emptyCatalogMessage:
          'Esta loja ainda não cadastrou produtos ou serviços para consulta no app.',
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
  final String? promotionId;
  final String category;
  final int? priceCents;
  final bool featured;
  final double? ratingAvg;
  final int ratingCount;
  final List<PlaceMenuOptionGroupData> optionGroups;
  final List<StoreProductMedia> media;

  const PlaceCatalogItem({
    this.productKey = '',
    required this.name,
    required this.description,
    required this.image,
    required this.price,
    required this.category,
    this.priceOriginal,
    this.promotionId,
    this.priceCents,
    this.featured = false,
    this.ratingAvg,
    this.ratingCount = 0,
    this.optionGroups = const [],
    this.media = const [],
  });
}
