import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:flowai/l10n/generated/app_localizations.dart';
import 'package:flowai/screens/provider/provider_home.dart';

void main() {
  test('hides completed Point payment reminders from active ride offers', () {
    final pendingPointRide = {
      'status': 'ACCEPTED',
      'service': {
        'status': 'COMPLETED',
        'paymentMethod': 'MERCADOPAGO_POINT',
        'paymentStatus': 'PENDING',
      },
    };
    final activePointRide = {
      'status': 'ACCEPTED',
      'service': {
        'status': 'IN_PROGRESS',
        'paymentMethod': 'MERCADOPAGO_POINT',
        'paymentStatus': 'PENDING',
      },
    };
    final earlyDropoffReceipt = {
      'status': 'ACCEPTED',
      'service': {
        'status': 'COMPLETED',
        'paymentMethod': 'MERCADOPAGO_POINT',
        'paymentStatus': 'PENDING',
        'cancellationProposal': {
          'requestType': 'EARLY_DROPOFF',
          'status': 'DRIVER_RECEIPT_PENDING',
        },
      },
    };

    expect(shouldShowAcceptedProviderOffer(pendingPointRide), isFalse);
    expect(shouldShowAcceptedProviderOffer(activePointRide), isTrue);
    expect(shouldShowAcceptedProviderOffer(earlyDropoffReceipt), isTrue);
  });

  test('registers one handler for each provider refresh event', () {
    final registrations = <String, List<void Function(Map<String, dynamic>)>>{};
    var refreshCount = 0;
    var logoutCount = 0;

    registerProviderHomeEventListeners(
      listen: (event, handler) {
        registrations.putIfAbsent(event, () => []).add(handler);
      },
      refresh: () => refreshCount++,
      onSessionInvalid: () => logoutCount++,
    );

    expect(
      registrations.values.every((handlers) => handlers.length == 1),
      isTrue,
    );
    for (final event in [
      'service:dispatch',
      'service:accepted',
      'service:status',
      'service:payment',
      'service:payment-method',
    ]) {
      registrations[event]!.single({});
    }
    registrations['session:invalid']!.single({});

    expect(refreshCount, 5);
    expect(logoutCount, 1);
  });

  test('handles only cancellation events for the active ride', () {
    final registrations = <String, List<void Function(Map<String, dynamic>)>>{};
    var refreshCount = 0;
    var cancellationCount = 0;

    registerProviderRideEventListeners(
      listen: (event, handler) {
        registrations.putIfAbsent(event, () => []).add(handler);
      },
      serviceId: 'ride-1',
      refresh: () => refreshCount++,
      onCancellation: () => cancellationCount++,
    );

    registrations['service:status']!.single({
      'serviceId': 'other-ride',
      'status': 'CANCELLED',
    });
    registrations['service:status']!.single({
      'serviceId': 'ride-1',
      'status': 'IN_PROGRESS',
    });
    registrations['service:status']!.single({
      'serviceId': 'ride-1',
      'status': 'CANCELLED',
    });

    expect(refreshCount, 2);
    expect(cancellationCount, 1);
  });

  test('identifies cancellations made by the passenger only', () {
    expect(
      isPassengerCancelledRide({
        'status': 'CANCELLED',
        'clientId': 'passenger-1',
        'cancelledBy': 'passenger-1',
      }),
      isTrue,
    );
    expect(
      isPassengerCancelledRide({
        'status': 'CANCELLED',
        'clientId': 'passenger-1',
        'cancelledBy': 'driver-1',
      }),
      isFalse,
    );
    expect(
      isPassengerCancelledRide({
        'status': 'IN_PROGRESS',
        'clientId': 'passenger-1',
        'cancelledBy': 'passenger-1',
      }),
      isFalse,
    );
  });

  test('uses the cancellation fee and defaults an absent fee to zero', () {
    expect(cancellationFeeFromService({'cancellationFee': 2.5}), 2.5);
    expect(cancellationFeeFromService({}), 0);
    expect(
      () => cancellationFeeFromService({'cancellationFee': 'invalid'}),
      throwsFormatException,
    );
  });

  testWidgets('explains free cancellation under 500 m and policy text', (
    tester,
  ) async {
    var dismissed = false;
    await tester.pumpWidget(
      MaterialApp(
        locale: const Locale('pt', 'BR'),
        localizationsDelegates: AppLocalizations.localizationsDelegates,
        supportedLocales: AppLocalizations.supportedLocales,
        home: Scaffold(
          body: ProviderPassengerCancellationNotice(
            isPassengerCancellationConfirmed: true,
            isLoading: false,
            hasError: false,
            isFreeCancellation: true,
            amount: 'R\$ 0,00',
            onRetry: () {},
            onDismiss: () => dismissed = true,
          ),
        ),
      ),
    );

    expect(find.text('O passageiro cancelou a viagem'), findsOneWidget);
    expect(
      find.text('Antes de 500 m: taxa de cancelamento zero.'),
      findsOneWidget,
    );
    final policyText = find.text('Saiba mais sobre a política de cancelamento');
    expect(policyText, findsOneWidget);
    await tester.tap(policyText);
    await tester.pump();
    expect(dismissed, isFalse);
  });

  testWidgets('shows an explicit retry when cancellation details fail', (
    tester,
  ) async {
    var retryCount = 0;
    await tester.pumpWidget(
      MaterialApp(
        locale: const Locale('en'),
        localizationsDelegates: AppLocalizations.localizationsDelegates,
        supportedLocales: AppLocalizations.supportedLocales,
        home: Scaffold(
          body: ProviderPassengerCancellationNotice(
            isPassengerCancellationConfirmed: false,
            isLoading: false,
            hasError: true,
            isFreeCancellation: false,
            amount: null,
            onRetry: () => retryCount++,
            onDismiss: () {},
          ),
        ),
      ),
    );

    expect(
      find.text('Could not load the cancellation fee details.'),
      findsOneWidget,
    );
    expect(find.text('Ride Cancelled'), findsOneWidget);
    await tester.tap(find.text('Retry'));
    expect(retryCount, 1);
  });
}
