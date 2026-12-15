import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:flowai/services/dish_illustration_service.dart';
import 'package:flowai/widgets/fresh_buyer_storefront_widgets.dart';

void main() {
  testWidgets('keeps its layout and shows a dish-specific fallback', (
    tester,
  ) async {
    final service = DishIllustrationService(
      client: MockClient(
        (_) async => http.Response(jsonEncode({'images': []}), 200),
      ),
    );

    await tester.pumpWidget(
      MaterialApp(
        home: Center(
          child: SizedBox(
            width: 120,
            height: 80,
            child: StorefrontProductImage(
              productName: 'Batata frita',
              category: 'Acompanhamentos',
              illustrationService: service,
            ),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();

    expect(
      tester.getSize(find.byType(StorefrontProductImage)),
      const Size(120, 80),
    );
    expect(
      find.byKey(const ValueKey('category-fallback-fries')),
      findsOneWidget,
    );
  });

  testWidgets('loads an illustration without changing the image bounds', (
    tester,
  ) async {
    var requestCount = 0;
    final service = DishIllustrationService(
      client: MockClient((_) async {
        requestCount++;
        return http.Response(
          jsonEncode({
            'images': [
              {
                'imageUrl': 'https://upload.wikimedia.org/fries.jpg',
                'title': 'Batata frita',
                'artist': 'Autor',
                'license': 'CC BY 4.0',
                'licenseUrl': 'https://creativecommons.org/licenses/by/4.0/',
                'sourceUrl':
                    'https://commons.wikimedia.org/wiki/File:Batata_frita.jpg',
              },
            ],
          }),
          200,
        );
      }),
    );

    await tester.pumpWidget(
      MaterialApp(
        home: Center(
          child: SizedBox(
            width: 120,
            height: 80,
            child: StorefrontProductImage(
              productName: 'Batata frita',
              category: 'Acompanhamentos',
              illustrationService: service,
            ),
          ),
        ),
      ),
    );
    await tester.pump();
    await tester.pump();

    expect(requestCount, 1);
    expect(
      find.text('Imagem ilustrativa  ·  Wikimedia Commons'),
      findsOneWidget,
    );
    expect(
      tester.getSize(find.byType(StorefrontProductImage)),
      const Size(120, 80),
    );
  });
}
