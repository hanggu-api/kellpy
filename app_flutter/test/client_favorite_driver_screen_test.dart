import 'dart:convert';

import 'package:flowai/providers/auth_provider.dart';
import 'package:flowai/screens/client/client_favorite_driver_screen.dart';
import 'package:flowai/services/provider_api.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:provider/provider.dart';

class _FavoriteDriverClient extends http.BaseClient {
  Map<String, dynamic>? favorite = {
    'id': 'driver-1',
    'name': 'Motorista Atual',
  };
  final requestBodies = <Map<String, dynamic>>[];

  @override
  Future<http.StreamedResponse> send(http.BaseRequest request) async {
    final body = request is http.Request && request.body.isNotEmpty
        ? jsonDecode(request.body) as Map<String, dynamic>
        : <String, dynamic>{};
    await request.finalize().drain<void>();
    requestBodies.add(body);

    final dynamic response = switch ((request.method, request.url.path)) {
      ('GET', final path) when path.endsWith('/driver-network/favorite') => {
        'favorite': favorite,
      },
      ('GET', final path)
          when path.endsWith('/driver-network/drivers/search') =>
        [
          {'id': 'driver-2', 'name': 'Ana Motorista'},
        ],
      ('PUT', final path) when path.endsWith('/driver-network/favorite') => () {
        final providerId = body['providerId'];
        favorite = providerId == 'driver-2'
            ? {'id': 'driver-2', 'name': 'Ana Motorista'}
            : null;
        return {'favorite': favorite};
      }(),
      _ => {'error': 'Rota inesperada.'},
    };
    return http.StreamedResponse(
      Stream.value(utf8.encode(jsonEncode(response))),
      response is Map && response.containsKey('error') ? 404 : 200,
    );
  }
}

void main() {
  testWidgets('searches and saves a client favorite driver', (tester) async {
    final client = _FavoriteDriverClient();
    final api = ProviderApi(token: () => 'test-token', client: client);

    await tester.pumpWidget(
      ChangeNotifierProvider(
        create: (_) => AuthProvider(),
        child: MaterialApp(home: ClientFavoriteDriverScreen(api: api)),
      ),
    );
    await tester.pumpAndSettle();

    expect(find.text('Motorista Atual'), findsOneWidget);
    await tester.enterText(find.byType(TextField), 'Ana');
    await tester.tap(find.byTooltip('Pesquisar'));
    await tester.pumpAndSettle();
    expect(find.text('Ana Motorista'), findsOneWidget);

    await tester.tap(find.text('Favoritar'));
    await tester.pumpAndSettle();

    expect(find.text('Ana Motorista'), findsOneWidget);
    expect(
      client.requestBodies.any((body) => body['providerId'] == 'driver-2'),
      isTrue,
    );
    expect(tester.takeException(), isNull);
  });
}
