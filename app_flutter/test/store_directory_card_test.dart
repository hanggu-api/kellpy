import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:provider/provider.dart';
import 'package:flowai/models/store.dart';
import 'package:flowai/models/user_model.dart';
import 'package:flowai/providers/auth_provider.dart';
import 'package:flowai/providers/service_provider.dart';
import 'package:flowai/widgets/store_directory_card.dart';

class _ClientAuthProvider extends AuthProvider {
  @override
  User? get user => User(
    id: 'client-1',
    name: 'Cliente',
    role: 'CLIENT',
    active: true,
    createdAt: DateTime(2026),
  );
}

void main() {
  testWidgets('shows store hours, trip time, delivery and card actions', (
    tester,
  ) async {
    var detailsTaps = 0;
    var carTaps = 0;
    var motoTaps = 0;
    final store = StoreData.fromJson({
      'id': 'store-1',
      'slug': 'smille-foods',
      'name': 'Restaurante Smille Foods',
      'type': 'food',
      'status': 'inactive',
      'distanceKm': 2.3,
      'ratingAvg': 4.7,
      'ratingCount': 120,
      'deliveryEnabled': true,
      'deliveryFeeCents': 500,
      'openingHours': ['Tuesday: 08:00 - 18:00'],
      'openNow': false,
      'location': {
        'address': 'Rua das Flores, 10',
        'neighborhood': 'Centro',
        'city': 'Imperatriz',
      },
    });

    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: ListView(
            children: [
              StoreDirectoryCard(
                store: store,
                now: DateTime(2026, 10, 20, 12, 22),
                onDetails: () => detailsTaps++,
                onRequestCar: () => carTaps++,
                onRequestMoto: () => motoTaps++,
              ),
            ],
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();

    expect(find.text('Restaurante Smille Foods'), findsOneWidget);
    expect(find.text('Alimentação'), findsOneWidget);
    expect(find.text('Aberto · fecha em 5h 38min'), findsOneWidget);
    expect(find.text('4,7 (120 avaliações)'), findsOneWidget);
    expect(find.text('2,3 km'), findsOneWidget);
    expect(find.text('Centro • Imperatriz'), findsOneWidget);
    final summary = find.byKey(const ValueKey('store-directory-summary'));
    expect(
      find.descendant(of: summary, matching: find.text('Alimentação')),
      findsOneWidget,
    );
    expect(
      find.descendant(of: summary, matching: find.text('2,3 km')),
      findsOneWidget,
    );
    expect(
      find.descendant(of: summary, matching: find.text('Centro • Imperatriz')),
      findsOneWidget,
    );
    expect(find.text('Ofertas'), findsOneWidget);
    expect(find.text('Entrega · R\$ 5,00'), findsOneWidget);
    expect(find.text('Retirada'), findsOneWidget);
    expect(find.text('Ativa'), findsNothing);
    expect(find.text('Inativa'), findsNothing);
    final images = tester.widgetList<Image>(find.byType(Image));
    expect(
      images.any(
        (image) =>
            image.image is AssetImage &&
            (image.image as AssetImage).assetName == 'assets/icon/smille.webp',
      ),
      isTrue,
    );
    expect(find.byIcon(Icons.storefront_rounded), findsNothing);

    await tester.tap(find.text('Ver detalhes'));
    await tester.pump();
    await tester.tap(find.text('—').first);
    await tester.pump();
    await tester.tap(find.text('—').last);
    await tester.pump();

    expect(detailsTaps, 1);
    expect(carTaps, 1);
    expect(motoTaps, 1);
    expect(tester.takeException(), isNull);
  });

  testWidgets('shows schedule-based status and hides it without hours', (
    tester,
  ) async {
    final stores = [
      StoreData.fromJson({
        'id': 'closing-soon',
        'name': 'Fecha em breve',
        'type': 'generic',
        'status': 'inactive',
        'openingHours': ['Tuesday: 08:00 - 13:00'],
        'openNow': false,
      }),
      StoreData.fromJson({
        'id': 'closed',
        'name': 'Fechado pela programação',
        'type': 'generic',
        'status': 'active',
        'openingHours': ['Tuesday: 08:00 - 10:00'],
        'openNow': true,
      }),
      StoreData.fromJson({
        'id': 'no-hours',
        'name': 'Sem horário',
        'type': 'generic',
        'status': 'inactive',
        'openNow': true,
      }),
    ];

    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: ListView(
            children: [
              for (final store in stores)
                StoreDirectoryCard(
                  store: store,
                  now: DateTime(2026, 10, 20, 12, 22),
                  onDetails: null,
                  onRequestCar: null,
                  onRequestMoto: null,
                ),
            ],
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();

    expect(find.text('Aberto · fecha em 38 min'), findsOneWidget);
    expect(find.text('Fechado'), findsOneWidget);
    expect(find.textContaining('Abre em'), findsNothing);
    expect(find.text('Inativa'), findsNothing);
    expect(find.text('Ativa'), findsNothing);
    expect(find.text('Aberto'), findsNothing);
    expect(tester.takeException(), isNull);
  });

  testWidgets('groups barbershops under beauty and aesthetics', (tester) async {
    final store = StoreData.fromJson({
      'id': 'store-barber',
      'name': 'Barbearia do Centro',
      'type': 'generic',
      'categoryName': 'Barber shop',
      'location': {'address': 'Centro'},
    });

    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: StoreDirectoryCard(
            store: store,
            onDetails: null,
            onRequestCar: null,
            onRequestMoto: null,
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();

    expect(
      find.byKey(const ValueKey('store-directory-category')),
      findsOneWidget,
    );
    expect(find.text('Beleza e estética'), findsOneWidget);
    expect(find.text('Barber shop'), findsNothing);
  });

  testWidgets('uses the pharmacy illustration with its Magnific attribution', (
    tester,
  ) async {
    final store = StoreData.fromJson({
      'id': 'pharmacy-no-photo',
      'name': 'Farmácia sem foto',
      'type': 'generic',
      'categoryName': 'pharmacy',
      'location': {'city': 'Imperatriz'},
    });

    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: StoreDirectoryCard(
            store: store,
            onDetails: null,
            onRequestCar: null,
            onRequestMoto: null,
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();

    final image = tester.widget<Image>(
      find.byKey(const ValueKey('store-category-photo-Farmácia')),
    );
    expect(image.semanticLabel, 'Imagem ilustrativa para Farmácia');
    expect(find.text('Ilustração: Magnific'), findsOneWidget);
    expect(find.text('Pexels'), findsNothing);
    expect(tester.takeException(), isNull);
  });

  testWidgets(
    'falls back to the category illustration for a failed store photo',
    (tester) async {
      final store = StoreData.fromJson({
        'id': 'pharmacy-broken-photo',
        'name': 'Farmácia sem foto carregável',
        'type': 'generic',
        'categoryName': 'pharmacy',
        'heroImage': 'https://images.example.com/unavailable.jpg',
        'location': {'city': 'Imperatriz'},
      });

      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: StoreDirectoryCard(
              store: store,
              onDetails: null,
              onRequestCar: null,
              onRequestMoto: null,
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();

      expect(
        find.byKey(const ValueKey('store-category-photo-Farmácia')),
        findsOneWidget,
      );
      expect(find.text('Ilustração: Magnific'), findsOneWidget);
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets('keeps Vitta Farma image before the pharmacy illustration', (
    tester,
  ) async {
    final store = StoreData.fromJson({
      'id': 'vitta-farma-popular-24',
      'slug': 'vitta-farma-popular-24',
      'name': 'VITTA FARMA POPULAR 24',
      'type': 'pharmacy',
      'location': {'city': 'Imperatriz'},
    });

    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: StoreDirectoryCard(
            store: store,
            onDetails: null,
            onRequestCar: null,
            onRequestMoto: null,
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();

    final images = tester.widgetList<Image>(find.byType(Image));
    expect(
      images.any(
        (image) =>
            image.image is AssetImage &&
            (image.image as AssetImage).assetName ==
                'assets/icon/vittafarma.webp',
      ),
      isTrue,
    );
    expect(
      find.byKey(const ValueKey('store-category-photo-Farmácia')),
      findsNothing,
    );
    expect(find.text('Ilustração: Magnific'), findsNothing);
    expect(tester.takeException(), isNull);
  });

  testWidgets('uses the provided local image for gyms without attribution', (
    tester,
  ) async {
    final store = StoreData.fromJson({
      'id': 'gym-no-photo',
      'name': 'Academia sem foto',
      'type': 'generic',
      'categoryName': 'gym',
      'location': {'city': 'Imperatriz'},
    });

    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: StoreDirectoryCard(
            store: store,
            onDetails: null,
            onRequestCar: null,
            onRequestMoto: null,
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();

    final image = tester.widget<Image>(
      find.byKey(const ValueKey('store-category-photo-Academia')),
    );
    expect(image.semanticLabel, 'Imagem ilustrativa para Academia');
    expect(find.text('Ilustração: Magnific'), findsNothing);
    expect(tester.takeException(), isNull);
  });

  testWidgets('does not reuse the pharmacy illustration for other categories', (
    tester,
  ) async {
    final store = StoreData.fromJson({
      'id': 'beauty-no-photo',
      'name': 'Salão sem imagem',
      'type': 'generic',
      'categoryName': 'beauty_salon',
      'location': {'city': 'Imperatriz'},
    });

    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: StoreDirectoryCard(
            store: store,
            onDetails: null,
            onRequestCar: null,
            onRequestMoto: null,
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();

    expect(find.byType(Image), findsNothing);
    expect(find.byIcon(Icons.storefront_rounded), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('shows free delivery as gratis without time', (tester) async {
    final store = StoreData.fromJson({
      'id': 'store-free-delivery',
      'slug': 'store-free-delivery',
      'name': 'Loja com frete grátis',
      'type': 'food',
      'status': 'active',
      'distanceKm': 1.5,
      'ratingAvg': 4.8,
      'ratingCount': 11,
      'deliveryEnabled': true,
      'deliveryFeeCents': 0,
      'openingHours': ['Tuesday: 08:00 - 18:00'],
      'openNow': true,
      'location': {
        'address': 'Rua do Comércio, 99',
        'neighborhood': 'Centro',
        'city': 'Imperatriz',
      },
    });

    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: ListView(
            children: [
              StoreDirectoryCard(
                store: store,
                now: DateTime(2026, 10, 20, 12, 22),
                onDetails: () {},
                onRequestCar: () {},
                onRequestMoto: () {},
              ),
            ],
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();

    expect(find.text('Entrega · Grátis'), findsOneWidget);
    expect(find.text('Entrega · Grátis · 20 min'), findsNothing);
  });

  testWidgets('quotes store rides with cash payment', (tester) async {
    final requestBodies = <Map<String, dynamic>>[];
    final auth = _ClientAuthProvider();
    final service = ServiceProvider(
      () => 'test-token',
      client: MockClient((request) async {
        requestBodies.add(jsonDecode(request.body) as Map<String, dynamic>);
        return http.Response(
          jsonEncode({'amount': 24.5, 'durationS': 600}),
          200,
        );
      }),
    );
    final store = StoreData.fromJson({
      'id': 'store-2',
      'slug': 'store-with-coordinates',
      'name': 'Loja com localização',
      'type': 'food',
      'status': 'active',
      'distanceKm': 2,
      'ratingAvg': 4.5,
      'ratingCount': 10,
      'deliveryEnabled': false,
      'location': {
        'address': 'Rua das Flores, 10',
        'lat': -5.51,
        'lng': -47.48,
      },
    });

    await tester.pumpWidget(
      MultiProvider(
        providers: [
          ChangeNotifierProvider<AuthProvider>.value(value: auth),
          ChangeNotifierProvider<ServiceProvider>.value(value: service),
        ],
        child: MaterialApp(
          home: Scaffold(
            body: StoreDirectoryCard(
              store: store,
              originLat: -5.52,
              originLng: -47.49,
              onDetails: () {},
              onRequestCar: () {},
              onRequestMoto: () {},
            ),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();

    expect(requestBodies, hasLength(2));
    expect(
      requestBodies.map((request) => request['paymentMethod']),
      everyElement('CASH'),
    );

    await tester.pumpWidget(const SizedBox.shrink());
    auth.dispose();
    service.dispose();
  });
}
