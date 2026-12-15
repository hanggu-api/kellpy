import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:flowai/widgets/driver_navigation_bar.dart';
import 'package:flowai/widgets/driver_profile_header.dart';

void main() {
  testWidgets('renders destinations and routes taps to the selected action', (
    tester,
  ) async {
    var selected = '';

    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: DriverNavigationBar(
            destinations: [
              DriverNavigationDestination(
                label: 'Radar',
                icon: Icons.radar,
                selected: false,
                onTap: () => selected = 'radar',
              ),
              DriverNavigationDestination(
                label: 'Entregas',
                icon: Icons.delivery_dining,
                selected: true,
                onTap: () => selected = 'deliveries',
              ),
            ],
          ),
        ),
      ),
    );

    expect(find.text('Radar'), findsOneWidget);
    expect(find.text('Entregas'), findsOneWidget);
    await tester.tap(find.text('Entregas'));
    expect(selected, 'deliveries');
  });

  testWidgets('shared profile header shows fallback and photo action', (
    tester,
  ) async {
    var changedPhoto = false;

    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: DriverProfileHeader(
            name: 'Entregador',
            subtitle: 'Envie foto',
            subtitleIcon: Icons.error_outline,
            subtitleColor: Colors.red,
            avatar: null,
            onChangePhoto: () => changedPhoto = true,
          ),
        ),
      ),
    );

    expect(find.text('Entregador'), findsOneWidget);
    expect(find.text('Envie foto'), findsOneWidget);
    expect(find.byIcon(Icons.person_rounded), findsOneWidget);
    expect(tester.widget<CircleAvatar>(find.byType(CircleAvatar)).radius, 38);
    final cameraIcon = tester.widget<Icon>(
      find.byIcon(Icons.photo_camera_outlined),
    );
    expect(cameraIcon.color, Colors.white);
    await tester.tap(find.byTooltip('Alterar foto do perfil'));
    expect(changedPhoto, isTrue);
  });
}
