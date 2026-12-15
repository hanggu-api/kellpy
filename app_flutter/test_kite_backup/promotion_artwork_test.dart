import 'package:flowai/models/promotion_artwork_design.dart';
import 'package:flowai/models/store.dart';
import 'package:flowai/widgets/promotion_artwork.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  test('provides 20 uniquely selectable promotion artwork templates', () {
    expect(promotionArtworkTemplates, hasLength(20));
    expect(
      promotionArtworkTemplates.map((template) => template.id).toSet(),
      hasLength(20),
    );
  });

  testWidgets('shows the product illustration and feed and story formats', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(400, 900);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    PromotionArtworkDesign? savedDesign;

    await tester.pumpWidget(
      MaterialApp(
        home: PromotionArtworkPage(
          store: StoreData(
            id: 'store-1',
            slug: 'smille-foods',
            name: 'Smille Foods',
            type: 'food',
            location: const StoreLocation(lat: null, lng: null, address: ''),
          ),
          product: const StoreProduct(
            id: 'product-1',
            name: 'Hambúrguer artesanal',
            priceCents: 2500,
            category: 'Lanches',
          ),
          promotion: StorePromotion(
            id: 'promotion-1',
            productId: 'product-1',
            productName: 'Hambúrguer artesanal',
            name: 'Oferta de lançamento',
            discountType: 'PERCENT',
            discountValue: 20,
            startsAt: DateTime(2026, 11, 12),
            endsAt: DateTime(2026, 11, 19),
            active: true,
          ),
          onDesignSaved: (design) async {
            savedDesign = design;
          },
        ),
      ),
    );
    await tester.pumpAndSettle();

    expect(find.text('Arte da promoção'), findsOneWidget);
    expect(find.text('Smille Foods'), findsOneWidget);
    expect(find.text('Hambúrguer artesanal'), findsOneWidget);
    expect(find.text('20% OFF'), findsOneWidget);
    expect(
      tester
          .getSize(
            find.byKey(const ValueKey('promotion-artwork-product-image')),
          )
          .width,
      greaterThan(100),
    );
    expect(
      tester.widget<Text>(find.text('20% OFF')).style?.color,
      const Color(0xFF188038),
    );
    expect(
      (tester
                  .widget<Container>(
                    find.byKey(const ValueKey('promotion-artwork-offer')),
                  )
                  .decoration!
              as BoxDecoration)
          .color,
      const Color(0xFFFFD54F),
    );
    expect(
      (tester
                  .widget<Container>(
                    find.byKey(const ValueKey('promotion-artwork-cta')),
                  )
                  .decoration!
              as BoxDecoration)
          .color,
      const Color(0xFFFF3D65),
    );
    expect(
      (tester
                  .widget<Container>(
                    find.byKey(
                      const ValueKey('promotion-artwork-discount-background'),
                    ),
                  )
                  .decoration!
              as BoxDecoration)
          .color,
      const PromotionArtworkDesign().colorFor(
        PromotionArtworkColorRole.background,
      ),
    );
    expect(find.text('Compartilhar ou salvar'), findsOneWidget);
    expect(tester.takeException(), isNull);

    final feedSize = tester.getSize(
      find.byKey(const ValueKey('promotion-artwork-preview-size')),
    );
    expect(feedSize.width, closeTo(feedSize.height, 1));

    await tester.tap(find.text('Stories 9:16'));
    await tester.pumpAndSettle();
    final storySize = tester.getSize(
      find.byKey(const ValueKey('promotion-artwork-preview-size')),
    );
    expect(storySize.width / storySize.height, closeTo(9 / 16, 0.01));

    await tester.tap(find.text('Editorial'));
    await tester.pumpAndSettle();
    await tester.scrollUntilVisible(
      find.text('Imagem primeiro'),
      160,
      scrollable: find.byType(Scrollable).last,
    );
    expect(
      find.byKey(const ValueKey('promotion-template-product-first')),
      findsOneWidget,
    );
    await tester.tap(
      find.byKey(const ValueKey('promotion-template-product-first')),
    );
    await tester.pumpAndSettle();
    expect(find.text('Imagem primeiro'), findsOneWidget);

    await tester.tap(find.text('Cores'));
    await tester.pumpAndSettle();
    await tester.ensureVisible(
      find.byKey(const ValueKey('promotion-color-background-#EAF6EC')),
    );
    await tester.tap(
      find.byKey(const ValueKey('promotion-color-background-#EAF6EC')),
    );
    await tester.tap(find.text('Aplicar cores'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Salvar modelo e cores'));
    await tester.pumpAndSettle();
    expect(savedDesign?.templateId, 'product-first');
    expect(savedDesign?.backgroundColor, '#EAF6EC');
    expect(tester.takeException(), isNull);
  });
}
