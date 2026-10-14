import 'dart:convert';

import 'package:flowai/widgets/pix_payment_dialog.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  testWidgets('does not show a manual payment confirmation button', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(800, 1000);
    tester.view.devicePixelRatio = 1;

    await tester.pumpWidget(
      const MaterialApp(
        home: Scaffold(
          body: PixPaymentDialog(
            qrCodeText: 'pix-code',
            amount: 0.5,
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();

    expect(find.text('Já fiz o pagamento'), findsNothing);
    expect(find.text('Copiar Código Pix'), findsOneWidget);

    await tester.pumpWidget(const SizedBox.shrink());
    tester.view.resetPhysicalSize();
    tester.view.resetDevicePixelRatio();
  });

  testWidgets('keeps the QR image stable while polling pending payment', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(800, 1000);
    tester.view.devicePixelRatio = 1;

    var statusChecks = 0;
    const qrBase64 =
        'iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAQAAAC1HAwCAAAAC0lEQVR42mP8/x8AAwMCAO+j3ioAAAAASUVORK5CYII=';

    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: RidePixPrepaymentDialog(
            prepaymentId: 'prepayment-1',
            qrCodeText: 'pix-code',
            qrCodeBase64: qrBase64,
            amount: 0.5,
            expiresAt: DateTime(2026, 10, 10),
            checkStatus: (_) async {
              statusChecks++;
              return 'PENDING';
            },
          ),
        ),
      ),
    );
    await tester.pump();

    final initialImage = tester.widget<Image>(find.byType(Image));
    expect(initialImage.image, isA<MemoryImage>());
    expect((initialImage.image as MemoryImage).bytes, base64Decode(qrBase64));

    await tester.pump(const Duration(seconds: 3));
    await tester.pump();

    final polledImage = tester.widget<Image>(find.byType(Image));
    expect(statusChecks, greaterThanOrEqualTo(2));
    expect(identical(polledImage.image, initialImage.image), isTrue);

    await tester.pumpWidget(const SizedBox.shrink());
    tester.view.resetPhysicalSize();
    tester.view.resetDevicePixelRatio();
  });

  testWidgets('checks Pix status as soon as the app resumes', (tester) async {
    var statusChecks = 0;
    bool? dialogResult;

    await tester.pumpWidget(
      MaterialApp(
        home: Builder(
          builder: (context) => Scaffold(
            body: ElevatedButton(
              onPressed: () async {
                dialogResult = await showDialog<bool>(
                  context: context,
                  builder: (_) => RidePixPrepaymentDialog(
                    prepaymentId: 'prepayment-1',
                    qrCodeText: 'pix-code',
                    amount: 0.5,
                    expiresAt: DateTime(2026, 10, 10),
                    checkStatus: (_) async {
                      statusChecks++;
                      return statusChecks == 1 ? 'PENDING' : 'PAID';
                    },
                  ),
                );
              },
              child: const Text('Pagar Pix'),
            ),
          ),
        ),
      ),
    );

    await tester.tap(find.text('Pagar Pix'));
    await tester.pump();
    await tester.pump();
    expect(statusChecks, 1);
    expect(find.byType(RidePixPrepaymentDialog), findsOneWidget);

    tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.inactive);
    tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
    await tester.pump();
    await tester.pump();

    expect(statusChecks, 2);
    expect(dialogResult, isTrue);
    expect(find.byType(RidePixPrepaymentDialog), findsNothing);
  });
}
