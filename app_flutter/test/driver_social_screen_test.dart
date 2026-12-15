import 'dart:convert';

import 'package:flowai/providers/auth_provider.dart';
import 'package:flowai/screens/provider/driver_social_screen.dart';
import 'package:flowai/screens/provider/driver_social_network_screen.dart';
import 'package:flowai/screens/provider/driver_social_feed_visuals.dart';
import 'package:flowai/services/driver_social_api.dart';
import 'package:flowai/services/provider_api.dart';
import 'package:flowai/theme/app_appearance.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:provider/provider.dart';

class _DriverSocialScreenClient extends http.BaseClient {
  _DriverSocialScreenClient({
    this.withFeedContent = false,
    this.failStories = false,
    this.storyCount = 1,
    this.verificationStatus = 'APPROVED',
    this.withIncomingInvite = false,
    this.groups = const [],
    this.activeConnections = const [],
  });

  final bool withFeedContent;
  final bool failStories;
  final int storyCount;
  final String verificationStatus;
  final bool withIncomingInvite;
  final List<Object> groups;
  final List<Object> activeConnections;
  final paths = <String>[];
  final requests = <({String method, String path, String? body})>[];
  final searchQueries = <String>[];

  @override
  Future<http.StreamedResponse> send(http.BaseRequest request) async {
    final requestBytes = await request.finalize().toBytes();
    paths.add(request.url.path);
    final isJson = request.headers.entries.any(
      (header) =>
          header.key.toLowerCase() == 'content-type' &&
          header.value == 'application/json',
    );
    requests.add((
      method: request.method,
      path: request.url.path,
      body: isJson ? utf8.decode(requestBytes) : null,
    ));
    if (request.url.path.endsWith('/driver-network/drivers/search')) {
      searchQueries.add(request.url.queryParameters['q'] ?? '');
      return http.StreamedResponse(
        Stream.value(
          utf8.encode(
            jsonEncode([
              _driverProfile(
                id: 'driver-suggestion',
                name: 'Motorista sugerido',
              ),
            ]),
          ),
        ),
        200,
      );
    }
    final body =
        failStories && request.url.path.endsWith('/driver-network/stories')
        ? <String, Object>{'error': 'Rota nao encontrada'}
        : switch (request.url.path) {
            final path when path.endsWith('/verification/me') => {
              'configured': true,
              'status': verificationStatus,
              'assets': <Object>[],
              'requiredAssets': [
                'ID_FRONT',
                'ID_BACK',
                'VEHICLE_DOCUMENT',
                'VEHICLE_PHOTO',
                'VEHICLE_VIDEO',
              ],
            },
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
              'incoming': withIncomingInvite
                  ? <Object>[
                      {
                        'id': 'incoming-invite',
                        'counterpart': _driverProfile(
                          id: 'inviting-driver',
                          name: 'Motorista convidante',
                        ),
                      },
                    ]
                  : <Object>[],
              'connections': activeConnections,
              'outgoing': <Object>[],
            },
            final path when path.endsWith('/driver-network/conversations') => {
              'conversations': <Object>[],
            },
            final path when path.endsWith('/driver-network/groups') => {
              'groups': groups,
            },
            final path
                when path.contains('/driver-network/groups/') &&
                    path.endsWith('/invites') =>
              {'invited': true},
            final path
                when path.contains('/driver-network/groups/') &&
                    path.endsWith('/respond') =>
              {'accepted': false},
            final path
                when path.contains('/driver-network/groups/') &&
                    path.endsWith('/members/me') =>
              {'left': true},
            _ => <String, Object>{'error': 'Rota inesperada.'},
          };
    final statusCode = body.containsKey('error') ? 404 : 200;
    return http.StreamedResponse(
      Stream.value(utf8.encode(jsonEncode(body))),
      statusCode,
    );
  }
}

Map<String, Object> _driverProfile({
  required String id,
  required String name,
}) => {
  'id': id,
  'name': name,
  'vehicleType': 'carro',
  'vehicleBrand': 'Volkswagen',
  'vehicleModel': 'Polo',
  'vehicleYear': '2022',
  'completedTrips': 23,
  'passengerCount': 8,
  'operatingCity': 'Imperatriz',
  'registeredAt': DateTime.now()
      .subtract(const Duration(days: 35))
      .toIso8601String(),
  'bio': 'Motorista parceiro',
};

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

  testWidgets('starts on the feed without loading a social profile', (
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

    expect(tester.widget<TabBar>(find.byType(TabBar)).controller?.index, 0);
    expect(
      find.byKey(const ValueKey('driver-social-stories-rail')),
      findsOneWidget,
    );
    expect(find.text('Meu perfil'), findsNothing);
    expect(
      client.paths.any((path) => path.endsWith('/driver-network/profile')),
      isFalse,
    );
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
    expect(find.text('Meu perfil'), findsNothing);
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
    expect(find.text('Convites recebidos'), findsNothing);
    expect(find.text('Nenhum convite pendente'), findsNothing);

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

  testWidgets('passes the conversation recipient avatar to the chat route', (
    tester,
  ) async {
    const avatarUrl = 'https://images.example.test/recipient.png';
    final api = ProviderApi(
      token: () => 'test-token',
      client: MockClient(
        (_) async => http.Response(
          jsonEncode({
            'conversations': [
              {
                'id': 'conversation-1',
                'counterpart': {
                  'id': 'recipient-1',
                  'name': 'Motorista destinatário',
                  'avatarUrl': avatarUrl,
                },
                'lastMessage': {'body': 'Olá'},
                'unreadCount': 0,
              },
            ],
          }),
          200,
          headers: {'content-type': 'application/json'},
        ),
      ),
    );
    addTearDown(api.dispose);
    Map<String, dynamic>? openedChatExtra;
    final router = GoRouter(
      initialLocation: '/provider/network',
      routes: [
        GoRoute(
          path: '/provider/network',
          builder: (_, _) => Scaffold(
            body: DriverSocialConversationsTab(api: DriverSocialApi(api)),
          ),
        ),
        GoRoute(
          path: '/provider/network/chat/:id',
          builder: (_, state) {
            openedChatExtra = Map<String, dynamic>.from(state.extra! as Map);
            return const Scaffold(body: Text('Chat aberto'));
          },
        ),
      ],
    );
    addTearDown(router.dispose);

    await tester.pumpWidget(
      MaterialApp.router(
        theme: AppAppearance.buildTheme(
          appearance: AppAppearanceConfig.defaults('PROVIDER'),
        ),
        routerConfig: router,
      ),
    );
    await tester.pumpAndSettle();
    await tester.pump(const Duration(milliseconds: 100));
    expect(find.text('Motorista destinatário'), findsOneWidget);
    await tester.tap(find.text('Motorista destinatário'));
    await tester.pumpAndSettle();

    expect(find.text('Chat aberto'), findsOneWidget);
    expect(openedChatExtra?['counterpartAvatarUrl'], avatarUrl);
    expect(openedChatExtra?['counterpartProviderId'], 'recipient-1');
  });

  testWidgets(
    'shows received invitations only when there are pending invites',
    (tester) async {
      final client = _DriverSocialScreenClient(withIncomingInvite: true);
      final api = ProviderApi(token: () => 'test-token', client: client);
      addTearDown(api.dispose);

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

      await tester.tap(find.text('Motoristas'));
      await tester.pumpAndSettle();

      expect(find.text('Convites recebidos'), findsOneWidget);
      expect(find.text('Motorista convidante'), findsOneWidget);
      expect(find.text('Nenhum convite pendente'), findsNothing);
    },
  );

  testWidgets('blocks the social network until the driver is approved', (
    tester,
  ) async {
    final client = _DriverSocialScreenClient(
      withFeedContent: true,
      verificationStatus: 'PENDING',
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

    expect(
      find.byKey(const ValueKey('provider-document-completion-card')),
      findsOneWidget,
    );
    expect(find.text('Conclua seu cadastro'), findsOneWidget);
    expect(
      find.text(
        'A Rede dos Motoristas só será liberada após o envio de toda a documentação e a aprovação do seu cadastro.',
      ),
      findsOneWidget,
    );
    expect(find.text('Continuar cadastro'), findsOneWidget);
    expect(
      client.paths.any((path) => path.contains('/driver-network/')),
      isFalse,
    );
  });

  testWidgets('keeps network locked while submitted documents are in review', (
    tester,
  ) async {
    final client = _DriverSocialScreenClient(verificationStatus: 'IN_REVIEW');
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

    expect(find.text('Documentação em análise'), findsOneWidget);
    expect(find.text('Acompanhar análise'), findsOneWidget);
    expect(
      client.paths.any((path) => path.contains('/driver-network/')),
      isFalse,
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

  testWidgets('shows driver suggestions automatically while typing', (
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
          home: DriverSocialScreen(api: api, initialTabIndex: 1),
        ),
      ),
    );
    await tester.pumpAndSettle();

    final searchField = find.byKey(
      const ValueKey('driver-social-network-search-field'),
    );
    await tester.enterText(searchField, 'm');
    await tester.pump(const Duration(milliseconds: 350));
    expect(client.searchQueries, isEmpty);

    await tester.enterText(searchField, 'motorista');
    await tester.pump(const Duration(milliseconds: 200));
    await tester.enterText(searchField, 'motoristas');
    await tester.pump(const Duration(milliseconds: 299));
    expect(client.searchQueries, isEmpty);
    await tester.pump(const Duration(milliseconds: 1));
    await tester.pump();
    await tester.pumpAndSettle();

    expect(client.searchQueries, ['motoristas']);
    expect(find.text('Motorista sugerido'), findsOneWidget);
    expect(find.text('Motorista parceiro'), findsNothing);
    expect(find.text('Volkswagen Polo 2022'), findsOneWidget);
    expect(find.text('23 viagens · 8 passageiros'), findsOneWidget);
    expect(
      find.text('Atuação: Imperatriz · Cadastrado há 1 mês'),
      findsOneWidget,
    );
  });

  testWidgets('shows activity metrics in received driver invitations', (
    tester,
  ) async {
    final api = ProviderApi(
      token: () => 'test-token',
      client: _DriverSocialScreenClient(withIncomingInvite: true),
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

    expect(find.text('Motorista convidante'), findsOneWidget);
    expect(find.text('Volkswagen Polo 2022'), findsOneWidget);
    expect(find.text('23 viagens · 8 passageiros'), findsOneWidget);
    expect(
      find.text('Atuação: Imperatriz · Cadastrado há 1 mês'),
      findsOneWidget,
    );
  });

  testWidgets('hides driver bios and a generic vehicle type', (tester) async {
    final api = ProviderApi(
      token: () => 'test-token',
      client: _DriverSocialScreenClient(
        activeConnections: [
          {
            'id': 'sparse-connection',
            'counterpart': {
              'id': 'sparse-driver',
              'name': 'Motorista sem cadastro completo',
              'vehicleType': 'carro',
              'bio': 'Conte com nossos serviços pontualidade',
            },
          },
        ],
      ),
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
    await tester.ensureVisible(find.text('Motorista sem cadastro completo'));

    expect(find.text('Motorista sem cadastro completo'), findsOneWidget);
    expect(find.text('Conte com nossos serviços pontualidade'), findsNothing);
    expect(find.text('carro'), findsNothing);
    expect(find.textContaining('indisponível'), findsNothing);
    expect(find.textContaining('não informada'), findsNothing);
    expect(find.textContaining('Atuação:'), findsNothing);
    expect(find.textContaining('Cadastrado'), findsNothing);

    final theme = Theme.of(
      tester.element(find.text('Motorista sem cadastro completo')),
    );
    final chatButton = tester.widget<IconButton>(
      find.ancestor(
        of: find.byIcon(Icons.chat_bubble_outline),
        matching: find.byType(IconButton),
      ),
    );
    expect(
      chatButton.style?.backgroundColor?.resolve({}),
      theme.colorScheme.primary,
    );
    expect(
      chatButton.style?.foregroundColor?.resolve({}),
      theme.colorScheme.onPrimary,
    );

    final disconnectButton = tester.widget<TextButton>(
      find.widgetWithText(TextButton, 'Desconectar motorista'),
    );
    expect(
      disconnectButton.style?.foregroundColor?.resolve({}),
      theme.colorScheme.error,
    );
  });

  testWidgets('lets a driver decline a private-group invitation', (
    tester,
  ) async {
    final client = _DriverSocialScreenClient(
      groups: [
        {
          'id': 'private-group',
          'name': 'Grupo privado',
          'isPrivate': true,
          'inviteId': 'group-invite',
          'isMember': false,
        },
      ],
    );
    final api = ProviderApi(token: () => 'test-token', client: client);

    await tester.pumpWidget(
      ChangeNotifierProvider(
        create: (_) => AuthProvider(),
        child: MaterialApp(
          theme: AppAppearance.buildTheme(
            appearance: AppAppearanceConfig.defaults('PROVIDER'),
          ),
          home: DriverSocialScreen(api: api, initialTabIndex: 3),
        ),
      ),
    );
    await tester.pumpAndSettle();

    final decline = find.byTooltip('Recusar convite para o grupo');
    expect(decline, findsOneWidget);
    await tester.tap(decline);
    await tester.pumpAndSettle();

    final request = client.requests.singleWhere(
      (request) =>
          request.method == 'POST' && request.path.endsWith('/respond'),
    );
    expect(
      request.path.endsWith(
        '/driver-network/groups/private-group/invites/group-invite/respond',
      ),
      isTrue,
    );
    expect(jsonDecode(request.body!), {'accept': false});
  });

  testWidgets('lets a member invite a connected driver to a private group', (
    tester,
  ) async {
    final client = _DriverSocialScreenClient(
      groups: [
        {
          'id': 'private-group',
          'name': 'Grupo privado',
          'isPrivate': true,
          'isMember': true,
          'myRole': 'OWNER',
        },
      ],
      activeConnections: [
        {
          'counterpart': _driverProfile(
            id: 'connected-driver',
            name: 'Motorista conectado',
          ),
        },
      ],
    );
    final api = ProviderApi(token: () => 'test-token', client: client);

    await tester.pumpWidget(
      ChangeNotifierProvider(
        create: (_) => AuthProvider(),
        child: MaterialApp(
          theme: AppAppearance.buildTheme(
            appearance: AppAppearanceConfig.defaults('PROVIDER'),
          ),
          home: DriverSocialScreen(api: api, initialTabIndex: 3),
        ),
      ),
    );
    await tester.pumpAndSettle();

    await tester.tap(find.byTooltip('Mais opções do grupo'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Convidar motorista'));
    await tester.pumpAndSettle();
    expect(find.text('Motorista conectado'), findsOneWidget);
    await tester.tap(find.text('Motorista conectado'));
    await tester.pumpAndSettle();

    final request = client.requests.singleWhere(
      (request) =>
          request.method == 'POST' &&
          request.path.endsWith('/driver-network/groups/private-group/invites'),
    );
    expect(jsonDecode(request.body!), {'providerId': 'connected-driver'});
  });

  testWidgets('confirms before leaving a group', (tester) async {
    final client = _DriverSocialScreenClient(
      groups: [
        {
          'id': 'open-group',
          'name': 'Grupo aberto',
          'isPrivate': false,
          'isMember': true,
          'myRole': 'MEMBER',
        },
      ],
    );
    final api = ProviderApi(token: () => 'test-token', client: client);

    await tester.pumpWidget(
      ChangeNotifierProvider(
        create: (_) => AuthProvider(),
        child: MaterialApp(
          theme: AppAppearance.buildTheme(
            appearance: AppAppearanceConfig.defaults('PROVIDER'),
          ),
          home: DriverSocialScreen(api: api, initialTabIndex: 3),
        ),
      ),
    );
    await tester.pumpAndSettle();

    await tester.tap(find.byTooltip('Mais opções do grupo'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Sair do grupo'));
    await tester.pumpAndSettle();
    expect(find.text('Sair do grupo?'), findsOneWidget);
    await tester.tap(find.widgetWithText(TextButton, 'Sair'));
    await tester.pumpAndSettle();

    expect(
      client.requests.any(
        (request) =>
            request.method == 'DELETE' &&
            request.path.endsWith(
              '/driver-network/groups/open-group/members/me',
            ),
      ),
      isTrue,
    );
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

    final composerCard = tester.widget<Container>(
      find.byKey(const ValueKey('post-composer-card')),
    );
    final composerDecoration = composerCard.decoration! as BoxDecoration;
    expect(composerDecoration.color, const Color(0xFFF2F2F2));
    expect(
      composerDecoration.border,
      Border.all(color: const Color(0xFF757575), width: 2),
    );
    expect(composerDecoration.boxShadow ?? const <BoxShadow>[], isEmpty);

    await tester.drag(find.byType(CustomScrollView), const Offset(0, -1000));
    await tester.pumpAndSettle();
    expect(find.text('Compartilhe sua experiência...'), findsNothing);
    expect(find.text('Publicar'), findsOneWidget);
    expect(find.text('Criar publicação'), findsNothing);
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
