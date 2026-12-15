import 'dart:convert';

import 'package:flowai/providers/auth_provider.dart';
import 'package:flowai/screens/provider/driver_social_screen.dart';
import 'package:flowai/screens/provider/driver_social_feed_visuals.dart';
import 'package:flowai/services/provider_api.dart';
import 'package:flowai/theme/app_appearance.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:provider/provider.dart';

class _DriverSocialScreenClient extends http.BaseClient {
  _DriverSocialScreenClient({
    this.withFeedContent = false,
    this.failStories = false,
    this.storyCount = 1,
  });

  final bool withFeedContent;
  final bool failStories;
  final int storyCount;
  final paths = <String>[];

  @override
  Future<http.StreamedResponse> send(http.BaseRequest request) async {
    await request.finalize().drain<void>();
    paths.add(request.url.path);
    final body =
        failStories && request.url.path.endsWith('/driver-network/stories')
        ? <String, Object>{'error': 'Rota nao encontrada'}
        : switch (request.url.path) {
            final path when path.endsWith('/driver-network/feed') => {
              'posts': withFeedContent
                  ? <Object>[
                      {
                        'id': 'post-1',
                        'text': 'Um novo dia na estrada. #VidaDeMotorista',
                        'createdAt': DateTime.now().toIso8601String(),
                        'author': {
                          'id': 'driver-1',
                          'name': 'Carlos Motorista',
                          'verified': true,
                        },
                        'photos': [
                          {'url': '', 'width': 1920, 'height': 1080},
                          {'url': '', 'width': 800, 'height': 1200},
                        ],
                        'likeCount': 842,
                        'commentCount': 128,
                        'likedByMe': false,
                        'location': {'latitude': -5.526, 'longitude': -47.479},
                      },
                    ]
                  : <Object>[],
            },
            final path when path.endsWith('/driver-network/stories') => {
              'stories': withFeedContent
                  ? List<Object>.generate(
                      storyCount,
                      (index) => {
                        'id': 'story-${index + 1}',
                        'authorId': 'driver-${index + 2}',
                        'type': 'image',
                        'mediaUrl': '',
                        'author': {
                          'id': 'driver-${index + 2}',
                          'name': index == 0
                              ? 'Ana Motorista'
                              : 'Motorista ${index + 1}',
                        },
                      },
                    )
                  : <Object>[],
            },
            final path when path.endsWith('/driver-network/connections') => {
              'incoming': <Object>[],
              'connections': <Object>[],
              'outgoing': <Object>[],
            },
            final path when path.endsWith('/driver-network/conversations') => {
              'conversations': <Object>[],
            },
            final path when path.endsWith('/driver-network/groups') => {
              'groups': <Object>[],
            },
            _ => <String, Object>{'error': 'Rota inesperada.'},
          };
    final statusCode = body.containsKey('error') ? 404 : 200;
    return http.StreamedResponse(
      Stream.value(utf8.encode(jsonEncode(body))),
      statusCode,
    );
  }
}

void main() {
  test('keeps post image ratios within Instagram feed bounds', () {
    expect(driverSocialInstagramAspectRatio(1080, 1080), 1);
    expect(driverSocialInstagramAspectRatio(2400, 1000), closeTo(1.91, 0.001));
    expect(driverSocialInstagramAspectRatio(800, 1200), 0.8);
    expect(driverSocialInstagramAspectRatio(0, 0), 1);
  });

  testWidgets('scales the Stories rail by 25 percent', (tester) async {
    tester.view.physicalSize = const Size(360, 800);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);

    final api = ProviderApi(
      token: () => 'test-token',
      client: _DriverSocialScreenClient(withFeedContent: true, storyCount: 4),
    );

    await tester.pumpWidget(
      ChangeNotifierProvider(
        create: (_) => AuthProvider(),
        child: MaterialApp(
          theme: AppAppearance.buildTheme(
            appearance: AppAppearanceConfig.defaults('PROVIDER'),
          ),
          home: DriverSocialScreen(api: api),
        ),
      ),
    );
    await tester.pumpAndSettle();

    final storiesRail = find.byKey(
      const ValueKey('driver-social-stories-rail'),
    );
    final ownStoryCircle = find.byKey(const ValueKey('story-circle-own'));
    final otherStoryCircle = find.byKey(const ValueKey('story-circle-1'));
    final nextStoryCircle = find.byKey(const ValueKey('story-circle-2'));
    expect(find.text('Seu story'), findsOneWidget);
    expect(find.byIcon(Icons.add), findsOneWidget);
    expect(tester.getSize(storiesRail).height, 165.625);
    expect(tester.getSize(ownStoryCircle), const Size.square(106.25));
    expect(tester.getSize(otherStoryCircle), tester.getSize(ownStoryCircle));
    expect(tester.getRect(ownStoryCircle).left, 18.75);
    expect(tester.getRect(otherStoryCircle).right, lessThanOrEqualTo(360));
    expect(tester.getRect(nextStoryCircle).left, 281.25);
    expect(tester.getRect(nextStoryCircle).right, greaterThan(360));
    expect(
      tester.getSize(find.byKey(const ValueKey('story-add-badge'))),
      const Size.square(34.375),
    );
    expect(tester.widget<Text>(find.text('Seu story')).style!.fontSize, 18.75);

    await tester.tap(find.text('Seu story'));
    await tester.pumpAndSettle();
    expect(find.text('Story de texto'), findsOneWidget);
    expect(find.text('Story com foto'), findsOneWidget);
  });

  testWidgets('loads feed, driver network, conversations, and groups', (
    tester,
  ) async {
    final client = _DriverSocialScreenClient();
    final api = ProviderApi(token: () => 'test-token', client: client);

    await tester.pumpWidget(
      ChangeNotifierProvider(
        create: (_) => AuthProvider(),
        child: MaterialApp(
          theme: AppAppearance.buildTheme(
            appearance: AppAppearanceConfig.defaults('PROVIDER'),
          ),
          home: DriverSocialScreen(api: api),
        ),
      ),
    );
    await tester.pumpAndSettle();

    expect(find.text('Comunidade dos Motoristas'), findsOneWidget);
    expect(find.text('Conectando quem move a cidade'), findsOneWidget);
    expect(find.byType(TabBar), findsOneWidget);
    expect(find.text('Feed'), findsOneWidget);
    expect(find.text('Motoristas'), findsOneWidget);
    expect(find.text('Conversas'), findsOneWidget);
    expect(find.text('Grupos'), findsOneWidget);
    final tabBar = tester.widget<TabBar>(find.byType(TabBar));
    final indicator = tabBar.indicator! as BoxDecoration;
    expect(tabBar.labelColor, Colors.white);
    expect(tabBar.labelStyle?.fontSize, 15);
    expect(indicator.color, const Color(0xFF6038EA));
    expect(indicator.borderRadius, BorderRadius.circular(12));
    expect(find.text('Seu story'), findsOneWidget);
    expect(find.text('Compartilhe sua experiência...'), findsNothing);
    expect(
      Theme.of(
        tester.element(find.text('Comunidade dos Motoristas')),
      ).scaffoldBackgroundColor,
      AppAppearance.providerBackground,
    );
    expect(
      Theme.of(
        tester.element(find.text('Comunidade dos Motoristas')),
      ).colorScheme.primary,
      AppAppearance.providerPrimary,
    );
    await tester.tap(find.text('Motoristas'));
    await tester.pumpAndSettle();
    expect(find.text('Encontrar motoristas'), findsOneWidget);
    expect(find.text('Nenhum convite pendente'), findsOneWidget);

    await tester.tap(find.text('Conversas'));
    await tester.pumpAndSettle();
    expect(
      find.text('Suas conversas com outros motoristas aparecerão aqui.'),
      findsOneWidget,
    );

    await tester.tap(find.text('Grupos'));
    await tester.pumpAndSettle();
    expect(find.text('Encontre seu grupo'), findsOneWidget);
    expect(tester.widget<TabBar>(find.byType(TabBar)).controller?.index, 3);

    expect(
      client.paths.any((path) => path.endsWith('/driver-network/feed')),
      isTrue,
    );
    expect(
      client.paths.any((path) => path.endsWith('/driver-network/stories')),
      isTrue,
    );
    expect(
      client.paths.any((path) => path.endsWith('/driver-network/connections')),
      isTrue,
    );
    expect(
      client.paths.any(
        (path) => path.endsWith('/driver-network/conversations'),
      ),
      isTrue,
    );
    expect(
      client.paths.any((path) => path.endsWith('/driver-network/groups')),
      isTrue,
    );
  });

  testWidgets('can open directly on the driver network tab', (tester) async {
    final api = ProviderApi(
      token: () => 'test-token',
      client: _DriverSocialScreenClient(),
    );

    await tester.pumpWidget(
      ChangeNotifierProvider(
        create: (_) => AuthProvider(),
        child: MaterialApp(
          theme: AppAppearance.buildTheme(
            appearance: AppAppearanceConfig.defaults('PROVIDER'),
          ),
          home: DriverSocialScreen(api: api, initialTabIndex: 1),
        ),
      ),
    );
    await tester.pumpAndSettle();

    expect(find.text('Encontrar motoristas'), findsOneWidget);
    expect(tester.widget<TabBar>(find.byType(TabBar)).controller?.index, 1);
  });

  testWidgets('starts the composer expanded with the driver avatar', (
    tester,
  ) async {
    final api = ProviderApi(
      token: () => 'test-token',
      client: _DriverSocialScreenClient(),
    );

    await tester.pumpWidget(
      ChangeNotifierProvider(
        create: (_) => AuthProvider(),
        child: MaterialApp(
          theme: AppAppearance.buildTheme(
            appearance: AppAppearanceConfig.defaults('PROVIDER'),
          ),
          home: DriverSocialScreen(api: api),
        ),
      ),
    );
    await tester.pumpAndSettle();

    expect(find.text('Compartilhe sua experiência...'), findsNothing);
    expect(find.text('Publicar'), findsOneWidget);
    expect(
      tester.getSize(find.byKey(const ValueKey('post-composer-avatar'))),
      const Size.square(42),
    );

    await tester.tap(find.byTooltip('Recolher'));
    await tester.pumpAndSettle();
    expect(find.text('Compartilhe sua experiência...'), findsOneWidget);

    await tester.tap(find.text('Compartilhe sua experiência...'));
    await tester.pumpAndSettle();

    expect(tester.takeException(), isNull);
    expect(find.text('Publicar'), findsOneWidget);
    expect(find.text('Fotos 0/10'), findsOneWidget);
    expect(find.byTooltip('Gravar áudio'), findsOneWidget);
    expect(find.text('O que está rolando na pista hoje?'), findsOneWidget);
    expect(find.text('Emojis e figurinhas'), findsNothing);
    expect(find.byTooltip('Emojis e figurinhas'), findsOneWidget);

    final emojiButton = find.byTooltip('Emojis e figurinhas');
    await tester.ensureVisible(emojiButton);
    await tester.pumpAndSettle();
    await tester.tap(emojiButton);
    await tester.pumpAndSettle();
    expect(find.text('Emojis e figurinhas'), findsOneWidget);
    await tester.tap(find.byTooltip('Inserir ❤️'));
    await tester.pumpAndSettle();
    expect(
      tester.widget<TextField>(find.byType(TextField)).controller!.text,
      '❤️',
    );
  });

  testWidgets('renders live posts and original art when photos are absent', (
    tester,
  ) async {
    final client = _DriverSocialScreenClient(withFeedContent: true);
    final api = ProviderApi(token: () => 'test-token', client: client);

    await tester.pumpWidget(
      ChangeNotifierProvider(
        create: (_) => AuthProvider(),
        child: MaterialApp(
          theme: AppAppearance.buildTheme(
            appearance: AppAppearanceConfig.defaults('PROVIDER'),
          ),
          home: DriverSocialScreen(api: api),
        ),
      ),
    );
    await tester.pumpAndSettle();

    expect(find.text('Ana Motorista'), findsOneWidget);
    await tester.drag(find.byType(DriverSocialScreen), const Offset(0, -500));
    await tester.pumpAndSettle();

    expect(find.text('Carlos Motorista'), findsOneWidget);
    expect(find.textContaining('#VidaDeMotorista'), findsOneWidget);
    expect(find.byType(DriverSocialPhotoPlaceholder), findsWidgets);
    expect(find.byType(Image), findsNothing);
    expect(find.text('842'), findsOneWidget);
    expect(find.text('Localização compartilhada'), findsOneWidget);
    final gallery = find.byKey(
      const ValueKey('driver-social-post-photo-gallery'),
    );
    expect(
      tester.widget<AspectRatio>(gallery).aspectRatio,
      closeTo(16 / 9, 0.001),
    );
  });

  testWidgets('keeps feed visible when stories route is unavailable', (
    tester,
  ) async {
    final client = _DriverSocialScreenClient(
      withFeedContent: true,
      failStories: true,
    );
    final api = ProviderApi(token: () => 'test-token', client: client);

    await tester.pumpWidget(
      ChangeNotifierProvider(
        create: (_) => AuthProvider(),
        child: MaterialApp(
          theme: AppAppearance.buildTheme(
            appearance: AppAppearanceConfig.defaults('PROVIDER'),
          ),
          home: DriverSocialScreen(api: api),
        ),
      ),
    );
    await tester.pumpAndSettle();

    expect(find.text('Stories: Rota nao encontrada'), findsOneWidget);
    await tester.drag(find.byType(DriverSocialScreen), const Offset(0, -500));
    await tester.pumpAndSettle();

    expect(find.text('Carlos Motorista'), findsOneWidget);
    expect(find.textContaining('#VidaDeMotorista'), findsOneWidget);
    expect(find.text('Ainda não há publicações.'), findsNothing);
  });
}
