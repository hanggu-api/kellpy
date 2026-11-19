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

    expect(find.text('Pedido enviado'), findsOneWidget);
    expect(find.text('Aceito pela loja'), findsOneWidget);
    expect(find.text('Em preparo'), findsOneWidget);
    expect(find.text('Aguardando entregador'), findsOneWidget);
    expect(find.text('Saiu para entrega'), findsOneWidget);
    expect(find.text('Entregue'), findsOneWidget);
    final activeStages = tester
        .widgetList<CircleAvatar>(find.byType(CircleAvatar))
        .toList();
    expect(activeStages.map((stage) => stage.backgroundColor).toList(), [
      AppAppearance.positive,
      AppAppearance.positive,
      AppAppearance.positive,
      AppAppearance.positive,
      AppAppearance.foodPrimary,
      Colors.black12,
    ]);
    final stageTexts = tester
        .widgetList<Text>(find.byType(Text))
        .where(
          (text) => const {
            'Pedido enviado',
            'Aceito pela loja',
            'Em preparo',
            'Aguardando entregador',
            'Saiu para entrega',
            'Entregue',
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
    expect(find.text('Saiu para entrega'), findsNothing);
    expect(find.text('Entregue'), findsNothing);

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

    expect(find.text('Aguardando entregador'), findsOneWidget);
    expect(find.text('Saiu para entrega'), findsOneWidget);
    expect(find.text('Pedido enviado'), findsNothing);
    expect(find.text('Aceito pela loja'), findsNothing);
    expect(find.text('Em preparo'), findsNothing);
    expect(find.text('Entregue'), findsNothing);
  });
}
