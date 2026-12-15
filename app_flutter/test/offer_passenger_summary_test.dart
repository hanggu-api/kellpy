import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:flowai/widgets/offer_passenger_summary.dart';

void main() {
  testWidgets(
    'shows passenger name, completed trips, rating, and signup date',
    (tester) async {
      await tester.pumpWidget(
        const MaterialApp(
          home: Scaffold(
            body: OfferPassengerSummary(
              passenger: {
                'name': 'Mariana Silva',
                'completedTrips': 12,
                'ratingAvg': 4.8,
                'ratingCount': 5,
                'createdAt': '2024-03-08T00:00:00.000Z',
              },
            ),
          ),
        ),
      );

      expect(find.text('Mariana Silva'), findsOneWidget);
      expect(find.text('12 viagens'), findsOneWidget);
      expect(find.text('4,8 (5)'), findsOneWidget);
      expect(find.textContaining('No app desde '), findsOneWidget);
    },
  );

  testWidgets('shows safe fallbacks when passenger data is incomplete', (
    tester,
  ) async {
    await tester.pumpWidget(
      const MaterialApp(
        home: Scaffold(body: OfferPassengerSummary(passenger: {})),
      ),
    );

    expect(find.text('Passageiro'), findsOneWidget);
    expect(find.text('0 viagens'), findsOneWidget);
    expect(find.text('Sem avaliações'), findsOneWidget);
    expect(find.text('Data de cadastro indisponível'), findsOneWidget);
  });

  testWidgets('uses the supplied demo avatar when the passenger has no photo', (
    tester,
  ) async {
    const demoAvatar = AssetImage('assets/debug/driver-avatar-male.jpg');
    await tester.pumpWidget(
      const MaterialApp(
        home: Scaffold(
          body: OfferPassengerSummary(
            compact: true,
            passenger: {'name': 'Passageiro'},
            fallbackAvatar: demoAvatar,
          ),
        ),
      ),
    );

    final image = tester.widget<Image>(find.byType(Image));
    expect(image.image, same(demoAvatar));
  });

  testWidgets('compact summary shows passenger icon, name, trips, and rating', (
    tester,
  ) async {
    await tester.pumpWidget(
      const MaterialApp(
        home: Scaffold(
          body: OfferPassengerSummary(
            compact: true,
            passenger: {
              'name': 'Mariana Silva',
              'completedTrips': 12,
              'ratingAvg': 4.8,
              'ratingCount': 5,
            },
          ),
        ),
      ),
    );

    expect(find.byIcon(Icons.person_rounded), findsOneWidget);
    expect(find.text('Mariana Silva'), findsOneWidget);
    expect(find.text('12 viagens'), findsOneWidget);
    expect(find.text('4,8'), findsOneWidget);
    expect(find.textContaining('No app desde '), findsNothing);
  });

  testWidgets('compact summary shows an enlarged tappable passenger photo', (
    tester,
  ) async {
    const avatar =
        'data:image/png;base64,iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAQAAAC1HAwCAAAAC0lEQVR42mNk+A8AAQUBAScY42YAAAAASUVORK5CYII=';
    var photoOpened = false;
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: OfferPassengerSummary(
            compact: true,
            avatarRadius: 54,
            passenger: {
              'name': 'Mariana Silva',
              'avatarUrl': avatar,
              'completedTrips': 12,
              'ratingAvg': 4.8,
              'ratingCount': 5,
            },
            onAvatarTap: (_) {
              photoOpened = true;
            },
          ),
        ),
      ),
    );

    final photo = find.byKey(const ValueKey('passenger-profile-photo'));
    expect(tester.getSize(photo).height, 108);
    expect(find.text('12 viagens'), findsOneWidget);
    expect(find.text('4,8'), findsOneWidget);
    await tester.tap(photo);
    expect(photoOpened, isTrue);
  });
}
