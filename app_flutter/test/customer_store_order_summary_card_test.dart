import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:flowai/models/store.dart';
import 'package:flowai/widgets/customer_store_order_summary_card.dart';

void main() {
  testWidgets('shows the full order details expanded initially', (
    tester,
  ) async {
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
          'productId': 'product-log-456',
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
              initiallyExpanded: true,
            ),
          ),
        ),
      ),
    );

    expect(find.text('2x Hambúrguer artesanal'), findsNWidgets(2));
    expect(find.textContaining('Restaurante Central'), findsNWidgets(2));
    expect(find.text('Itens do pedido'), findsOneWidget);
    expect(find.text('Opção: Duplo'), findsOneWidget);
    expect(find.textContaining('2 un. ×'), findsOneWidget);
    expect(find.textContaining('12,50'), findsOneWidget);
    expect(find.text('Código do produto: product-log-456'), findsOneWidget);
    expect(find.text('Pão, carne e queijo'), findsOneWidget);
    expect(find.text('Observação: Bem passado'), findsOneWidget);
    expect(find.text('Endereço de entrega'), findsOneWidget);
    expect(find.text('Dinheiro na entrega'), findsOneWidget);
    expect(find.text('Taxa de entrega'), findsOneWidget);
    expect(find.textContaining('7,00'), findsOneWidget);
    expect(find.text('Subtotal dos itens'), findsOneWidget);
    expect(find.textContaining('25,00'), findsNWidgets(2));
    expect(find.text('Código para consulta'), findsOneWidget);
    expect(find.text('order-123'), findsOneWidget);
    expect(find.text('Sem cebola'), findsOneWidget);
    expect(find.text('Total'), findsOneWidget);
    expect(find.textContaining('32,00'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('shows free delivery when the delivery fee is zero', (
    tester,
  ) async {
    final order = StoreOrderTracking.fromJson({
      'id': 'order-free-delivery',
      'status': 'PENDING',
      'deliveryMethod': 'DELIVERY',
      'totalCents': 2500,
      'deliveryFeeCents': 0,
      'paymentMethod': 'PIX',
      'paymentStatus': 'PAID',
      'store': {'name': 'Farmácia Popular'},
      'destination': {},
      'items': [],
    });

    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: CustomerStoreOrderSummaryCard(
            order: order,
            storeName: 'Farmácia Popular',
            statusLabel: 'Aguardando',
            initiallyExpanded: true,
          ),
        ),
      ),
    );

    expect(find.text('Taxa de entrega'), findsOneWidget);
    expect(find.text('Grátis'), findsOneWidget);
  });
}
