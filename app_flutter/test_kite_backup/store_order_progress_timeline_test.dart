import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:flowai/models/store.dart';
import 'package:flowai/theme/app_appearance.dart';
import 'package:flowai/widgets/store_order_progress_timeline.dart';

void main() {
  test('only unfinished store orders are active', () {
    final activeOrder = CustomerStoreOrder(
      id: 'order-1',
      status: 'PREPARING',
      storeName: 'Restaurante',
      totalCents: 2500,
      createdAt: DateTime.utc(2026, 11, 9),
      deliveryMethod: 'DELIVERY',
      deliveryFeeCents: 500,
      paymentMethod: 'MERCADOPAGO_PIX',
      paymentStatus: 'PAID',
    );
    final completedOrder = CustomerStoreOrder(
      id: 'order-2',
      status: 'COMPLETED',
      storeName: 'Restaurante',
      totalCents: 2500,
      createdAt: DateTime.utc(2026, 11, 9),
      deliveryMethod: 'DELIVERY',
      deliveryFeeCents: 500,
      paymentMethod: 'MERCADOPAGO_PIX',
      paymentStatus: 'PAID',
    );

    expect(activeOrder.isActive, isTrue);
    expect(completedOrder.isActive, isFalse);
  });

  testWidgets('shows progress through delivery stages', (tester) async {
    await tester.pumpWidget(
      const MaterialApp(
        home: Scaffold(
          body: StoreOrderProgressTimeline(
            status: 'OUT_FOR_DELIVERY',
            deliveryMethod: 'DELIVERY',
          ),
        ),
      ),
    );

    expect(find.text('Aguardando resposta da loja'), findsOneWidget);
    expect(find.text('Pedido recebido'), findsOneWidget);
    expect(find.text('Pedido em preparação'), findsOneWidget);
    expect(find.text('Pedido pronto para envio'), findsOneWidget);
    expect(find.text('Pedido a caminho'), findsOneWidget);
    expect(find.text('Pedido entregue'), findsOneWidget);
    final activeStages = tester
        .widgetList<CircleAvatar>(find.byType(CircleAvatar))
        .toList();
    expect(activeStages.map((stage) => stage.backgroundColor).toList(), [
      AppAppearance.positive,
      AppAppearance.positive,
      AppAppearance.positive,
      AppAppearance.positive,
      Colors.black12,
    ]);
    expect(
      find.byKey(const ValueKey('store-order-active-stage-OUT_FOR_DELIVERY')),
      findsOneWidget,
    );
    final stageTexts = tester
        .widgetList<Text>(find.byType(Text))
        .where(
          (text) => const {
            'Aguardando resposta da loja',
            'Pedido recebido',
            'Pedido em preparação',
            'Pedido pronto para envio',
            'Pedido a caminho',
            'Pedido entregue',
          }.contains(text.data),
        )
        .toList();
    expect(
      stageTexts
          .take(4)
          .every((text) => text.style?.color == AppAppearance.ink),
      isTrue,
    );
    expect(stageTexts[4].style?.color, AppAppearance.foodPrimary);
    final completedConnectors = tester
        .widgetList<Container>(find.byType(Container))
        .map((container) => container.color)
        .where((color) => color == AppAppearance.positive)
        .length;
    expect(completedConnectors, 4);
  });

  testWidgets('active status transitions to a slow blue pulse', (tester) async {
    await tester.pumpWidget(
      const MaterialApp(
        home: Scaffold(
          body: StoreOrderProgressTimeline(
            status: 'PENDING',
            deliveryMethod: 'DELIVERY',
          ),
        ),
      ),
    );

    final indicatorFinder = find.byKey(
      const ValueKey('store-order-processing-indicator'),
    );
    var indicator = tester.widget<Container>(indicatorFinder);
    var decoration = indicator.decoration as BoxDecoration;
    expect(decoration.color, AppAppearance.positive);
    expect(decoration.border!.top.color, AppAppearance.foodPrimary);
    expect(decoration.border!.top.width, 2);

    await tester.pump(const Duration(seconds: 1));
    indicator = tester.widget<Container>(indicatorFinder);
    decoration = indicator.decoration as BoxDecoration;
    expect(decoration.color, AppAppearance.foodPrimary);
    expect(decoration.border!.top.width, closeTo(0, 0.01));

    final pulseFinder = find.byKey(
      const ValueKey('store-order-processing-pulse'),
    );
    final firstScale = tester
        .widget<Transform>(pulseFinder)
        .transform
        .getMaxScaleOnAxis();
    await tester.pump(const Duration(seconds: 3));
    final laterScale = tester
        .widget<Transform>(pulseFinder)
        .transform
        .getMaxScaleOnAxis();
    expect(laterScale, isNot(closeTo(firstScale, 0.01)));
  });

  testWidgets('uses pickup stages and shows cancellation clearly', (
    tester,
  ) async {
    await tester.pumpWidget(
      const MaterialApp(
        home: Scaffold(
          body: StoreOrderProgressTimeline(
            status: 'READY_FOR_PICKUP',
            deliveryMethod: 'PICKUP',
          ),
        ),
      ),
    );

    expect(find.text('Pronto para retirada'), findsOneWidget);
    expect(find.text('Pedido a caminho'), findsNothing);
    expect(find.text('Pedido entregue'), findsNothing);

    await tester.pumpWidget(
      const MaterialApp(
        home: Scaffold(
          body: StoreOrderProgressTimeline(
            status: 'CANCELLED',
            deliveryMethod: 'PICKUP',
          ),
        ),
      ),
    );
    expect(find.text('Este pedido foi cancelado.'), findsOneWidget);

    await tester.pumpWidget(
      const MaterialApp(
        home: Scaffold(
          body: StoreOrderProgressTimeline(
            status: 'CANCELLATION_PENDING',
            deliveryMethod: 'PICKUP',
          ),
        ),
      ),
    );
    expect(
      find.text(
        'Cancelamento solicitado. Aguardando confirmação do pagamento.',
      ),
      findsOneWidget,
    );
  });

  testWidgets('shows only the current and next delivery stages when compact', (
    tester,
  ) async {
    await tester.pumpWidget(
      const MaterialApp(
        home: Scaffold(
          body: StoreOrderProgressTimeline(
            status: 'READY_FOR_PICKUP',
            deliveryMethod: 'DELIVERY',
            showCurrentAndNextOnly: true,
          ),
        ),
      ),
    );

    expect(find.text('Pedido pronto para envio'), findsOneWidget);
    expect(find.text('Pedido a caminho'), findsOneWidget);
    expect(find.text('Aguardando resposta da loja'), findsNothing);
    expect(find.text('Pedido recebido'), findsNothing);
    expect(find.text('Pedido em preparação'), findsNothing);
    expect(find.text('Pedido entregue'), findsNothing);
  });
}
