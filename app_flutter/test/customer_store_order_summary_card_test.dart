import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:flowai/models/store.dart';
import 'package:flowai/widgets/customer_store_order_summary_card.dart';

void main() {
  testWidgets('expands to show the full order details', (tester) async {
    final order = StoreOrderTracking.fromJson({
      'id': 'order-123',
      'status': 'PREPARING',
      'deliveryMethod': 'DELIVERY',
      'deliveryAddress': 'Avenida Central, 10',
      'totalCents': 3200,
      'deliveryFeeCents': 700,
      'paymentMethod': 'CASH_ON_DELIVERY',
      'paymentStatus': 'UNPAID',
      'notes': 'Sem cebola',
      'createdAt': '2026-11-09T12:00:00.000Z',
      'store': {
        'name': 'Restaurante Central',
        'imageUrl': 'https://example.com/store.jpg',
      },
      'destination': {},
      'items': [
        {
          'productName': 'Hambúrguer artesanal',
          'quantity': 2,
          'unitPriceCents': 1250,
          'variantName': 'Duplo',
          'notes': 'Bem passado',
          'description': 'Pão, carne e queijo',
          'imageUrl': 'https://example.com/burger.jpg',
        },
      ],
    });

    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: SingleChildScrollView(
            child: CustomerStoreOrderSummaryCard(
              order: order,
              storeName: 'Restaurante Central',
              statusLabel: 'Em preparo',
              deliveryAddress: 'Avenida Central, 10',
            ),
          ),
        ),
      ),
    );

    expect(find.text('2x Hambúrguer artesanal'), findsOneWidget);
    expect(find.textContaining('Restaurante Central'), findsOneWidget);
    expect(find.text('Sem cebola'), findsNothing);

    await tester.tap(find.byType(ExpansionTile));
    await tester.pumpAndSettle();

    expect(find.text('Itens do pedido'), findsOneWidget);
    expect(find.text('Opção: Duplo'), findsOneWidget);
    expect(find.text('Pão, carne e queijo'), findsOneWidget);
    expect(find.text('Observação: Bem passado'), findsOneWidget);
    expect(find.text('Endereço de entrega'), findsOneWidget);
    expect(find.text('Dinheiro na entrega'), findsOneWidget);
    expect(find.text('Número do pedido'), findsOneWidget);
    expect(find.text('Sem cebola'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });
}
