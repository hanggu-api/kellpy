import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:flowai/theme/app_appearance.dart';
import 'package:flowai/widgets/early_dropoff_confirmation_card.dart';

void main() {
  testWidgets('shows the full fare notice and exposes both choices', (
    tester,
  ) async {
    var continued = false;
    var requested = false;

    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: SingleChildScrollView(
            child: EarlyDropoffConfirmationCard(
              fare: 42.5,
              busy: false,
              onContinue: () => continued = true,
              onConfirm: () => requested = true,
            ),
          ),
        ),
      ),
    );

    expect(find.text('Confirmar desembarque antecipado?'), findsOneWidget);
    expect(
      find.text(
        'Ao confirmar, o valor integral de R\$ 42,50 será pago ao motorista.',
      ),
      findsOneWidget,
    );
    final notice = tester.widget<Container>(
      find.byKey(const ValueKey('early-dropoff-fare-notice')),
    );
    expect(
      (notice.decoration! as BoxDecoration).color,
      AppAppearance.positiveSurface,
    );
    expect(
      find.textContaining('Se o motorista aceitar e você confirmar'),
      findsNothing,
    );
    expect(find.textContaining('não haverá devolução'), findsNothing);

    await tester.tap(find.text('Continuar viajando'));
    expect(continued, isTrue);

    await tester.tap(find.text('Solicitar desembarque'));
    expect(requested, isTrue);
  });

  testWidgets('shows that the passenger is waiting for driver confirmation', (
    tester,
  ) async {
    await tester.pumpWidget(
      const MaterialApp(home: Scaffold(body: EarlyDropoffWaitingCard())),
    );

    expect(find.text('Aguardando confirmação do motorista'), findsOneWidget);
    expect(
      find.text('Você verá a próxima etapa aqui quando ele responder.'),
      findsOneWidget,
    );
    final card = tester.widget<Container>(
      find.byKey(const ValueKey('early-dropoff-waiting-card')),
    );
    expect((card.decoration! as BoxDecoration).color, Colors.black);
    expect(
      tester
          .widget<Text>(find.text('Aguardando confirmação do motorista'))
          .style
          ?.color,
      Colors.white,
    );
    expect(
      tester
          .widget<Text>(
            find.text('Você verá a próxima etapa aqui quando ele responder.'),
          )
          .style
          ?.color,
      Colors.white,
    );
  });
}
