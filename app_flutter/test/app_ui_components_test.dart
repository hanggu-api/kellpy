import 'package:flowai/theme/app_appearance.dart';
import 'package:flowai/widgets/app_ui/app_button.dart';
import 'package:flowai/widgets/app_ui/app_dialog.dart';
import 'package:flowai/widgets/app_ui/app_quantity_stepper.dart';
import 'package:flowai/widgets/app_ui/app_selection_tile.dart';
import 'package:flowai/widgets/app_ui/app_text_field.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  Widget app(Widget child) => MaterialApp(
    theme: AppAppearance.buildTheme(),
    home: Scaffold(body: Center(child: child)),
  );

  testWidgets('button variants share the touch target and rounded shape', (
    tester,
  ) async {
    await tester.pumpWidget(
      app(
        const Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            AppButton(label: 'Primário', onPressed: _noop),
            AppButton(
              label: 'Secundário',
              variant: AppButtonVariant.secondary,
              onPressed: _noop,
            ),
            AppButton(
              label: 'Cancelar',
              variant: AppButtonVariant.destructive,
              onPressed: _noop,
            ),
            AppButton(
              label: 'Confirmar cancelamento',
              variant: AppButtonVariant.destructiveFilled,
              onPressed: _noop,
            ),
            AppButton(
              label: 'Voltar',
              variant: AppButtonVariant.text,
              onPressed: _noop,
            ),
          ],
        ),
      ),
    );

    for (final label in [
      'Primário',
      'Secundário',
      'Cancelar',
      'Confirmar cancelamento',
      'Voltar',
    ]) {
      final button = find.byWidgetPredicate(
        (widget) => widget is AppButton && widget.label == label,
      );
      expect(tester.getSize(button).height, greaterThanOrEqualTo(48));
    }

    final filled = tester.widget<FilledButton>(find.byType(FilledButton).first);
    final shape = filled.style!.shape!.resolve({});
    expect(
      (shape! as RoundedRectangleBorder).borderRadius,
      BorderRadius.circular(AppAppearance.radiusButton),
    );
  });

  testWidgets('button icon is left of its centered label', (tester) async {
    await tester.pumpWidget(
      app(
        const AppButton(
          label: 'Adicionar',
          icon: Icons.add_shopping_cart,
          onPressed: _noop,
          expand: true,
        ),
      ),
    );

    final iconCenter = tester.getCenter(find.byIcon(Icons.add_shopping_cart));
    final labelCenter = tester.getCenter(find.text('Adicionar'));
    expect(iconCenter.dx, lessThan(labelCenter.dx));
    expect((iconCenter.dy - labelCenter.dy).abs(), lessThan(2));
  });

  testWidgets('text field exposes the standard decoration and input', (
    tester,
  ) async {
    final controller = TextEditingController();
    addTearDown(controller.dispose);
    await tester.pumpWidget(
      app(
        AppTextField(
          controller: controller,
          labelText: 'Valor recebido',
          prefixText: 'R\$ ',
          keyboardType: TextInputType.number,
        ),
      ),
    );

    final decoration = tester.widget<InputDecorator>(
      find.byType(InputDecorator),
    );
    expect(decoration.decoration.labelText, 'Valor recebido');
    expect(decoration.decoration.prefixText, 'R\$ ');
    await tester.enterText(find.byType(TextFormField), '24,50');
    expect(controller.text, '24,50');
  });

  testWidgets('selection tile reports and updates its selected state', (
    tester,
  ) async {
    var selected = false;
    await tester.pumpWidget(
      app(
        StatefulBuilder(
          builder: (context, setState) => AppSelectionTile(
            title: const Text('Dinheiro'),
            subtitle: const Text('Pagamento direto'),
            leading: const Icon(Icons.payments_outlined),
            selected: selected,
            onTap: () => setState(() => selected = true),
          ),
        ),
      ),
    );

    await tester.tap(find.text('Dinheiro'));
    await tester.pump();

    expect(selected, isTrue);
    expect(find.byIcon(Icons.radio_button_checked_rounded), findsOneWidget);
    final leadingCenter = tester.getCenter(
      find.byIcon(Icons.payments_outlined),
    );
    final titleCenter = tester.getCenter(find.text('Dinheiro'));
    final trailingCenter = tester.getCenter(
      find.byIcon(Icons.radio_button_checked_rounded),
    );
    expect(leadingCenter.dx, lessThan(titleCenter.dx));
    expect(titleCenter.dx, lessThan(trailingCenter.dx));
    expect((leadingCenter.dy - titleCenter.dy).abs(), lessThan(20));
  });

  testWidgets('quantity stepper uses neutral accessible increment controls', (
    tester,
  ) async {
    var quantity = 1;
    await tester.pumpWidget(
      app(
        StatefulBuilder(
          builder: (context, setState) => AppQuantityStepper(
            value: quantity,
            onDecrement: quantity > 1 ? () => setState(() => quantity--) : null,
            onIncrement: () => setState(() => quantity++),
          ),
        ),
      ),
    );

    final decrement = tester.widget<IconButton>(
      find.byWidgetPredicate(
        (widget) =>
            widget is IconButton && widget.tooltip == 'Diminuir quantidade',
      ),
    );
    expect(tester.getSize(find.byTooltip('Diminuir quantidade')).height, 48);
    expect(
      decrement.style!.backgroundColor!.resolve({}),
      AppAppearance.neutralSurface,
    );
    expect(decrement.style!.foregroundColor!.resolve({}), AppAppearance.ink);
    expect(
      decrement.style!.side?.resolve({}) ?? BorderSide.none,
      BorderSide.none,
    );

    await tester.tap(find.byTooltip('Aumentar quantidade'));
    await tester.pump();
    expect(find.text('2'), findsOneWidget);
  });

  testWidgets('confirmation dialog returns the confirm choice', (tester) async {
    bool? confirmed;
    await tester.pumpWidget(
      MaterialApp(
        theme: AppAppearance.buildTheme(),
        home: Builder(
          builder: (context) => Scaffold(
            body: TextButton(
              onPressed: () async {
                confirmed = await showAppConfirmationDialog(
                  context: context,
                  title: 'Cancelar pedido?',
                  message: 'O cliente será avisado.',
                  confirmLabel: 'Cancelar pedido',
                  isDestructive: true,
                );
              },
              child: const Text('Abrir'),
            ),
          ),
        ),
      ),
    );

    await tester.tap(find.text('Abrir'));
    await tester.pumpAndSettle();
    expect(find.byType(AppDialog), findsOneWidget);
    await tester.tap(find.text('Cancelar pedido'));
    await tester.pumpAndSettle();

    expect(confirmed, isTrue);
  });
}

void _noop() {}
