import 'package:flowai/theme/app_appearance.dart';
import 'package:flowai/widgets/driver_vehicle_badges.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  testWidgets('colors the vehicle description and plate by vehicle color', (
    tester,
  ) async {
    const vehicleColor = Color(0xFF2364AA);

    await tester.pumpWidget(
      const MaterialApp(
        home: Scaffold(
          body: Column(
            children: [
              DriverVehicleDescription(
                description: 'Polo · Azul',
                fallback: 'Carro',
                color: vehicleColor,
                isWhite: false,
              ),
              DriverVehiclePlate(plate: 'AER32R4', vehicleColor: vehicleColor),
            ],
          ),
        ),
      ),
    );

    final description = tester.widget<Text>(find.text('Polo · Azul'));
    expect(description.style?.color, vehicleColor);
    expect(description.style?.fontSize, 12);

    final plate = tester.widget<Container>(
      find.byKey(const ValueKey('driver-vehicle-plate')),
    );
    final plateDecoration = plate.decoration! as BoxDecoration;
    expect(plateDecoration.color, AppAppearance.colorFFE9E9E9);
    expect(plateDecoration.border!.top.color, vehicleColor);
    expect(
      tester.widget<Text>(find.text('AER32R4')).style?.color,
      Colors.black,
    );
  });

  testWidgets(
    'keeps a white vehicle label readable and colors its plate border',
    (tester) async {
      await tester.pumpWidget(
        const MaterialApp(
          home: Scaffold(
            body: Column(
              children: [
                DriverVehicleDescription(
                  description: 'Carro · Branco',
                  fallback: 'Carro',
                  color: AppAppearance.background,
                  isWhite: true,
                ),
                DriverVehiclePlate(
                  plate: 'ABC1D23',
                  vehicleColor: AppAppearance.background,
                ),
              ],
            ),
          ),
        ),
      );

      final labelBackground = tester.widget<Container>(
        find.byKey(const ValueKey('white-vehicle-description-background')),
      );
      expect(
        (labelBackground.decoration! as BoxDecoration).color,
        AppAppearance.paletteBlack,
      );
      expect(
        tester.widget<Text>(find.text('Carro · Branco')).style?.color,
        AppAppearance.paletteWhite,
      );

      final plate = tester.widget<Container>(
        find.byKey(const ValueKey('driver-vehicle-plate')),
      );
      final plateDecoration = plate.decoration! as BoxDecoration;
      expect(plateDecoration.color, AppAppearance.colorFFE9E9E9);
      expect(plateDecoration.border!.top.color, AppAppearance.background);
      expect(
        tester.widget<Text>(find.text('ABC1D23')).style?.color,
        Colors.black,
      );
      expect(tester.takeException(), isNull);
    },
  );
}
