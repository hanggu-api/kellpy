import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:flowai/widgets/skeleton.dart';

void main() {
  testWidgets('store skeleton list does not overflow a 210 px viewport', (
    tester,
  ) async {
    await tester.pumpWidget(
      const MaterialApp(
        home: Scaffold(
          body: SizedBox(
            height: 210,
            child: StoreListingCardSkeletonList(itemCount: 3),
          ),
        ),
      ),
    );

    expect(tester.takeException(), isNull);
  });

  testWidgets('horizontal store placeholders match the two visible cards', (
    tester,
  ) async {
    await tester.pumpWidget(
      const MaterialApp(
        home: Scaffold(
          body: SizedBox(
            height: 210,
            child: StoreListingCardSkeletonList(
              itemCount: 2,
              scrollDirection: Axis.horizontal,
              itemWidth: 200,
            ),
          ),
        ),
      ),
    );

    expect(find.byType(StoreListingCardSkeleton), findsNWidgets(2));
    expect(tester.takeException(), isNull);
  });

  testWidgets('client list skeleton renders the requested card count', (
    tester,
  ) async {
    await tester.pumpWidget(
      const MaterialApp(
        home: Scaffold(body: ClientListCardSkeletonList(itemCount: 2)),
      ),
    );

    expect(
      find.byKey(const ValueKey('client-list-skeleton-0')),
      findsOneWidget,
    );
    expect(
      find.byKey(const ValueKey('client-list-skeleton-1')),
      findsOneWidget,
    );
    expect(find.byKey(const ValueKey('client-list-skeleton-2')), findsNothing);
    expect(tester.takeException(), isNull);
  });

  testWidgets('client screen skeleton fits a narrow viewport', (tester) async {
    await tester.binding.setSurfaceSize(const Size(320, 600));
    addTearDown(() => tester.binding.setSurfaceSize(null));

    await tester.pumpWidget(
      const MaterialApp(
        home: Scaffold(
          body: SizedBox(
            height: 210,
            child: ClientScreenSkeleton(itemCount: 2),
          ),
        ),
      ),
    );

    expect(find.byType(ClientListCardSkeletonList), findsOneWidget);
    expect(find.byType(Card), findsNWidgets(2));
    expect(tester.takeException(), isNull);
  });

  testWidgets('product grid skeleton renders the requested item count', (
    tester,
  ) async {
    await tester.pumpWidget(
      const MaterialApp(
        home: Scaffold(
          body: CustomScrollView(
            slivers: [SliverProductCardSkeletonGrid(itemCount: 4)],
          ),
        ),
      ),
    );

    expect(find.byType(ProductCardSkeleton), findsNWidgets(4));
    expect(tester.takeException(), isNull);
  });
}
