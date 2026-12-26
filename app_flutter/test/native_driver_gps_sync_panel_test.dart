import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:flowai/l10n/generated/app_localizations.dart';
import 'package:flowai/services/native_driver_gps_tracking_service.dart';
import 'package:flowai/widgets/native_driver_gps_sync_panel.dart';

void main() {
  testWidgets('shows the GPS payload and backend confirmation fields', (
    tester,
  ) async {
    const result = NativeDriverGpsSyncResult(
      timestampMilliseconds: 1,
      accepted: true,
      locationStatePersisted: true,
      retryable: false,
      sentPayload: {
        'lat': -5.5,
        'lng': -47.4,
        'sequence': 3,
        'streamId': 'native-driver-test',
      },
      backendResponse: {
        'lat': -5.5,
        'lng': -47.4,
        'locationSyncAccepted': true,
        'locationStatePersisted': true,
        'nativeSyncIntervalSeconds': 10,
      },
      httpStatusCode: 200,
    );

    await tester.pumpWidget(
      MaterialApp(
        localizationsDelegates: AppLocalizations.localizationsDelegates,
        supportedLocales: AppLocalizations.supportedLocales,
        home: const Scaffold(body: NativeDriverGpsSyncPanel(result: result)),
      ),
    );

    expect(find.text('GPS sync'), findsOneWidget);
    expect(find.text('Confirmed and saved · HTTP 200'), findsOneWidget);
    expect(find.textContaining('"lat":-5.5'), findsWidgets);
    expect(
      find.textContaining('"locationStatePersisted":true'),
      findsOneWidget,
    );
  });
}
