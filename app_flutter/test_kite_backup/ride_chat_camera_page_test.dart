import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:flowai/screens/shared/ride_chat_camera_page.dart';

void main() {
  testWidgets('shows a recoverable message when the camera is unavailable', (
    tester,
  ) async {
    const cameraChannel = MethodChannel('plugins.flutter.io/camera');
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(
          cameraChannel,
          (call) async => <Map<String, Object>>[],
        );
    addTearDown(
      () => TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
          .setMockMethodCallHandler(cameraChannel, null),
    );

    await tester.pumpWidget(const MaterialApp(home: RideChatCameraPage()));
    await tester.pumpAndSettle();

    expect(
      find.text('Este aparelho não encontrou uma câmera disponível.'),
      findsOneWidget,
    );
    expect(find.byTooltip('Fechar câmera'), findsOneWidget);
    expect(find.text('Escolher foto ou vídeo'), findsOneWidget);
    expect(find.text('Tentar novamente'), findsOneWidget);
  });
}
