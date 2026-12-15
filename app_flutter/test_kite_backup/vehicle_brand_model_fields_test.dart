import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:flowai/data/vehicle_catalog.dart';
import 'package:flowai/widgets/vehicle_form_fields.dart';

void main() {
  late TextEditingController brandController;
  late TextEditingController modelController;

  setUp(() {
    brandController = TextEditingController();
    modelController = TextEditingController();
  });

  tearDown(() {
    brandController.dispose();
    modelController.dispose();
  });

  Widget buildForm({required String type}) => MaterialApp(
    home: Scaffold(
      body: Form(
        child: VehicleBrandModelFields(
          type: type,
          brandController: brandController,
          modelController: modelController,
          onChanged: () {},
        ),
      ),
    ),
  );

  void useTallViewport(WidgetTester tester) {
    tester.view.physicalSize = const Size(800, 1200);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
  }

  testWidgets('filters motorcycle models by the selected make', (tester) async {
    useTallViewport(tester);
    await tester.pumpWidget(buildForm(type: 'moto'));

    await tester.tap(find.byType(DropdownButtonFormField<String>).first);
    await tester.pumpAndSettle();
    await tester.tap(find.text('Honda').last);
    await tester.pumpAndSettle();

    await tester.tap(find.byType(DropdownButtonFormField<String>).last);
    await tester.pumpAndSettle();

    expect(find.text('CG 160 Fan'), findsOneWidget);
    expect(find.text('Civic'), findsNothing);
  });

  testWidgets('allows custom make and model values', (tester) async {
    useTallViewport(tester);
    await tester.pumpWidget(buildForm(type: 'carro'));

    await tester.tap(find.byType(DropdownButtonFormField<String>).first);
    await tester.pumpAndSettle();
    await tester.ensureVisible(find.text('Outro').last);
    await tester.tap(find.text('Outro').last);
    await tester.pumpAndSettle();

    final inputs = find.byType(TextFormField);
    await tester.enterText(inputs.at(0), 'Gurgel');
    await tester.enterText(inputs.at(1), 'BR-800');

    expect(brandController.text, 'Gurgel');
    expect(modelController.text, 'BR-800');
  });

  testWidgets('keeps bicycle make and model as free text', (tester) async {
    useTallViewport(tester);
    await tester.pumpWidget(buildForm(type: 'bicicleta'));

    expect(find.byType(TextFormField), findsNWidgets(2));
    expect(find.byType(DropdownButtonFormField<String>), findsNothing);
  });

  testWidgets('shows color choices with their color swatches', (tester) async {
    useTallViewport(tester);
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: VehicleColorField(selectedColor: null, onChanged: (_) {}),
        ),
      ),
    );

    await tester.tap(find.byType(DropdownButtonFormField<String>));
    await tester.pumpAndSettle();

    expect(find.text('Preto'), findsOneWidget);
    expect(find.text('Branco'), findsOneWidget);
    expect(find.text('Vermelho'), findsOneWidget);
    expect(
      find.byWidgetPredicate(
        (widget) =>
            widget is Container &&
            widget.decoration is BoxDecoration &&
            (widget.decoration! as BoxDecoration).shape == BoxShape.circle,
      ),
      findsNWidgets(VehicleCatalog.colors.length),
    );
  });

  testWidgets('motorcycle year list starts at the current year', (
    tester,
  ) async {
    useTallViewport(tester);
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: VehicleYearField(
            selectedYear: null,
            motorcycle: true,
            onChanged: (_) {},
          ),
        ),
      ),
    );

    await tester.tap(find.byType(DropdownButtonFormField<String>));
    await tester.pumpAndSettle();

    final currentYear = DateTime.now().year;
    expect(find.text('$currentYear'), findsOneWidget);
    expect(find.text('${currentYear + 1}'), findsOneWidget);
    expect(find.text('${currentYear - 1}'), findsNothing);
  });
}
