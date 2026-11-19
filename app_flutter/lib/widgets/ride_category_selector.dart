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
            separatorBuilder: (context, index) =>
                const Divider(height: 1, indent: 64),
            itemBuilder: (context, index) {
              final category = categories[index];
              final isSelected = category.id == selectedCategoryId;
              final calculatedPrice = (basePrice * category.priceMultiplier)
                  .toStringAsFixed(2);

              return Material(
                color: isSelected
                    ? Colors.black.withValues(alpha: 0.08)
                    : Colors.transparent,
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
                        color: isSelected ? Colors.black : Colors.transparent,
                      ),
                      shape: BoxShape.circle,
                    ),
                    child: Icon(
                      category.fallbackIcon,
                      color: Colors.black87,
                      size: 24,
                    ),
                  ),
                  title: Row(
                    children: [
                      Text(
                        category.name,
                        style: TextStyle(
                          fontWeight: isSelected
                              ? FontWeight.w800
                              : FontWeight.w600,
                          fontSize: 15,
                          color: Colors.black,
                        ),
                      ),
                      const SizedBox(width: 8),
                      Container(
                        padding: const EdgeInsets.symmetric(
                          horizontal: 6,
                          vertical: 2,
                        ),
                        decoration: BoxDecoration(
                          color: Colors.grey.shade200,
                          borderRadius: BorderRadius.circular(10),
                        ),
                        child: Text(
                          '${category.etaMinutes} min',
                          style: const TextStyle(
                            fontSize: 11,
                            fontWeight: FontWeight.bold,
                          ),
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
                      color: Colors.black87,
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
