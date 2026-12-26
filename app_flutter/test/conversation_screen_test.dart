import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:cached_network_image/cached_network_image.dart';
import 'package:go_router/go_router.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:just_audio/just_audio.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'package:flowai/modules/conversation/conversation_data_source.dart';
import 'package:flowai/screens/shared/conversation_screen.dart';
import 'package:flowai/screens/shared/conversation_avatar.dart';
import 'package:flowai/services/provider_api.dart';
import 'package:flowai/theme/app_appearance.dart';

void main() {
  testWidgets('full-screen chat keeps the composer above the keyboard', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(400, 800);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    addTearDown(tester.view.resetViewInsets);

    await tester.pumpWidget(
      MaterialApp(
        home: ConversationScreen(
          dataSource: _EmptyConversationDataSource(),
          title: 'Conversa',
          showPresence: false,
          conversationKeyPrefix: 'driver-social-chat',
        ),
      ),
    );
    await tester.pump();

    final composer = find.byKey(const ValueKey('driver-social-chat-composer'));
    expect(composer, findsOneWidget);
    expect(tester.getBottomRight(composer).dy, 800);

    tester.view.viewInsets = const FakeViewPadding(bottom: 280);
    await tester.pump();

    expect(tester.getBottomRight(composer).dy, 520);
  });

  test('conversation appearance applies the shared chat theme', () {
    final theme = ConversationAppearance.apply(AppAppearance.buildTheme());

    expect(theme.scaffoldBackgroundColor, AppAppearance.background);
    expect(theme.colorScheme.primary, ConversationAppearance.primary);
    expect(
      theme.inputDecorationTheme.fillColor,
      ConversationAppearance.surface,
    );
  });

  testWidgets('shows the recipient avatar and current presence in the header', (
    tester,
  ) async {
    const avatarUrl = 'https://images.example.test/recipient.png';
    var recipientOnline = true;
    final api = ProviderApi(
      token: () => 'test-token',
      client: MockClient((request) async {
        if (request.url.path.endsWith('/chat/moderation/terms')) {
          return http.Response(
            jsonEncode({'terms': <String>[]}),
            200,
            headers: {'content-type': 'application/json'},
          );
        }
        if (request.method == 'GET' && request.url.path.endsWith('/messages')) {
          return http.Response(
            jsonEncode({
              'presence': {'isOnline': recipientOnline, 'isTyping': false},
              'messages': <Object>[],
            }),
            200,
            headers: {'content-type': 'application/json'},
          );
        }
        if (request.method == 'POST' &&
            request.url.path.endsWith('/presence')) {
          return http.Response(
            jsonEncode({'online': true}),
            200,
            headers: {'content-type': 'application/json'},
          );
        }
        throw StateError('Unexpected chat API path: ${request.url.path}');
      }),
    );
    addTearDown(api.dispose);

    await tester.pumpWidget(
      MaterialApp(
        theme: ConversationAppearance.apply(AppAppearance.buildTheme()),
        home: ConversationScreen(
          api: api,
          messagePath: '/driver-network/conversations/conversation-1/messages',
          title: 'Motorista destinatário',
          avatarUrl: avatarUrl,
          avatarSeed: 'recipient-1',
          presencePath: '/driver-network/presence',
          presenceTargetId: 'recipient-1',
          showPresence: true,
          conversationKeyPrefix: 'driver-social-chat',
        ),
      ),
    );
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 100));

    expect(find.text('Motorista destinatário'), findsOneWidget);
    expect(find.text('online'), findsOneWidget);
    final avatar = tester.widget<Image>(
      find.descendant(
        of: find.byKey(const ValueKey('driver-social-chat-header')),
        matching: find.byType(Image),
      ),
    );
    expect(avatar.image, isA<CachedNetworkImageProvider>());
    expect((avatar.image as CachedNetworkImageProvider).url, avatarUrl);

    recipientOnline = false;
    await tester.tap(find.byTooltip('Atualizar conversa'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 100));

    expect(find.text('offline'), findsOneWidget);
  });

  testWidgets('ride chat sends text to the ride conversation', (tester) async {
    const serviceId = '33333333-3333-4333-8333-333333333333';
    SharedPreferences.setMockInitialValues({});
    final messages = <Map<String, dynamic>>[];
    final layoutClient = MockClient(
      (_) async => http.Response(
        jsonEncode({
          'key': 'provider_ride_chat',
          'title': 'Chat da corrida',
          'version': 0,
          'source': 'none',
          'blocks': [],
        }),
        200,
        headers: {'content-type': 'application/json'},
      ),
    );
    final api = ProviderApi(
      token: () => null,
      client: MockClient((request) async {
        if (request.url.path.endsWith('/chat/moderation/terms') &&
            request.method == 'GET') {
          return http.Response(
            jsonEncode({'terms': <String>[]}),
            200,
            headers: {'content-type': 'application/json'},
          );
        }

        if (request.url.path.endsWith('/services/$serviceId/chat/messages') &&
            request.method == 'GET') {
          return http.Response(
            jsonEncode({
              'presence': {
                'isOnline': true,
                'isTyping': false,
                'lastSeenAt': null,
              },
              'messages': messages,
            }),
            200,
            headers: {'content-type': 'application/json'},
          );
        }
        if (request.url.path.endsWith('/services/$serviceId/chat/presence')) {
          return http.Response(
            jsonEncode({'online': true}),
            200,
            headers: {'content-type': 'application/json'},
          );
        }
        if (request.url.path.endsWith('/services/$serviceId/chat/messages') &&
            request.method == 'POST') {
          final body = jsonDecode(request.body) as Map<String, dynamic>;
          messages.add({
            'id': 'message-${messages.length + 1}',
            'body': body['body'],
            'kind': body['kind'],
            'createdAt': DateTime.now().toIso8601String(),
            'mine': true,
            'readAt': null,
          });

          return http.Response(
            jsonEncode({'id': 'message-${messages.length}'}),
            201,
            headers: {'content-type': 'application/json'},
          );
        }
        fail('Unexpected chat API path: ${request.url.path}');
      }),
    );
    addTearDown(api.dispose);

    await tester.pumpWidget(
      MaterialApp(
        theme: ConversationAppearance.apply(AppAppearance.buildTheme()),
        home: ConversationScreen(
          api: api,
          layoutClient: layoutClient,
          messagePath: '/services/$serviceId/chat/messages',
          mediaPath: '/services/$serviceId/chat/media',
          rideServiceId: serviceId,
          title: 'Motorista',
        ),
      ),
    );
    await tester.pump();
    await tester.pump(const Duration(seconds: 1));

    expect(find.byType(AlertDialog), findsNothing);

    await tester.enterText(find.byType(TextField), 'Boa viagem!');
    await tester.pump();
    await tester.tap(find.byTooltip('Enviar mensagem'));
    await tester.pump();
    await tester.pump(const Duration(seconds: 1));

    expect(messages, hasLength(1));
    expect(messages.single['body'], 'Boa viagem!');
    expect(find.text('Boa viagem!'), findsOneWidget);

    expect(
      find.byKey(const ValueKey('ride-chat-bubble-message-1')),
      findsOneWidget,
    );

    messages.single['readAt'] = DateTime.now().toIso8601String();
    await tester.pump(const Duration(seconds: 15));
    await tester.pump(const Duration(seconds: 1));

    final readIcon = tester.widget<Icon>(find.byIcon(Icons.done_all));
    expect(readIcon.color, const Color(0xFF0095F6));
  });

  testWidgets(
    'keeps a newly received unread message green after it is marked read',
    (tester) async {
      final previousMessage = <String, dynamic>{
        'id': 'previous-message',
        'body': 'Mensagem antiga',
        'kind': 'TEXT',
        'createdAt': DateTime.now()
            .subtract(const Duration(minutes: 5))
            .toIso8601String(),
        'mine': false,
        'readAt': DateTime.now()
            .subtract(const Duration(minutes: 4))
            .toIso8601String(),
      };
      final message = <String, dynamic>{
        'id': 'new-message',
        'body': 'Nova mensagem',
        'kind': 'TEXT',
        'createdAt': DateTime.now().toIso8601String(),
        'mine': false,
        'readAt': null,
      };
      var messageLoads = 0;
      final layoutClient = MockClient(
        (_) async => http.Response(
          jsonEncode({
            'key': 'provider_direct_chat',
            'title': 'Conversa',
            'version': 0,
            'source': 'none',
            'blocks': [],
          }),
          200,
          headers: {'content-type': 'application/json'},
        ),
      );
      final api = ProviderApi(
        token: () => null,
        client: MockClient((request) async {
          if (request.url.path.endsWith('/chat/moderation/terms')) {
            return http.Response(
              jsonEncode({'terms': <String>[]}),
              200,
              headers: {'content-type': 'application/json'},
            );
          }
          if (request.url.path.endsWith('/conversations/direct-1/messages')) {
            messageLoads++;
            if (messageLoads > 1) {
              message['readAt'] = DateTime.now().toIso8601String();
            }
            return http.Response(
              jsonEncode({
                'presence': {},
                'messages': [previousMessage, message],
              }),
              200,
              headers: {'content-type': 'application/json'},
            );
          }
          fail('Unexpected chat API path: ${request.url.path}');
        }),
      );
      addTearDown(api.dispose);

      await tester.pumpWidget(
        MaterialApp(
          theme: ConversationAppearance.apply(AppAppearance.buildTheme()),
          home: ConversationScreen(
            api: api,
            layoutClient: layoutClient,
            messagePath: '/driver-network/conversations/direct-1/messages',
            title: 'Motorista',
            showPresence: false,
            conversationKeyPrefix: 'driver-social-chat',
            refreshInterval: const Duration(seconds: 1),
          ),
        ),
      );
      await tester.pumpAndSettle();

      final messageBubble = find.byKey(
        const ValueKey('driver-social-chat-message-new-message'),
      );
      expect(messageLoads, 1);
      final previousMessageBubble = find.byKey(
        const ValueKey('driver-social-chat-message-previous-message'),
      );
      expect(
        (tester.widget<Container>(previousMessageBubble).decoration!
                as BoxDecoration)
            .color,
        const Color(0xFFF0F0F0),
      );
      expect(
        (tester.widget<Container>(messageBubble).decoration! as BoxDecoration)
            .color,
        ConversationAppearance.unreadIncomingBubble,
      );

      await tester.pump(const Duration(seconds: 1));
      await tester.pump();

      expect(messageLoads, greaterThan(1));
      expect(message['readAt'], isNotNull);
      expect(
        (tester.widget<Container>(messageBubble).decoration! as BoxDecoration)
            .color,
        ConversationAppearance.unreadIncomingBubble,
      );
    },
  );

  testWidgets(
    'ride chat back button returns to provider home when opened directly',
    (tester) async {
      SharedPreferences.setMockInitialValues({});
      const serviceId = 'ride-123';
      final layoutClient = MockClient(
        (_) async => http.Response(
          jsonEncode({
            'key': 'provider_ride_chat',
            'title': 'Chat da corrida',
            'version': 0,
            'source': 'none',
            'blocks': [],
          }),
          200,
          headers: {'content-type': 'application/json'},
        ),
      );
      final api = ProviderApi(
        token: () => null,
        client: MockClient((request) async {
          if (request.url.path.endsWith('/chat/moderation/terms')) {
            return http.Response(
              jsonEncode({'terms': <String>[]}),
              200,
              headers: {'content-type': 'application/json'},
            );
          }
          if (request.url.path.endsWith('/messages')) {
            return http.Response(
              jsonEncode({
                'presence': {'isOnline': true, 'isTyping': false},
                'messages': <Map<String, dynamic>>[],
              }),
              200,
              headers: {'content-type': 'application/json'},
            );
          }
          if (request.url.path.endsWith('/chat/presence')) {
            return http.Response(
              jsonEncode({'ok': true}),
              200,
              headers: {'content-type': 'application/json'},
            );
          }
          fail('Unexpected ride chat API path: ${request.url.path}');
        }),
      );
      addTearDown(api.dispose);
      final router = GoRouter(
        initialLocation: '/provider/ride-chat/$serviceId',
        routes: [
          GoRoute(
            path: '/provider/ride-chat/:id',
            builder: (_, state) => ConversationScreen(
              api: api,
              layoutClient: layoutClient,
              messagePath:
                  '/services/${state.pathParameters['id']}/chat/messages',
              mediaPath: '/services/${state.pathParameters['id']}/chat/media',
              rideServiceId: state.pathParameters['id']!,
              title: 'Chat da corrida',
            ),
          ),
          GoRoute(
            path: '/provider/home',
            builder: (_, _) =>
                const Scaffold(body: Center(child: Text('Home do motorista'))),
          ),
        ],
      );
      addTearDown(router.dispose);

      await tester.pumpWidget(MaterialApp.router(routerConfig: router));
      await tester.pump();
      await tester.pump(const Duration(seconds: 1));

      expect(find.byTooltip('Voltar'), findsOneWidget);
      await tester.tap(find.byTooltip('Voltar'));
      await tester.pumpAndSettle();

      expect(
        router.routerDelegate.currentConfiguration.uri.path,
        '/provider/home',
      );
      expect(find.text('Home do motorista'), findsOneWidget);
    },
  );

  testWidgets(
    'inline ride chat shows a driver message and opens the full chat to reply',
    (tester) async {
      final serviceId = '33333333-3333-4333-8333-333333333333';
      final messages = <Map<String, dynamic>>[];
      var replyOpened = false;
      final api = ProviderApi(
        token: () => null,
        client: MockClient((request) async {
          if (request.url.path.endsWith('/chat/moderation/terms') &&
              request.method == 'GET') {
            return http.Response(
              jsonEncode({'terms': <String>[]}),
              200,
              headers: {'content-type': 'application/json'},
            );
          }
          if (request.url.path.endsWith('/messages') &&
              request.method == 'GET') {
            return http.Response(
              jsonEncode({
                'presence': {'isOnline': true, 'isTyping': false},
                'messages': messages,
              }),
              200,
              headers: {'content-type': 'application/json'},
            );
          }
          if (request.url.path.endsWith('/chat/presence')) {
            return http.Response(
              jsonEncode({'ok': true}),
              200,
              headers: {'content-type': 'application/json'},
            );
          }
          fail('Unexpected ride chat API path: ${request.url.path}');
        }),
      );
      addTearDown(api.dispose);

      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: ConversationScreen(
              api: api,
              messagePath: '/services/$serviceId/chat/messages',
              mediaPath: '/services/$serviceId/chat/media',
              rideServiceId: serviceId,
              isClient: true,
              inlinePreview: true,
              onReply: () => replyOpened = true,
              title: 'Motorista',
            ),
          ),
        ),
      );
      await tester.pump();
      await tester.pump(const Duration(seconds: 1));
      expect(
        find.byKey(const ValueKey('ride-chat-inline-open-button')),
        findsOneWidget,
      );
      expect(find.text('Conversa com motorista'), findsOneWidget);
      expect(find.text('Responder'), findsNothing);
      await tester.tap(
        find.byKey(const ValueKey('ride-chat-inline-open-button')),
      );
      expect(replyOpened, isTrue);
      replyOpened = false;

      messages.add({
        'id': 'driver-audio-1',
        'kind': 'AUDIO',
        'mediaId': 'audio-1',
        'body': 'Estou chegando ao local.',
        'createdAt': DateTime.now().toIso8601String(),
        'mine': false,
      });
      await tester.pump(const Duration(seconds: 15));
      await tester.pumpAndSettle();

      expect(
        find.byKey(const ValueKey('ride-chat-inline-driver-message')),
        findsOneWidget,
      );
      expect(
        find.text('Transcrição: Estou chegando ao local.'),
        findsOneWidget,
      );
      expect(find.byKey(const ValueKey('ride-chat-composer')), findsNothing);
      expect(find.byTooltip('Gravar mensagem de voz'), findsNothing);
      expect(find.byIcon(Icons.play_arrow_rounded), findsOneWidget);
      final card = tester.widget<Container>(
        find.byKey(const ValueKey('ride-chat-inline-driver-message')),
      );
      final decoration = card.decoration! as BoxDecoration;
      expect(decoration.border, isNull);
      expect(
        tester
            .getSize(find.byKey(const ValueKey('chat-audio-message-bubble')))
            .width,
        closeTo(
          tester
              .getSize(
                find.byKey(const ValueKey('ride-chat-inline-driver-message')),
              )
              .width,
          1,
        ),
      );

      messages.add({
        'id': 'driver-text-1',
        'kind': 'TEXT',
        'body': 'O motorista está aguardando.',
        'createdAt': DateTime.now().toIso8601String(),
        'mine': false,
      });
      await tester.pump(const Duration(seconds: 15));
      await tester.pumpAndSettle();

      final inlineCardWidth = tester
          .getSize(
            find.byKey(const ValueKey('ride-chat-inline-driver-message')),
          )
          .width;
      expect(find.text('O motorista está aguardando.'), findsOneWidget);
      expect(
        tester
            .getSize(
              find.byKey(const ValueKey('ride-chat-bubble-driver-text-1')),
            )
            .width,
        closeTo(inlineCardWidth, 1),
      );

      final responder = tester.widget<FilledButton>(
        find.byKey(const ValueKey('ride-chat-inline-reply-button')),
      );
      final buttonColors = responder.style!.backgroundColor!;
      expect(buttonColors.resolve({}), AppAppearance.primary);
      expect(responder.style!.foregroundColor!.resolve({}), Colors.white);
      await tester.tap(
        find.byKey(const ValueKey('ride-chat-inline-reply-button')),
      );
      expect(replyOpened, isTrue);
      expect(
        find.byKey(const ValueKey('ride-chat-inline-driver-message')),
        findsOneWidget,
      );
    },
  );

  testWidgets(
    'compact inline ride chat expands for incoming messages and opens to reply',
    (tester) async {
      tester.view.physicalSize = const Size(400, 800);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);

      final serviceId = '55555555-5555-4555-8555-555555555555';
      final messages = <Map<String, dynamic>>[];
      var replyOpened = false;
      final api = ProviderApi(
        token: () => null,
        client: MockClient((request) async {
          if (request.url.path.endsWith('/messages') &&
              request.method == 'GET') {
            return http.Response(
              jsonEncode({
                'presence': {'isOnline': false, 'isTyping': false},
                'messages': messages,
              }),
              200,
              headers: {'content-type': 'application/json'},
            );
          }
          if (request.url.path.endsWith('/chat/presence')) {
            return http.Response(
              jsonEncode({'ok': true}),
              200,
              headers: {'content-type': 'application/json'},
            );
          }
          fail('Unexpected ride chat API path: ${request.url.path}');
        }),
      );
      addTearDown(api.dispose);

      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: ConversationScreen(
              api: api,
              messagePath: '/services/$serviceId/chat/messages',
              mediaPath: '/services/$serviceId/chat/media',
              rideServiceId: serviceId,
              isClient: true,
              inlinePreview: true,
              compactInlinePreview: true,
              onReply: () => replyOpened = true,
              title: 'Motorista',
            ),
          ),
        ),
      );
      await tester.pump();
      await tester.pump(const Duration(seconds: 1));

      final preview = find.byKey(
        const ValueKey('ride-chat-inline-compact-preview'),
      );
      expect(preview, findsNothing);

      messages.add({
        'id': 'passenger-message-1',
        'kind': 'TEXT',
        'body': 'Estou aguardando na entrada.',
        'createdAt': DateTime.now().toIso8601String(),
        'mine': true,
      });
      await tester.pump(const Duration(seconds: 15));
      await tester.pumpAndSettle();
      expect(preview, findsNothing);

      messages.add({
        'id': 'driver-message-1',
        'kind': 'TEXT',
        'body':
            'Estou chegando ao local e vou parar em frente ao portão principal para aguardar você.',
        'createdAt': DateTime.now().toIso8601String(),
        'readAt': null,
        'mine': false,
      });
      await tester.pump(const Duration(seconds: 15));
      await tester.pumpAndSettle();

      expect(preview, findsOneWidget);
      expect(find.text('Mensagem do motorista'), findsOneWidget);
      final messageText = tester.widget<Text>(
        find.byKey(const ValueKey('ride-chat-inline-compact-message-text')),
      );
      expect(
        messageText.data,
        'Estou chegando ao local e vou parar em frente ao portão principal para aguardar você.',
      );
      expect(messageText.maxLines, 1);
      expect(messageText.overflow, TextOverflow.ellipsis);
      final previewRect = tester.getRect(preview);
      final messageTap = find.byKey(
        const ValueKey('ride-chat-inline-compact-message-tap'),
      );
      final messageRect = tester.getRect(messageTap);
      final responder = find.byKey(
        const ValueKey('ride-chat-inline-compact-reply-button'),
      );
      final responderRect = tester.getRect(responder);
      expect(responderRect.center.dy, closeTo(messageRect.center.dy, 0.01));
      expect(responderRect.right, closeTo(previewRect.right, 0.01));
      expect(responderRect.width, lessThan(previewRect.width / 2));

      await tester.tap(messageTap);
      expect(replyOpened, isTrue);
      replyOpened = false;

      messages.add({
        'id': 'driver-image-1',
        'kind': 'IMAGE',
        'mediaId': 'image-1',
        'body': '',
        'createdAt': DateTime.now().toIso8601String(),
        'mine': false,
      });
      await tester.pump(const Duration(seconds: 15));
      await tester.pumpAndSettle();
      expect(
        find.byKey(const ValueKey('ride-chat-bubble-driver-image-1')),
        findsNothing,
      );
      expect(
        find.byKey(const ValueKey('ride-chat-inline-compact-message-text')),
        findsOneWidget,
      );
      expect(find.text('Enviou uma foto'), findsOneWidget);

      messages.add({
        'id': 'driver-video-1',
        'kind': 'VIDEO',
        'mediaId': 'video-1',
        'body': '',
        'createdAt': DateTime.now().toIso8601String(),
        'mine': false,
      });
      await tester.pump(const Duration(seconds: 15));
      await tester.pumpAndSettle();
      expect(
        find.byKey(const ValueKey('ride-chat-bubble-driver-video-1')),
        findsNothing,
      );
      expect(find.text('Enviou um vídeo'), findsOneWidget);

      await tester.tap(responder);
      expect(replyOpened, isTrue);
    },
  );

  testWidgets(
    'inline ride chat previews passenger messages on the driver screen',
    (tester) async {
      final serviceId = '44444444-4444-4444-8444-444444444444';
      final messages = <Map<String, dynamic>>[];
      var replyOpened = false;
      final api = ProviderApi(
        token: () => null,
        client: MockClient((request) async {
          if (request.url.path.endsWith('/chat/moderation/terms') &&
              request.method == 'GET') {
            return http.Response(
              jsonEncode({'terms': <String>[]}),
              200,
              headers: {'content-type': 'application/json'},
            );
          }
          if (request.url.path.endsWith('/messages') &&
              request.method == 'GET') {
            return http.Response(
              jsonEncode({
                'presence': {'isOnline': true, 'isTyping': false},
                'messages': messages,
              }),
              200,
              headers: {'content-type': 'application/json'},
            );
          }
          if (request.url.path.endsWith('/chat/presence')) {
            return http.Response(
              jsonEncode({'ok': true}),
              200,
              headers: {'content-type': 'application/json'},
            );
          }
          fail('Unexpected ride chat API path: ${request.url.path}');
        }),
      );
      addTearDown(api.dispose);

      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: ConversationScreen(
              api: api,
              messagePath: '/services/$serviceId/chat/messages',
              mediaPath: '/services/$serviceId/chat/media',
              rideServiceId: serviceId,
              isClient: false,
              inlinePreview: true,
              onReply: () => replyOpened = true,
              title: 'Passageiro',
            ),
          ),
        ),
      );
      await tester.pump();
      await tester.pump(const Duration(seconds: 1));

      expect(find.text('Conversar com passageiro'), findsOneWidget);
      await tester.tap(
        find.byKey(const ValueKey('ride-chat-inline-open-button')),
      );
      expect(replyOpened, isTrue);
      replyOpened = false;

      messages.add({
        'id': 'passenger-message-1',
        'kind': 'TEXT',
        'body': 'Estou aguardando na entrada.',
        'createdAt': DateTime.now().toIso8601String(),
        'mine': false,
      });
      await tester.pump(const Duration(seconds: 15));
      await tester.pumpAndSettle();

      expect(find.text('Mensagem do passageiro'), findsOneWidget);
      expect(find.text('Estou aguardando na entrada.'), findsOneWidget);
      await tester.tap(
        find.byKey(const ValueKey('ride-chat-inline-reply-button')),
      );
      expect(replyOpened, isTrue);
    },
  );

  testWidgets('audio upload indicator shows progress and offers retry', (
    tester,
  ) async {
    var retried = false;
    await tester.pumpWidget(
      const MaterialApp(
        home: Scaffold(body: ChatAudioUploadIndicator(failed: false)),
      ),
    );

    expect(find.text('Enviando áudio…'), findsOneWidget);
    expect(find.byType(CircularProgressIndicator), findsOneWidget);

    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: ChatAudioUploadIndicator(
            failed: true,
            onRetry: () => retried = true,
          ),
        ),
      ),
    );

    expect(find.text('Falha ao enviar áudio'), findsOneWidget);
    await tester.tap(find.byTooltip('Tentar enviar áudio novamente'));
    expect(retried, isTrue);
  });

  testWidgets('ride chat uses the shared conversation styling', (tester) async {
    const serviceId = '33333333-3333-4333-8333-333333333333';
    SharedPreferences.setMockInitialValues({});
    final layoutClient = MockClient(
      (_) async => http.Response(
        jsonEncode({
          'key': 'client_ride_chat',
          'title': 'Chat da corrida',
          'version': 0,
          'source': 'none',
          'blocks': [],
        }),
        200,
        headers: {'content-type': 'application/json'},
      ),
    );
    final api = ProviderApi(
      token: () => null,
      client: MockClient((request) async {
        if (request.url.path.endsWith('/chat/moderation/terms')) {
          return http.Response(
            jsonEncode({'terms': <String>[]}),
            200,
            headers: {'content-type': 'application/json'},
          );
        }
        if (request.url.path.endsWith('/messages')) {
          return http.Response(
            jsonEncode({
              'presence': {'isOnline': true, 'isTyping': false},
              'messages': [
                {
                  'id': 'incoming',
                  'kind': 'TEXT',
                  'body': 'Estou chegando.',
                  'createdAt': DateTime.now().toIso8601String(),
                  'mine': false,
                },
                {
                  'id': 'outgoing',
                  'kind': 'TEXT',
                  'body': 'Obrigado!',
                  'createdAt': DateTime.now().toIso8601String(),
                  'readAt': DateTime.now().toIso8601String(),
                  'mine': true,
                },
                {
                  'id': 'outgoing-image',
                  'kind': 'IMAGE',
                  'body': 'Foto',
                  'createdAt': DateTime.now().toIso8601String(),
                  'mine': true,
                },
                {
                  'id': 'outgoing-video',
                  'kind': 'VIDEO',
                  'body': 'Vídeo',
                  'createdAt': DateTime.now().toIso8601String(),
                  'mine': true,
                },
                {
                  'id': 'outgoing-location',
                  'kind': 'LOCATION',
                  'latitude': -23.55,
                  'longitude': -46.63,
                  'createdAt': DateTime.now().toIso8601String(),
                  'mine': true,
                },
                {
                  'id': 'outgoing-audio',
                  'kind': 'AUDIO',
                  'mediaId': 'audio-1',
                  'createdAt': DateTime.now().toIso8601String(),
                  'mine': true,
                },
              ],
            }),
            200,
            headers: {'content-type': 'application/json'},
          );
        }
        if (request.url.path.endsWith('/chat/presence')) {
          return http.Response(
            jsonEncode({'ok': true}),
            200,
            headers: {'content-type': 'application/json'},
          );
        }
        fail('Unexpected ride chat API path: ${request.url.path}');
      }),
    );
    addTearDown(api.dispose);

    await tester.pumpWidget(
      MaterialApp(
        home: ConversationScreen(
          api: api,
          layoutClient: layoutClient,
          messagePath: '/services/$serviceId/chat/messages',
          mediaPath: '/services/$serviceId/chat/media',
          rideServiceId: serviceId,
          title: 'Motorista',
          avatarSeed: 'driver-1',
        ),
      ),
    );
    await tester.pump();
    await tester.pump(const Duration(seconds: 1));

    expect(find.byKey(const ValueKey('ride-chat-header')), findsOneWidget);
    expect(find.byKey(const ValueKey('ride-chat-composer')), findsOneWidget);
    expect(find.byTooltip('Tirar foto'), findsOneWidget);
    expect(find.byTooltip('Gravar mensagem de voz'), findsOneWidget);
    expect(find.byTooltip('Anexar foto, vídeo ou localização'), findsOneWidget);

    final outgoingBubble = tester.widget<Container>(
      find.byKey(const ValueKey('ride-chat-bubble-outgoing')),
    );
    final outgoingDecoration = outgoingBubble.decoration! as BoxDecoration;
    expect(outgoingDecoration.color, const Color(0xFFF0F0F0));
    expect(outgoingDecoration.gradient, isNull);
    expect(
      tester.widget<Icon>(find.byIcon(Icons.done_all)).color,
      const Color(0xFF0095F6),
    );

    for (final messageId in [
      'outgoing-image',
      'outgoing-video',
      'outgoing-location',
    ]) {
      final bubble = tester.widget<Container>(
        find.byKey(ValueKey('ride-chat-bubble-$messageId')),
      );
      final decoration = bubble.decoration! as BoxDecoration;
      expect(decoration.color, const Color(0xFFF0F0F0));
      expect(decoration.gradient, isNull);
    }

    final outgoingAudioBubble = tester.widget<Container>(
      find.byKey(const ValueKey('chat-audio-message-bubble')),
    );
    final outgoingAudioDecoration =
        outgoingAudioBubble.decoration! as BoxDecoration;
    expect(outgoingAudioDecoration.color, const Color(0xFFF0F0F0));
    expect(outgoingAudioDecoration.gradient, isNull);
    final audioDuration = tester.widget<Text>(find.text('0 segundos'));
    expect(audioDuration.style?.color, const Color(0xFF262626));
    final audioPlayButton = tester.widget<IconButton>(
      find
          .ancestor(
            of: find.byIcon(Icons.play_arrow_rounded),
            matching: find.byType(IconButton),
          )
          .first,
    );
    expect((audioPlayButton.icon as Icon).color, const Color(0xFF262626));

    final incomingBubble = tester.widget<Container>(
      find.byKey(const ValueKey('ride-chat-bubble-incoming')),
    );
    final incomingDecoration = incomingBubble.decoration! as BoxDecoration;
    expect(incomingDecoration.color, const Color(0xFFF0F0F0));
    expect(tester.takeException(), isNull);
  });

  testWidgets('recorded audio draft shows playback, delete, and send actions', (
    tester,
  ) async {
    var deleted = false;
    var sent = false;

    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: Center(
            child: SizedBox(
              width: 380,
              child: ChatAudioDraftPreview(
                playerStateStream: const Stream.empty(),
                positionStream: const Stream.empty(),
                durationStream: const Stream.empty(),
                onTogglePlayback: () {},
                onSeek: (_) {},
                duration: const Duration(seconds: 13),
                onDelete: () => deleted = true,
                onSend: () => sent = true,
              ),
            ),
          ),
        ),
      ),
    );

    expect(find.text('13 segundos'), findsOneWidget);
    expect(find.byTooltip('Reproduzir áudio gravado'), findsOneWidget);

    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: Center(
            child: SizedBox(
              width: 380,
              child: ChatAudioDraftPreview(
                playerStateStream: Stream.value(
                  PlayerState(true, ProcessingState.ready),
                ).asBroadcastStream(),
                positionStream: Stream.value(const Duration(seconds: 3)),
                durationStream: Stream.value(const Duration(seconds: 13)),
                onTogglePlayback: () {},
                onSeek: (_) {},
                duration: const Duration(seconds: 13),
                onDelete: () => deleted = true,
                onSend: () => sent = true,
              ),
            ),
          ),
        ),
      ),
    );

    await tester.pump();
    expect(find.text('3 segundos'), findsOneWidget);
    expect(find.byTooltip('Pausar áudio gravado'), findsOneWidget);
    await tester.tap(find.byTooltip('Excluir áudio gravado'));
    await tester.tap(find.byTooltip('Enviar áudio'));
    expect(deleted, isTrue);
    expect(sent, isTrue);
  });

  testWidgets('embedded ride chat automatically focuses the composer', (
    tester,
  ) async {
    const serviceId = '33333333-3333-4333-8333-333333333333';
    final layoutClient = MockClient(
      (_) async => http.Response(
        jsonEncode({
          'key': 'provider_ride_chat',
          'title': 'Chat da corrida',
          'version': 0,
          'source': 'none',
          'blocks': [],
        }),
        200,
        headers: {'content-type': 'application/json'},
      ),
    );
    final arrivalMessage = {
      'id': 'arrival-message',
      'body': 'O motorista já está lhe aguardando.',
      'kind': 'TEXT',
      'automatedEvent': 'DRIVER_ARRIVED:arrival-123',
      'senderName': 'Motorista',
      'senderUserId': 'driver-1',
      'createdAt': DateTime.now().toIso8601String(),
      'mine': false,
    };
    final api = ProviderApi(
      token: () => null,
      client: MockClient((request) async {
        if (request.url.path.endsWith('/chat/moderation/terms')) {
          return http.Response(
            jsonEncode({'terms': <String>[]}),
            200,
            headers: {'content-type': 'application/json'},
          );
        }
        if (request.url.path.endsWith('/services/$serviceId/chat/messages')) {
          return http.Response(
            jsonEncode({
              'presence': {
                'isOnline': true,
                'isTyping': false,
                'lastSeenAt': null,
              },
              'messages': [arrivalMessage],
            }),
            200,
            headers: {'content-type': 'application/json'},
          );
        }
        if (request.url.path.endsWith('/services/$serviceId/chat/presence')) {
          return http.Response(
            jsonEncode({'online': true}),
            200,
            headers: {'content-type': 'application/json'},
          );
        }
        fail('Unexpected chat API path: ${request.url.path}');
      }),
    );
    final controller = TextEditingController(text: 'rascunho');
    final focusNode = FocusNode();
    var closeRequested = false;
    addTearDown(api.dispose);
    addTearDown(controller.dispose);
    addTearDown(focusNode.dispose);

    await tester.pumpWidget(
      MaterialApp(
        home: ConversationScreen(
          api: api,
          layoutClient: layoutClient,
          messagePath: '/services/$serviceId/chat/messages',
          mediaPath: '/services/$serviceId/chat/media',
          rideServiceId: serviceId,
          title: 'Motorista',
          embedded: true,
          onClose: () => closeRequested = true,
          textController: controller,
          focusNode: focusNode,
        ),
      ),
    );
    await tester.pumpAndSettle();

    expect(focusNode.hasFocus, isTrue);
    expect(controller.selection, const TextSelection.collapsed(offset: 8));
    expect(find.text('O motorista já está lhe aguardando.'), findsOneWidget);
    expect(find.text('Já estou indo'), findsNothing);
    expect(find.text('Ok, espere só um pouco'), findsNothing);
    expect(
      find.text('Mensagem enviada automaticamente pelo app'),
      findsOneWidget,
    );
    expect(
      tester.widget<TextField>(find.byType(TextField)).cursorColor,
      ConversationAppearance.primary,
    );
    await tester.tap(find.byTooltip('Anexar foto, vídeo ou localização'));
    await tester.pumpAndSettle();
    expect(
      find.byKey(const ValueKey('ride-chat-attachments-card')),
      findsOneWidget,
    );
    expect(find.byType(BottomSheet), findsNothing);
    expect(find.text('Tirar foto'), findsOneWidget);
    expect(find.text('Foto ou vídeo'), findsOneWidget);
    expect(find.text('Documento'), findsOneWidget);
    expect(find.text('Compartilhar localização'), findsOneWidget);
    expect(find.text('Foto da galeria'), findsNothing);
    expect(find.text('Vídeo da galeria'), findsNothing);
    expect(find.text('Arquivo de áudio ou vídeo'), findsNothing);
    await tester.tap(find.byTooltip('Fechar opções de anexo'));
    await tester.pumpAndSettle();
    expect(
      find.byKey(const ValueKey('ride-chat-attachments-card')),
      findsNothing,
    );

    expect(find.byTooltip('Sair do chat'), findsOneWidget);
    await tester.tap(find.byTooltip('Sair do chat'));
    expect(closeRequested, isTrue);
  });

  testWidgets(
    'shows arrival quick replies to the passenger and sends the selected reply',
    (tester) async {
      const serviceId = '33333333-3333-4333-8333-333333333333';
      final sentMessages = <Map<String, dynamic>>[];
      final messages = <Map<String, dynamic>>[
        {
          'id': 'arrival-message',
          'body': 'O motorista já está lhe aguardando.',
          'kind': 'TEXT',
          'automatedEvent': 'DRIVER_ARRIVED:arrival-123',
          'senderName': 'Motorista',
          'senderUserId': 'driver-1',
          'createdAt': DateTime.now().toIso8601String(),
          'mine': false,
        },
      ];
      final api = ProviderApi(
        token: () => null,
        client: MockClient((request) async {
          if (request.method == 'GET' &&
              request.url.path.endsWith('/services/$serviceId/chat/messages')) {
            return http.Response(
              jsonEncode({
                'presence': {
                  'isOnline': true,
                  'isTyping': false,
                  'lastSeenAt': null,
                },
                'messages': messages,
              }),
              200,
              headers: {'content-type': 'application/json'},
            );
          }
          if (request.method == 'POST' &&
              request.url.path.endsWith('/services/$serviceId/chat/messages')) {
            final body = jsonDecode(request.body) as Map<String, dynamic>;
            sentMessages.add(body);
            return http.Response(
              jsonEncode({'id': 'passenger-reply'}),
              201,
              headers: {'content-type': 'application/json'},
            );
          }
          fail('Unexpected chat API path: ${request.url.path}');
        }),
      );
      addTearDown(api.dispose);

      await tester.pumpWidget(
        MaterialApp(
          theme: ConversationAppearance.apply(AppAppearance.buildTheme()),
          home: ConversationScreen(
            api: api,
            messagePath: '/services/$serviceId/chat/messages',
            rideServiceId: serviceId,
            title: 'Motorista',
            isClient: true,
            inlinePreview: true,
            compactInlinePreview: true,
            showPresence: false,
            refreshInterval: const Duration(hours: 1),
          ),
        ),
      );
      await tester.pumpAndSettle();

      expect(find.text('Já estou indo'), findsOneWidget);
      expect(find.text('Ok, espere só um pouco'), findsOneWidget);

      await tester.tap(
        find.byKey(const ValueKey('ride-chat-arrival-reply-going')),
      );
      await tester.pumpAndSettle();

      expect(sentMessages.single, {'kind': 'TEXT', 'body': 'Já estou indo'});
      expect(
        find.byKey(const ValueKey('ride-chat-arrival-quick-replies')),
        findsNothing,
      );
      expect(
        find.byKey(const ValueKey('ride-chat-inline-compact-preview')),
        findsNothing,
      );
    },
  );

  testWidgets('hides arrival prompt after the passenger boards', (
    tester,
  ) async {
    const serviceId = '33333333-3333-4333-8333-333333333333';
    final api = ProviderApi(
      token: () => null,
      client: MockClient((request) async {
        if (request.method == 'GET' &&
            request.url.path.endsWith('/services/$serviceId/chat/messages')) {
          return http.Response(
            jsonEncode({
              'presence': {
                'isOnline': true,
                'isTyping': false,
                'lastSeenAt': null,
              },
              'messages': [
                {
                  'id': 'arrival-message',
                  'body': 'O motorista já está lhe aguardando.',
                  'kind': 'TEXT',
                  'automatedEvent': 'DRIVER_ARRIVED:arrival-123',
                  'senderName': 'Motorista',
                  'senderUserId': 'driver-1',
                  'createdAt': DateTime.now().toIso8601String(),
                  'mine': false,
                },
              ],
            }),
            200,
            headers: {'content-type': 'application/json'},
          );
        }
        fail('Unexpected chat API path: ${request.url.path}');
      }),
    );
    addTearDown(api.dispose);

    await tester.pumpWidget(
      MaterialApp(
        home: ConversationScreen(
          api: api,
          messagePath: '/services/$serviceId/chat/messages',
          title: 'Motorista',
          isClient: true,
          isRideInProgress: true,
          inlinePreview: true,
          compactInlinePreview: true,
          showPresence: false,
          refreshInterval: const Duration(hours: 1),
        ),
      ),
    );
    await tester.pumpAndSettle();

    expect(
      find.byKey(const ValueKey('ride-chat-inline-compact-preview')),
      findsNothing,
    );
    expect(find.text('Já estou indo'), findsNothing);
    expect(find.text('Ok, espere só um pouco'), findsNothing);
  });

  test(
    'conversation avatar URI hashes stable identifiers without exposing them',
    () {
      final uri = conversationAvatarUri('driver-private-id');

      expect(uri, isNotNull);
      expect(uri!.host, 'api.dicebear.com');
      expect(uri.path, '/10.x/notionists/png');
      expect(uri.queryParameters['size'], '128');
      expect(uri.queryParameters['seed'], isNot('driver-private-id'));
      expect(conversationAvatarUri('driver-private-id'), uri);
      expect(conversationAvatarUri('another-driver'), isNot(uri));
      expect(conversationAvatarUri(null), isNull);
      expect(conversationAvatarUri(' '), isNull);
    },
  );

  testWidgets(
    'conversation avatar keeps backend photo ahead of generated image',
    (tester) async {
      await tester.pumpWidget(
        const MaterialApp(
          home: Scaffold(
            body: ConversationAvatar(
              url: 'https://images.example.test/driver.png',
              seed: 'driver-1',
            ),
          ),
        ),
      );

      final avatarImage = tester.widget<Image>(find.byType(Image));
      expect(avatarImage.image, isA<CachedNetworkImageProvider>());
      expect(
        (avatarImage.image as CachedNetworkImageProvider).url,
        'https://images.example.test/driver.png',
      );
    },
  );

  testWidgets(
    'conversation avatar falls back locally when image loading fails',
    (tester) async {
      await tester.pumpWidget(
        const MaterialApp(
          home: Scaffold(
            body: ConversationAvatar(url: 'not-a-valid-url', seed: 'driver-1'),
          ),
        ),
      );
      await tester.pumpAndSettle();

      expect(find.byIcon(Icons.person_outline_rounded), findsOneWidget);
    },
  );
}

class _EmptyConversationDataSource implements ConversationDataSource {
  @override
  Future<ConversationSnapshot> load() async =>
      const ConversationSnapshot(canSend: true, messages: []);

  @override
  Future<ConversationMessage> sendText(String body) async =>
      ConversationMessage(
        id: 'sent-message',
        body: body,
        createdAt: DateTime.now(),
        mine: true,
      );
}
