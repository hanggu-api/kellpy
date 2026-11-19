import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:just_audio/just_audio.dart';
import 'package:provider/provider.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'package:flowai/providers/auth_provider.dart';
import 'package:flowai/screens/shared/driver_network_screen.dart';
import 'package:flowai/screens/shared/driver_social_chat_page.dart';
import 'package:flowai/screens/shared/driver_social_screens.dart';
import 'package:flowai/services/provider_api.dart';
import 'package:flowai/theme/app_appearance.dart';

void main() {
  test('driver social layout values come from the appearance tokens', () {
    final theme = DriverSocialAppearance.apply(AppAppearance.buildTheme());

    expect(
      DriverSocialAppearance.pagePadding,
      const EdgeInsets.fromLTRB(2, 10, 2, 10),
    );
    expect(
      DriverSocialAppearance.profileHeaderPadding,
      const EdgeInsets.all(20),
    );
    expect(DriverSocialAppearance.profileHeaderRadius, 14);
    expect(DriverSocialAppearance.quickLinkIconSize, 23);
    expect(DriverSocialAppearance.primary, AppAppearance.primary);
    expect(theme.scaffoldBackgroundColor, AppAppearance.background);
    expect(theme.cardTheme.color, AppAppearance.surface);
    expect(
      theme.filledButtonTheme.style!.backgroundColor!.resolve({}),
      AppAppearance.primary,
    );
    expect(
      theme.filledButtonTheme.style!.foregroundColor!.resolve({}),
      AppAppearance.freshBuyerOnBrand,
    );
    expect(theme.navigationBarTheme.backgroundColor, AppAppearance.surface);
  });

  testWidgets('driver chat sends text in an immersive conversation page', (
    tester,
  ) async {
    final threadId = '33333333-3333-4333-8333-333333333333';
    final messages = <Map<String, dynamic>>[];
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
        if (request.url.path.endsWith('/messages') && request.method == 'GET') {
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
        if (request.url.path.endsWith('/driver-network/presence')) {
          return http.Response(
            jsonEncode({'online': true}),
            200,
            headers: {'content-type': 'application/json'},
          );
        }
        if (request.url.path.endsWith('/messages') &&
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
        theme: DriverSocialAppearance.apply(AppAppearance.buildTheme()),
        home: DriverSocialChatPage(
          api: api,
          messagePath: '/driver-network/conversations/$threadId/messages',
          title: 'Motorista parceiro',
          counterpartId: 'driver-2',
        ),
      ),
    );
    await tester.pumpAndSettle();

    expect(find.text('Motorista parceiro'), findsOneWidget);
    expect(find.text('online'), findsOneWidget);
    expect(find.byType(AlertDialog), findsNothing);

    await tester.enterText(find.byType(TextField), 'Boa viagem!');
    await tester.pump();
    final sendButton = tester.widget<IconButton>(
      find.byKey(const ValueKey('ride-chat-send-message-button')),
    );
    expect(
      sendButton.style?.backgroundColor?.resolve({}),
      AppAppearance.primary,
    );
    expect(
      tester
          .widget<Icon>(
            find.descendant(
              of: find.byKey(const ValueKey('ride-chat-send-message-button')),
              matching: find.byIcon(Icons.send_rounded),
            ),
          )
          .color,
      Colors.white,
    );
    await tester.tap(find.byTooltip('Enviar mensagem'));
    await tester.pumpAndSettle();

    expect(messages, hasLength(1));
    expect(messages.single['body'], 'Boa viagem!');
    expect(find.text('Boa viagem!'), findsOneWidget);

    final outgoingBubble = tester.widget<Container>(
      find
          .ancestor(
            of: find.text('Boa viagem!'),
            matching: find.byType(Container),
          )
          .first,
    );
    final outgoingDecoration = outgoingBubble.decoration! as BoxDecoration;
    expect(outgoingDecoration.color, Colors.white);
    expect(outgoingDecoration.border, isA<Border>());
    expect((outgoingDecoration.border! as Border).top.color, Colors.black);
    final sentIcon = tester.widget<Icon>(find.byIcon(Icons.check));
    expect(sentIcon.color, DriverSocialAppearance.secondary);

    messages.single['readAt'] = DateTime.now().toIso8601String();
    await tester.pump(const Duration(seconds: 15));
    await tester.pumpAndSettle();

    final readIcon = tester.widget<Icon>(find.byIcon(Icons.done_all));
    expect(readIcon.color, DriverSocialAppearance.secondary);
  });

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
            body: DriverSocialChatPage(
              api: api,
              messagePath: '/services/$serviceId/chat/messages',
              mediaPath: '/services/$serviceId/chat/media',
              rideServiceId: serviceId,
              useRideChatLayout: true,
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
        find.byKey(const ValueKey('ride-chat-inline-driver-message')),
        findsOneWidget,
      );
      expect(find.text('Responder'), findsOneWidget);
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
      expect(
        find.byKey(const ValueKey('ride-chat-instagram-composer')),
        findsNothing,
      );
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

  testWidgets('passenger ride chat uses the Instagram conversation styling', (
    tester,
  ) async {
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
        home: DriverSocialChatPage(
          api: api,
          layoutClient: layoutClient,
          messagePath: '/services/$serviceId/chat/messages',
          mediaPath: '/services/$serviceId/chat/media',
          rideServiceId: serviceId,
          useRideChatLayout: true,
          title: 'Motorista',
          avatarSeed: 'driver-1',
        ),
      ),
    );
    await tester.pump();
    await tester.pump(const Duration(seconds: 1));

    expect(
      find.byKey(const ValueKey('ride-chat-instagram-header')),
      findsOneWidget,
    );
    expect(
      find.byKey(const ValueKey('ride-chat-instagram-composer')),
      findsOneWidget,
    );
    expect(find.byTooltip('Tirar foto'), findsOneWidget);
    expect(find.byTooltip('Gravar mensagem de voz'), findsOneWidget);
    expect(find.byTooltip('Anexar foto, vídeo ou localização'), findsOneWidget);

    final outgoingBubble = tester.widget<Container>(
      find.byKey(const ValueKey('ride-chat-instagram-bubble-outgoing')),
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
        find.byKey(ValueKey('ride-chat-instagram-bubble-$messageId')),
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
      find.byKey(const ValueKey('ride-chat-instagram-bubble-incoming')),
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

  testWidgets('chat audio messages do not show a share action', (tester) async {
    const threadId = '33333333-3333-4333-8333-333333333333';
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
                  'id': 'audio-message-1',
                  'kind': 'AUDIO',
                  'mediaId': 'audio-1',
                  'createdAt': DateTime.now().toIso8601String(),
                  'mine': false,
                },
              ],
            }),
            200,
            headers: {'content-type': 'application/json'},
          );
        }
        if (request.url.path.endsWith('/driver-network/presence')) {
          return http.Response(
            jsonEncode({'online': true}),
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
        home: DriverSocialChatPage(
          api: api,
          messagePath: '/driver-network/conversations/$threadId/messages',
          title: 'Passageiro',
          counterpartId: 'passenger-1',
        ),
      ),
    );
    await tester.pumpAndSettle();

    expect(find.byTooltip('Reproduzir áudio'), findsOneWidget);
    expect(find.byTooltip('Compartilhar arquivo'), findsNothing);
    expect(
      tester
          .getSize(find.byKey(const ValueKey('chat-audio-player-control')))
          .height,
      48,
    );
    expect(
      tester
          .getSize(find.byKey(const ValueKey('chat-audio-message-bubble')))
          .height,
      lessThanOrEqualTo(68),
    );
  });

  testWidgets('embedded ride chat automatically focuses the composer', (
    tester,
  ) async {
    const serviceId = '33333333-3333-4333-8333-333333333333';
    final arrivalMessage = {
      'id': 'arrival-message',
      'body': 'O motorista já está lhe aguardando.',
      'kind': 'TEXT',
      'automatedEvent': 'DRIVER_ARRIVED',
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
        home: DriverSocialChatPage(
          api: api,
          messagePath: '/services/$serviceId/chat/messages',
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
    expect(
      find.text('Mensagem enviada automaticamente pelo app'),
      findsOneWidget,
    );
    expect(
      tester.widget<TextField>(find.byType(TextField)).cursorColor,
      DriverSocialAppearance.primary,
    );
    await tester.tap(find.byTooltip('Anexar foto, vídeo ou localização'));
    await tester.pumpAndSettle();
    expect(find.text('Tirar foto'), findsOneWidget);
    expect(find.text('Foto ou vídeo'), findsOneWidget);
    expect(find.text('Compartilhar localização'), findsOneWidget);
    expect(find.text('Foto da galeria'), findsNothing);
    expect(find.text('Vídeo da galeria'), findsNothing);
    expect(find.text('Arquivo de áudio ou vídeo'), findsNothing);
    await tester.drag(find.byType(BottomSheet), const Offset(0, 600));
    await tester.pumpAndSettle();

    expect(find.byTooltip('Sair do chat'), findsOneWidget);
    await tester.tap(find.byTooltip('Sair do chat'));
    expect(closeRequested, isTrue);
  });

  test('social avatar URI hashes stable identifiers without exposing them', () {
    final uri = driverSocialAvatarUri('driver-private-id');

    expect(uri, isNotNull);
    expect(uri!.host, 'api.dicebear.com');
    expect(uri.path, '/10.x/notionists/png');
    expect(uri.queryParameters['size'], '128');
    expect(uri.queryParameters['seed'], isNot('driver-private-id'));
    expect(driverSocialAvatarUri('driver-private-id'), uri);
    expect(driverSocialAvatarUri('another-driver'), isNot(uri));
    expect(driverSocialAvatarUri(null), isNull);
    expect(driverSocialAvatarUri(' '), isNull);
  });

  testWidgets('social avatar keeps backend photo ahead of generated image', (
    tester,
  ) async {
    await tester.pumpWidget(
      const MaterialApp(
        home: Scaffold(
          body: DriverSocialAvatar(
            url: 'https://images.example.test/driver.png',
            seed: 'driver-1',
          ),
        ),
      ),
    );

    final avatarImage = tester.widget<Image>(find.byType(Image));
    expect(avatarImage.image, isA<NetworkImage>());
    expect(
      (avatarImage.image as NetworkImage).url,
      'https://images.example.test/driver.png',
    );
  });

  testWidgets('social avatar falls back locally when image loading fails', (
    tester,
  ) async {
    await tester.pumpWidget(
      const MaterialApp(
        home: Scaffold(
          body: DriverSocialAvatar(url: 'not-a-valid-url', seed: 'driver-1'),
        ),
      ),
    );
    await tester.pumpAndSettle();

    expect(find.byIcon(Icons.person_outline_rounded), findsOneWidget);
  });

  testWidgets('driver network opens own profile and preserves four sections', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(800, 1400);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);

    final api = ProviderApi(
      token: () => 'test-token',
      client: MockClient((request) async {
        final path = request.url.path;
        if (path.endsWith('/driver-network/connections')) {
          return http.Response(
            jsonEncode({
              'connections': [
                {
                  'id': 'connection-1',
                  'counterpart': {'id': 'driver-2', 'name': 'Conectado'},
                },
              ],
              'incoming': [],
              'outgoing': [],
            }),
            200,
            headers: {'content-type': 'application/json'},
          );
        }
        if (path.endsWith('/driver-network/conversations')) {
          return http.Response(
            jsonEncode({
              'conversations': [
                {'id': 'conversation-1'},
              ],
            }),
            200,
            headers: {'content-type': 'application/json'},
          );
        }
        if (path.endsWith('/driver-network/referral/dashboard')) {
          return http.Response(
            jsonEncode({'link': '', 'clicks': 0, 'signups': 0}),
            200,
            headers: {'content-type': 'application/json'},
          );
        }
        if (path.endsWith('/driver-network/profile')) {
          return http.Response(
            jsonEncode({
              'id': 'driver-1',
              'name': 'Meu perfil de motorista',
              'passengerFavoriteCount': 6,
            }),
            200,
            headers: {'content-type': 'application/json'},
          );
        }
        if (path.endsWith('/providers/earnings')) {
          return http.Response(
            jsonEncode({'completedTrips': 12}),
            200,
            headers: {'content-type': 'application/json'},
          );
        }
        if (path.endsWith('/driver-network/groups')) {
          return http.Response(
            jsonEncode({'groups': []}),
            200,
            headers: {'content-type': 'application/json'},
          );
        }
        fail('Unexpected social API path: ${request.url.path}');
      }),
    );
    addTearDown(api.dispose);

    final router = GoRouter(
      initialLocation: '/provider/network',
      routes: [
        GoRoute(
          path: '/provider/network',
          builder: (_, _) => DriverNetworkScreen(isProvider: true, api: api),
        ),
        GoRoute(
          path: '/provider/activity',
          builder: (_, _) =>
              const Scaffold(body: Text('Histórico de corridas')),
        ),
      ],
    );
    addTearDown(router.dispose);

    await tester.pumpWidget(
      ChangeNotifierProvider(
        create: (_) => AuthProvider(),
        child: MaterialApp.router(
          theme: AppAppearance.buildTheme(),
          routerConfig: router,
        ),
      ),
    );
    await tester.pumpAndSettle();

    expect(find.text('Meu perfil de motorista'), findsOneWidget);
    expect(find.text('Passageiros que favoritaram'), findsNothing);
    expect(find.text('6'), findsOneWidget);
    expect(
      find.descendant(
        of: find.byKey(const ValueKey('driver-profile-connections-count')),
        matching: find.text('1'),
      ),
      findsOneWidget,
    );
    expect(
      find.descendant(
        of: find.byKey(const ValueKey('driver-profile-chat-count')),
        matching: find.text('1'),
      ),
      findsOneWidget,
    );
    expect(
      find.descendant(
        of: find.byKey(const ValueKey('driver-profile-rides-count')),
        matching: find.text('12'),
      ),
      findsOneWidget,
    );
    for (final countKey in [
      const ValueKey('driver-profile-connections-count'),
      const ValueKey('driver-profile-chat-count'),
      const ValueKey('driver-profile-rides-count'),
    ]) {
      final row = tester.getRect(find.byKey(countKey));
      final icon = tester.getRect(
        find.descendant(of: find.byKey(countKey), matching: find.byType(Icon)),
      );
      final count = tester.getRect(
        find.descendant(of: find.byKey(countKey), matching: find.byType(Text)),
      );
      expect(icon.center.dy, closeTo(count.center.dy, 0.1));
      expect(icon.right, lessThan(count.left));
      expect(row.width, greaterThan(0));
    }

    await tester.tap(find.byKey(const ValueKey('driver-profile-connections')));
    await tester.pumpAndSettle();
    expect(find.text('Conectado'), findsOneWidget);

    await tester.tap(find.byTooltip('Meu perfil'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Chat'));
    await tester.pumpAndSettle();
    expect(find.text('Diretas (1)'), findsOneWidget);

    await tester.tap(find.byTooltip('Meu perfil'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Corridas feitas'));
    await tester.pumpAndSettle();
    expect(find.text('Histórico de corridas'), findsOneWidget);
  });

  testWidgets('feed shows real connections and keeps profile navigation', (
    tester,
  ) async {
    var viewedConnections = false;
    String? openedProfileId;
    final api = ProviderApi(
      token: () => 'test-token',
      client: MockClient((request) async {
        expect(request.url.path, endsWith('/driver-network/feed'));
        return http.Response(
          jsonEncode({
            'posts': [
              {
                'id': 'post-1',
                'author': {'id': 'author-1', 'name': 'Motorista autor'},
                'text': 'Dica de estrada',
                'createdAt': '2026-10-28T12:00:00.000Z',
                'likeCount': 3,
                'commentCount': 1,
                'photos': [],
              },
            ],
          }),
          200,
          headers: {'content-type': 'application/json'},
        );
      }),
    );
    addTearDown(api.dispose);

    await tester.pumpWidget(
      MaterialApp(
        theme: AppAppearance.buildTheme(),
        home: Scaffold(
          body: DriverSocialFeedTab(
            api: api,
            profile: {'id': 'me', 'name': 'Meu perfil'},
            connections: [
              {
                'counterpart': {
                  'id': 'connected-1',
                  'name': 'Motorista conectado',
                },
              },
            ],
            onViewConnections: () => viewedConnections = true,
            onOpenProfile: (profile) {
              openedProfileId = profile['id']?.toString();
            },
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();

    expect(find.text('Motoristas conectados'), findsOneWidget);
    expect(find.text('Motorista conectado'), findsOneWidget);
    expect(find.text('Dica de estrada'), findsOneWidget);

    await tester.tap(find.text('Ver todos'));
    expect(viewedConnections, isTrue);

    await tester.tap(find.text('Motorista conectado'));
    expect(openedProfileId, 'connected-1');
  });

  testWidgets('messages switch between direct and group conversations', (
    tester,
  ) async {
    final api = ProviderApi(
      token: () => 'test-token',
      client: MockClient((request) async {
        expect(request.url.path, endsWith('/driver-network/groups'));
        return http.Response(
          jsonEncode({
            'groups': [
              {
                'id': 'group-1',
                'name': 'Rotas e dicas',
                'isMember': true,
                'memberCount': 8,
              },
            ],
          }),
          200,
          headers: {'content-type': 'application/json'},
        );
      }),
    );
    addTearDown(api.dispose);

    await tester.pumpWidget(
      MaterialApp(
        theme: AppAppearance.buildTheme(),
        home: Scaffold(
          body: DriverSocialInboxTab(
            api: api,
            conversations: [
              {
                'counterpart': {'name': 'Motorista conectado'},
                'lastMessage': {'body': 'Vamos conversar'},
              },
            ],
            onRefresh: () async {},
            onOpenDirect: (_) {},
            onOpenGroup: (_) {},
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();

    expect(find.text('Motorista conectado'), findsOneWidget);
    await tester.tap(find.text('Grupos (1)'));
    await tester.pumpAndSettle();
    expect(find.text('Rotas e dicas'), findsOneWidget);
  });

  testWidgets('own network profile opens connections, chat, and ride history', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(390, 844);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);

    var connectionsOpened = false;
    var messagesOpened = false;
    var historyOpened = false;
    await tester.pumpWidget(
      MaterialApp(
        theme: AppAppearance.buildTheme(),
        home: DriverSocialProfilePage(
          profile: {'name': 'Motorista da rede', 'passengerFavoriteCount': 9},
          connectionsCount: 4,
          conversationsCount: 3,
          onOpenConnections: () => connectionsOpened = true,
          onOpenMessages: () => messagesOpened = true,
          onOpenRideHistory: () => historyOpened = true,
        ),
      ),
    );

    expect(find.text('Motorista da rede'), findsOneWidget);
    expect(find.text('Passageiros que favoritaram'), findsNothing);
    expect(find.text('9'), findsOneWidget);
    expect(find.byIcon(Icons.star_rounded), findsOneWidget);
    expect(find.byIcon(Icons.favorite_border_rounded), findsOneWidget);
    expect(find.text('Acessos rápidos'), findsNothing);

    final menuItemRects = [
      tester.getRect(find.byKey(const ValueKey('driver-profile-connections'))),
      tester.getRect(find.byKey(const ValueKey('driver-profile-chat'))),
      tester.getRect(find.byKey(const ValueKey('driver-profile-rides'))),
    ];
    expect(menuItemRects[0].center.dx, lessThan(menuItemRects[1].center.dx));
    expect(menuItemRects[1].center.dx, lessThan(menuItemRects[2].center.dx));
    expect(menuItemRects[0].center.dy, closeTo(menuItemRects[1].center.dy, 1));
    expect(menuItemRects[1].center.dy, closeTo(menuItemRects[2].center.dy, 1));
    final headerRect = tester.getRect(
      find.byKey(const ValueKey('driver-profile-header')),
    );
    final ratingRect = tester.getRect(
      find.byKey(const ValueKey('driver-profile-rating')),
    );
    final favoritesRect = tester.getRect(
      find.byKey(const ValueKey('driver-profile-favorites')),
    );
    expect(headerRect.contains(ratingRect.topLeft), isTrue);
    expect(headerRect.contains(favoritesRect.bottomRight), isTrue);
    expect(ratingRect.center.dy, closeTo(favoritesRect.center.dy, 1));

    await tester.tap(find.text('Conexões'));
    await tester.tap(find.text('Chat'));
    await tester.tap(find.text('Corridas feitas'));

    expect(connectionsOpened, isTrue);
    expect(messagesOpened, isTrue);
    expect(historyOpened, isTrue);
  });

  testWidgets('shows connection details and confirms disconnection', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(800, 900);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);

    var disconnected = false;
    final connectedAt = DateTime(2026, 10, 28);
    final profile = <String, dynamic>{
      'name': 'Motorista de teste',
      'vehicleType': 'Carro',
      'vehicleModel': 'Sedan',
      'ratingAvg': 4.8,
      'passengerFavoriteCount': 12,
      'bio': 'Atendimento com segurança e respeito.',
    };

    await tester.pumpWidget(
      MaterialApp(
        theme: AppAppearance.buildTheme(),
        home: Builder(
          builder: (context) => Scaffold(
            body: TextButton(
              onPressed: () => Navigator.of(context).push(
                MaterialPageRoute<void>(
                  builder: (_) => DriverSocialProfilePage(
                    profile: profile,
                    connectedAt: connectedAt,
                    onOpenConnections: () {},
                    onOpenMessages: () {},
                    onOpenRideHistory: () {},
                    onDisconnect: () async {
                      disconnected = true;
                      return true;
                    },
                  ),
                ),
              ),
              child: const Text('Abrir perfil'),
            ),
          ),
        ),
      ),
    );

    await tester.tap(find.text('Abrir perfil'));
    await tester.pumpAndSettle();

    expect(find.text('Perfil na rede'), findsOneWidget);
    expect(find.text('Motorista de teste'), findsOneWidget);
    expect(find.text('Carro • Sedan'), findsOneWidget);
    expect(find.text('12'), findsOneWidget);
    expect(find.text('Conectado desde 28/10/2026'), findsOneWidget);
    expect(find.text('Sobre'), findsNothing);
    expect(find.text('Atendimento com segurança e respeito.'), findsNothing);

    final avatarRect = tester.getRect(
      find.byKey(const ValueKey('driver-profile-avatar')),
    );
    final identityRect = tester.getRect(
      find.byKey(const ValueKey('driver-profile-identity')),
    );
    expect(avatarRect.center.dx, lessThan(identityRect.center.dx));
    expect(avatarRect.center.dy, closeTo(identityRect.center.dy, 1));

    expect(find.text('Avaliação'), findsNothing);
    expect(find.text('Passageiros que favoritaram'), findsNothing);
    final headerRect = tester.getRect(
      find.byKey(const ValueKey('driver-profile-header')),
    );
    for (final stat in [
      find.byKey(const ValueKey('driver-profile-rating')),
      find.byKey(const ValueKey('driver-profile-favorites')),
    ]) {
      final statRect = tester.getRect(stat);
      expect(headerRect.contains(statRect.topLeft), isTrue);
      expect(headerRect.contains(statRect.bottomRight), isTrue);
    }
    expect(find.text('Conexões'), findsOneWidget);
    expect(find.text('Chat'), findsOneWidget);
    expect(find.text('Corridas feitas'), findsOneWidget);

    await tester.tap(find.text('Desconectar'));
    await tester.pumpAndSettle();
    expect(find.text('Desconectar motorista?'), findsOneWidget);

    await tester.tap(find.text('Desconectar').last);
    await tester.pumpAndSettle();

    expect(disconnected, isTrue);
    expect(find.text('Abrir perfil'), findsOneWidget);
  });
}
