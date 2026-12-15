import 'package:flowai/services/verification_service.dart';
import 'package:flowai/widgets/provider_document_completion_card.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

VerificationStatusInfo _status({
  String? status,
  List<String> assetTypes = const [],
  List<String> requiredAssets = const [],
  String? rejectionReason,
}) => VerificationStatusInfo(
  configured: true,
  status: status,
  assetTypes: assetTypes,
  requiredAssets: requiredAssets,
  rejectionReason: rejectionReason,
);

void main() {
  testWidgets('lists missing documents and continues to verification', (
    tester,
  ) async {
    var continueTaps = 0;

    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: ProviderDocumentCompletionCard(
            status: _status(),
            onContinue: () => continueTaps++,
            onRetry: () {},
          ),
        ),
      ),
    );

    expect(find.text('Conclua seu cadastro'), findsOneWidget);
    expect(find.text('CNH — frente'), findsOneWidget);
    expect(find.text('CNH — verso'), findsOneWidget);
    expect(find.text('CRLV do veículo'), findsOneWidget);
    expect(find.text('Fotos do veículo'), findsOneWidget);
    expect(
      find.text('Vídeo do veículo (exterior e interior)'),
      findsOneWidget,
    );

    await tester.tap(find.text('Continuar cadastro'));
    expect(continueTaps, 1);
  });

  testWidgets('does not show the card while documents are in review', (
    tester,
  ) async {
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: ProviderDocumentCompletionCard(
            status: _status(status: 'IN_REVIEW'),
            onContinue: () {},
            onRetry: () {},
          ),
        ),
      ),
    );

    expect(
      find.byKey(const ValueKey('provider-document-completion-card')),
      findsNothing,
    );
  });

  testWidgets('offers retry when document status could not be loaded', (
    tester,
  ) async {
    var retryTaps = 0;

    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: ProviderDocumentCompletionCard(
            status: null,
            errorMessage: 'Falha ao consultar documentos',
            onContinue: () {},
            onRetry: () => retryTaps++,
          ),
        ),
      ),
    );

    await tester.tap(find.text('Tentar novamente'));
    expect(retryTaps, 1);
  });
}
