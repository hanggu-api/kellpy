import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:flowai/screens/shared/ride_chat_message_preview.dart';
import 'package:flowai/theme/app_appearance.dart';

void main() {
  test('recognizes legacy and unique arrival event keys', () {
    expect(isDriverArrivalAutomatedEvent('DRIVER_ARRIVED'), isTrue);
    expect(isDriverArrivalAutomatedEvent('DRIVER_ARRIVED:arrival-123'), isTrue);
    expect(isDriverArrivalAutomatedEvent('DRIVER_CANCELLED'), isFalse);
  });

  testWidgets('shows an incoming message and opens the chat when tapped', (
    tester,
  ) async {
    var opened = false;
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: RideChatMessagePreview(
            message: const {'kind': 'TEXT', 'body': 'Estou chegando'},
            senderLabel: 'Motorista',
            onTap: () => opened = true,
          ),
        ),
      ),
    );

    expect(find.text('NOVA MENSAGEM · MOTORISTA'), findsOneWidget);
    expect(find.text('Estou chegando'), findsOneWidget);

    await tester.tap(find.byType(RideChatMessagePreview));
    expect(opened, isTrue);
  });

  testWidgets('emphasizes an incoming message when requested', (tester) async {
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: RideChatMessagePreview(
            message: const {'kind': 'TEXT', 'body': 'oi'},
            senderLabel: 'Motorista',
            onTap: _noop,
            emphasized: true,
          ),
        ),
      ),
    );

    final highlighted = tester.widget<Container>(
      find.byKey(const ValueKey('ride-chat-message-preview-highlighted')),
    );
    final decoration = highlighted.decoration! as BoxDecoration;

    expect(decoration.border!.top.color, AppAppearance.primary);
    expect(decoration.border!.top.width, 2);
    expect(find.text('oi'), findsOneWidget);
  });

  testWidgets('shows a safe label for a shared location', (tester) async {
    await tester.pumpWidget(
      const MaterialApp(
        home: Scaffold(
          body: RideChatMessagePreview(
            message: {'kind': 'LOCATION', 'body': ''},
            senderLabel: 'Passageiro',
            onTap: _noop,
          ),
        ),
      ),
    );

    expect(find.text('NOVA MENSAGEM · PASSAGEIRO'), findsOneWidget);
    expect(find.text('Compartilhou uma localização'), findsOneWidget);
  });

  testWidgets('identifies the arrival message as automatically sent', (
    tester,
  ) async {
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: RideChatMessagePreview(
            message: const {
              'kind': 'TEXT',
              'body': 'O motorista João já está lhe aguardando.',
              'automatedEvent': 'DRIVER_ARRIVED',
            },
            senderLabel: 'Motorista',
            onTap: _noop,
          ),
        ),
      ),
    );

    expect(
      find.text('Mensagem enviada automaticamente pelo app'),
      findsOneWidget,
    );
    expect(
      find.text('O motorista João já está lhe aguardando.'),
      findsOneWidget,
    );
  });

  testWidgets('shows a quick reply field and sends its callback', (
    tester,
  ) async {
    final controller = TextEditingController();
    var sent = false;
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: RideChatMessagePreview(
            message: const {'kind': 'TEXT', 'body': 'Estou chegando'},
            senderLabel: 'Passageiro',
            onTap: _noop,
            replyController: controller,
            onSendReply: () => sent = true,
          ),
        ),
      ),
    );

    expect(find.text('Responder ao passageiro'), findsOneWidget);
    await tester.enterText(
      find.byKey(const ValueKey('ride-chat-quick-reply-input')),
      'Estou no portão',
    );
    await tester.tap(find.byKey(const ValueKey('ride-chat-quick-reply-send')));

    expect(controller.text, 'Estou no portão');
    expect(sent, isTrue);
    controller.dispose();
  });

  testWidgets(
    'shows a dedicated voice assistant card with on-screen guidance',
    (tester) async {
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: RideChatMessagePreview(
              message: const {'kind': 'TEXT', 'body': 'Estou chegando'},
              senderLabel: 'Passageiro',
              onTap: _noop,
              voiceAssistantState: RideChatVoiceAssistantState.listeningToReply,
            ),
          ),
        ),
      );

      expect(
        find.byKey(const ValueKey('ride-chat-voice-assistant-card')),
        findsOneWidget,
      );
      expect(find.text('Assistente de voz'), findsOneWidget);
      expect(find.byIcon(Icons.mic_rounded), findsOneWidget);
      expect(find.text('Ouvindo sua resposta…'), findsOneWidget);
      expect(
        find.text(
          'Fale sua resposta. Ela será enviada após uma pausa ou quando você '
          'disser “enviar”.',
        ),
        findsOneWidget,
      );
      expect(
        find.byKey(const ValueKey('ride-chat-voice-status')),
        findsOneWidget,
      );
    },
  );

  testWidgets('expands local voice diagnostics and copies the entries', (
    tester,
  ) async {
    var copied = false;
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: RideChatMessagePreview(
            message: const {'kind': 'TEXT', 'body': 'Estou chegando'},
            senderLabel: 'Passageiro',
            onTap: _noop,
            voiceAssistantState: RideChatVoiceAssistantState.idle,
            voiceDiagnostics: const [
              '[12:00:00.000] Microfone confirmado ouvindo o ditado.',
              '[12:00:01.000] Erro Android Speech: no_match; permanente=false.',
            ],
            onCopyVoiceDiagnostics: () => copied = true,
          ),
        ),
      ),
    );

    expect(find.text('Assistente de voz inativo'), findsOneWidget);
    expect(
      find.byKey(const ValueKey('ride-chat-voice-diagnostics-list')),
      findsNothing,
    );

    await tester.tap(find.text('Diagnóstico da voz (2)'));
    await tester.pumpAndSettle();

    expect(
      find.text('[12:00:00.000] Microfone confirmado ouvindo o ditado.'),
      findsOneWidget,
    );
    expect(
      find.text(
        '[12:00:01.000] Erro Android Speech: no_match; permanente=false.',
      ),
      findsOneWidget,
    );
    expect(
      find.textContaining('Temporário e mantido apenas nesta tela.'),
      findsOneWidget,
    );

    await tester.tap(
      find.byKey(const ValueKey('ride-chat-voice-diagnostics-copy')),
    );
    expect(copied, isTrue);
  });

  testWidgets('confirms when the wake command is actually being heard', (
    tester,
  ) async {
    await tester.pumpWidget(
      const MaterialApp(
        home: Scaffold(
          body: RideChatMessagePreview(
            message: {'kind': 'TEXT', 'body': 'Estou chegando'},
            senderLabel: 'Passageiro',
            onTap: _noop,
            voiceAssistantState: RideChatVoiceAssistantState.listeningForReply,
          ),
        ),
      ),
    );

    expect(find.text('Ouvindo comando: diga “responder”'), findsOneWidget);
    expect(
      find.text('Diga “responder” para começar a ditar sua resposta.'),
      findsOneWidget,
    );
  });
}

void _noop() {}
