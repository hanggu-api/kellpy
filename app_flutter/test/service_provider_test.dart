import 'dart:convert';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:velodireto/providers/service_provider.dart';

Map<String, dynamic> ride(String status) => {
  'id': 'ride-1',
  'clientId': 'client-1',
  'title': 'Viagem',
  'category': 'carro',
  'originLat': -7.1,
  'originLng': -48.2,
  'originAddress': 'Origem',
  'destLat': -7.2,
  'destLng': -48.3,
  'destAddress': 'Destino',
  'status': status,
  'createdAt': '2026-09-12T12:00:00Z',
  'updatedAt': '2026-09-12T12:00:00Z',
};

void main() {
  test(
    'atualiza corrida restaurada que ainda não está na lista local',
    () async {
      final provider = ServiceProvider(
        () => 'token',
        client: MockClient((req) async {
          expect(req.url.path, endsWith('/ride-1/status'));
          return http.Response(jsonEncode(ride('CANCELLED')), 200);
        }),
      );
      addTearDown(provider.dispose);
      await provider.updateStatus('ride-1', 'CANCELLED');
      expect(provider.currentRequest?.status, 'CANCELLED');
      expect(provider.requests.single.id, 'ride-1');
      await provider.updateStatus('ride-1', 'CANCELLED');
      expect(provider.requests.length, 1);
    },
  );

  test('omite preço opcional e aceita resposta idempotente 200', () async {
    final provider = ServiceProvider(
      () => 'token',
      client: MockClient((req) async {
        expect(jsonDecode(req.body).containsKey('suggestedPrice'), isFalse);
        return http.Response(jsonEncode(ride('PENDING')), 200);
      }),
    );
    addTearDown(provider.dispose);
    final result = await provider.createService(
      title: 'Viagem',
      category: 'carro',
      originAddress: 'Origem',
      originLat: -7.1,
      originLng: -48.2,
      destAddress: 'Destino',
      destLat: -7.2,
      destLng: -48.3,
    );
    expect(result.id, 'ride-1');
    expect(provider.loading, isFalse);
  });

  test('avaliação sem comentário omite o campo opcional', () async {
    final provider = ServiceProvider(
      () => 'token',
      client: MockClient((req) async {
        expect(jsonDecode(req.body), {'rating': 5});
        return http.Response('{}', 201);
      }),
    );
    addTearDown(provider.dispose);
    await provider.submitReview('ride-1', 5, null);
  });
}
