import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:provider/provider.dart';

import 'package:flowai/providers/location_provider.dart';
import 'package:flowai/services/store_service.dart';
import 'package:flowai/widgets/store_service_request_page.dart';

void main() {
  testWidgets('searches and selects a service with its matching profession', (
    tester,
  ) async {
    final requests = <http.Request>[];
    final storeService = StoreService(
      client: MockClient((request) async {
        requests.add(request);
        return http.Response(
          jsonEncode({
            'services': [
              {
                'id': 'refrigeracao-instalacao-split',
                'title': 'Instalação de ar-condicionado split',
                'professionCode': '911205',
                'professionTitle': 'Mecânico de refrigeração',
              },
            ],
          }),
          200,
        );
      }),
      tokenProvider: () => 'client-token',
    );
    addTearDown(storeService.dispose);
    final location = LocationProvider(
      currentPositionFetcher: () async =>
          throw Exception('GPS indisponível no teste'),
    );
    addTearDown(location.dispose);

    await tester.pumpWidget(
      ChangeNotifierProvider<LocationProvider>.value(
        value: location,
        child: MaterialApp(
          home: StoreServiceRequestPage(
            storeService: storeService,
            businessCategoryId: 'service_professional',
            businessCategoryName: 'Profissionais',
            requestType: 'QUOTE',
            searchProfession: true,
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();

    await tester.enterText(
      find.widgetWithText(TextField, 'Qual serviço você precisa?'),
      'instalacao arcodincinado',
    );
    await tester.pump(const Duration(milliseconds: 300));
    await tester.pumpAndSettle();

    expect(find.text('Instalação de ar-condicionado split'), findsOneWidget);
    expect(requests.single.url.path, '/api/v1/client/service-offerings');

    await tester.tap(find.text('Instalação de ar-condicionado split'));
    await tester.pumpAndSettle();

    expect(find.text('Prestador: Mecânico de refrigeração'), findsOneWidget);
  });
}
