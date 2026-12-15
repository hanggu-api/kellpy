import 'package:flutter/material.dart';

import '../theme/app_appearance.dart';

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
      iconAsset: 'assets/icon/icone2/car.webp',
      fallbackIcon: Icons.directions_car_rounded,
      priceMultiplier: 1.0,
      etaMinutes: 3,
    ),
    RideCategory(
      id: 'comfort',
      name: 'Velo Comfort',
      description: 'Carros novos com espaço extra',
      iconAsset: 'assets/icon/icone2/car.webp',
      fallbackIcon: Icons.airline_seat_recline_extra_rounded,
      priceMultiplier: 1.25,
      etaMinutes: 5,
    ),
    RideCategory(
      id: 'moto',
      name: 'Velo Moto',
      description: 'Viagens rápidas e super baratas',
      iconAsset: 'assets/icon/icone2/motorcycle.webp',
      fallbackIcon: Icons.two_wheeler_rounded,
      priceMultiplier: 0.65,
      etaMinutes: 2,
    ),
    RideCategory(
      id: 'flash',
      name: 'Velo Flash',
      description: 'Entrega rápida de objetos e encomendas',
      iconAsset: 'assets/icon/icone2/car.webp',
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
                fontSize: AppAppearance.fontSizeBodyLarge,
                fontWeight: AppAppearance.fontWeightBold,
                color: AppAppearance.paletteBlack87,
              ),
            ),
          ),
          const SizedBox(height: 6),
          ListView.separated(
            shrinkWrap: true,
            physics: const NeverScrollableScrollPhysics(),
            itemCount: categories.length,
            separatorBuilder: (context, index) =>
                const Divider(height: 1, indent: 64),
            itemBuilder: (context, index) {
              final category = categories[index];
              final isSelected = category.id == selectedCategoryId;
              final calculatedPrice = (basePrice * category.priceMultiplier)
                  .toStringAsFixed(2);

              return Material(
                color: isSelected
                    ? AppAppearance.paletteBlack.withValues(alpha: 0.08)
                    : AppAppearance.paletteTransparent,
                child: ListTile(
                  onTap: () => onCategorySelected(category),
                  contentPadding: const EdgeInsets.symmetric(
                    horizontal: 16,
                    vertical: 4,
                  ),
                  leading: Container(
                    width: 48,
                    height: 48,
                    decoration: BoxDecoration(
                      color: AppAppearance.neutralSurface,
                      border: Border.all(
                        color: isSelected
                            ? AppAppearance.paletteBlack
                            : AppAppearance.paletteTransparent,
                      ),
                      shape: BoxShape.circle,
                    ),
                    child: Icon(
                      category.fallbackIcon,
                      color: AppAppearance.paletteBlack87,
                      size: 24,
                    ),
                  ),
                  title: Row(
                    children: [
                      Text(
                        category.name,
                        style: TextStyle(
                          fontWeight: isSelected
                              ? AppAppearance.fontWeightExtraBold
                              : AppAppearance.fontWeightSemiBold,
                          fontSize: AppAppearance.fontSizeBodyCompact,
                          color: AppAppearance.paletteBlack,
                        ),
                      ),
                      const SizedBox(width: 8),
                      Container(
                        padding: const EdgeInsets.symmetric(
                          horizontal: 6,
                          vertical: 2,
                        ),
                        decoration: BoxDecoration(
                          color: AppAppearance.paletteGrey.shade200,
                          borderRadius: BorderRadius.circular(
                            AppAppearance.radiusSmall,
                          ),
                        ),
                        child: Text(
                          '${category.etaMinutes} min',
                          style: const TextStyle(
                            fontSize: AppAppearance.fontSizeCaptionSmall,
                            fontWeight: AppAppearance.fontWeightBold,
                          ),
                        ),
                      ),
                    ],
                  ),
                  subtitle: Text(
                    category.description,
                    style: TextStyle(
                      fontSize: AppAppearance.fontSizeCaption,
                      color: AppAppearance.paletteGrey.shade600,
                    ),
                  ),
                  trailing: Text(
                    'R\$ $calculatedPrice',
                    style: TextStyle(
                      fontSize: AppAppearance.fontSizeBodyLarge,
                      fontWeight: AppAppearance.fontWeightBlack,
                      color: AppAppearance.paletteBlack87,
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
