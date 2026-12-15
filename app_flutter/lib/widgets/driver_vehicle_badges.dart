import 'package:flutter/material.dart';

import '../theme/app_appearance.dart';

class DriverVehicleDescription extends StatelessWidget {
  const DriverVehicleDescription({
    super.key,
    required this.description,
    required this.fallback,
    required this.color,
    required this.isWhite,
  });

  final String description;
  final String fallback;
  final Color color;
  final bool isWhite;

  @override
  Widget build(BuildContext context) {
    final text = description.isEmpty ? fallback : description;
    final label = Text(
      text,
      maxLines: 2,
      overflow: TextOverflow.ellipsis,
      style: TextStyle(
        color: isWhite ? AppAppearance.paletteWhite : color,
        fontSize: AppAppearance.fontSizeCaption,
      ),
    );
    if (!isWhite) return label;

    return Container(
      key: const ValueKey('white-vehicle-description-background'),
      decoration: BoxDecoration(
        color: AppAppearance.paletteBlack,
        borderRadius: BorderRadius.circular(AppAppearance.radiusTiny),
      ),
      padding: const EdgeInsets.symmetric(horizontal: AppAppearance.spacing4),
      child: label,
    );
  }
}

class DriverVehiclePlate extends StatelessWidget {
  const DriverVehiclePlate({
    super.key,
    required this.plate,
    required this.vehicleColor,
  });

  final String? plate;
  final Color vehicleColor;

  @override
  Widget build(BuildContext context) {
    final value = plate?.trim().toUpperCase() ?? '';
    final compactPlate = value.replaceAll(RegExp(r'[\s-]'), '');
    final isMercosul = RegExp(
      r'^[A-Z]{3}[0-9][A-Z][0-9]{2}$',
    ).hasMatch(compactPlate);
    final hasPlate = value.isNotEmpty;
    return Semantics(
      label: hasPlate
          ? 'Placa do veículo $value'
          : 'Placa do veículo não informada',
      child: Container(
        key: const ValueKey('driver-vehicle-plate'),
        width: AppAppearance.layoutSize100,
        height: AppAppearance.layoutSize58,
        clipBehavior: Clip.antiAlias,
        decoration: BoxDecoration(
          color: AppAppearance.colorFFE9E9E9,
          borderRadius: BorderRadius.circular(AppAppearance.radiusTiny),
          border: Border.all(
            color: vehicleColor,
            width: AppAppearance.layoutSize2,
          ),
          boxShadow: const [AppAppearance.componentShadow02],
        ),
        child: Column(
          children: [
            Container(
              height: AppAppearance.layoutSize14,
              color: AppAppearance.colorFFE9E9E9,
              alignment: Alignment.center,
              child: Text(
                isMercosul ? 'BRASIL' : 'PLACA',
                style: TextStyle(
                  color: AppAppearance.paletteBlack,
                  fontSize: AppAppearance.fontSizeCaptionSmall,
                  fontWeight: AppAppearance.fontWeightBlack,
                  letterSpacing: .35,
                ),
              ),
            ),
            Expanded(
              child: Padding(
                padding: const EdgeInsets.symmetric(
                  horizontal: AppAppearance.spacing4,
                ),
                child: Center(
                  child: FittedBox(
                    fit: BoxFit.scaleDown,
                    child: Text(
                      hasPlate ? value : 'SEM PLACA',
                      maxLines: 1,
                      style: TextStyle(
                        color: AppAppearance.paletteBlack,
                        fontSize: hasPlate ? 14 : 11,
                        fontWeight: AppAppearance.fontWeightBlack,
                        letterSpacing: hasPlate ? 1 : .15,
                      ),
                    ),
                  ),
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}
