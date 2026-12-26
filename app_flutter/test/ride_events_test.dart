import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:flowai/services/ws_service.dart';
import 'package:flowai/models/service_model.dart';
import 'package:flowai/widgets/notifying_driver_card.dart';

void main() {
  test('conecta ao canal privado de despacho sem ID de corrida', () async {
    final server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
    WebSocket? socket;
    final listener = server.listen((request) async {
      expect(request.uri.path, '/ws/dispatch');
      expect(request.uri.queryParameters['token'], 'provider-token');
      expect(request.uri.queryParameters['channel'], 'dispatch');
      expect(request.uri.queryParameters.containsKey('serviceId'), isFalse);
      socket = await WebSocketTransformer.upgrade(request);
      socket!.add(
        jsonEncode({
          'event': 'service:dispatch',
          'data': {'serviceId': 'ride-2'},
        }),
      );
    });
    final service = WsService(
      tokenProvider: () => 'provider-token',
      dispatchChannel: true,
      baseUri: Uri.parse('ws://127.0.0.1:${server.port}/ws'),
    );
    final dispatched = Completer<Map<String, dynamic>>();
    service.listen('service:dispatch', dispatched.complete);
    try {
      service.connect();
      expect(
        (await dispatched.future.timeout(
          const Duration(seconds: 5),
        ))['serviceId'],
        'ride-2',
      );
    } finally {
      service.dispose();
      await socket?.close();
      await listener.cancel();
      await server.close(force: true);
    }
  });

  test(
    'recebe chegada e localização pelo contrato da API de corridas',
    () async {
      final server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
      WebSocket? socket;
      final listener = server.listen((request) async {
        expect(request.uri.queryParameters['token'], 'test-token');
        expect(request.uri.queryParameters['serviceId'], 'ride-1');
        socket = await WebSocketTransformer.upgrade(request);
        socket!.add(
          jsonEncode({
            'event': 'service:status',
            'data': {'serviceId': 'ride-1', 'status': 'ARRIVED'},
          }),
        );
        socket!.add(
          jsonEncode({
            'event': 'location:update',
            'data': {'serviceId': 'ride-1', 'lat': -5.5, 'lng': -47.4},
          }),
        );
      });
      final service = WsService(
        tokenProvider: () => 'test-token',
        serviceId: 'ride-1',
        baseUri: Uri.parse('ws://127.0.0.1:${server.port}/ws'),
      );
      final arrived = Completer<Map<String, dynamic>>();
      final location = Completer<Map<String, dynamic>>();
      service.listen('service:status', arrived.complete);
      service.listen('location:update', location.complete);
      try {
        service.connect();
        expect(
          (await arrived.future.timeout(const Duration(seconds: 5)))['status'],
          'ARRIVED',
        );
        expect(
          (await location.future.timeout(const Duration(seconds: 5)))['lat'],
          -5.5,
        );
      } finally {
        service.dispose();
        await socket?.close();
        await listener.cancel();
        await server.close(force: true);
      }
    },
  );

  test('parse dos prestadores notificados no despacho', () {
    final request = ServiceRequest.fromJson({
      'id': 'ride-1',
      'clientId': 'client-1',
      'title': 'Corrida',
      'category': 'carro',
      'originLat': -23.55,
      'originLng': -46.63,
      'originAddress': 'Rua A, 100',
      'status': 'OFFERED',
      'createdAt': '2026-01-01T00:00:00.000Z',
      'updatedAt': '2026-01-01T00:00:00.000Z',
      'notifiedDrivers': [
        {
          'id': 'provider-1',
          'name': 'Joao da Silva',
          'vehicleType': 'carro',
          'avatarUrl': 'https://social.example/joao.png',
          'vehicleColor': 'Prata',
          'vehicleModel': 'Onix',
          'vehiclePlate': 'ABC1D23',
          'lat': -23.551,
          'lng': -46.631,
        },
        {'id': 'provider-2', 'name': 'Maria', 'vehicleType': 'moto'},
      ],
    });

    expect(request.notifiedDrivers, hasLength(2));
    expect(request.notifiedDrivers.first.name, 'Joao da Silva');
    expect(
      request.notifiedDrivers.first.avatarUrl,
      'https://social.example/joao.png',
    );
    expect(request.notifiedDrivers.first.vehiclePlate, 'ABC1D23');
    expect(request.notifiedDrivers.first.isMoto, isFalse);
    expect(request.notifiedDrivers.last.isMoto, isTrue);
    // Sem o campo (respostas antigas), a lista fica vazia em vez de quebrar.
    expect(
      ServiceRequest.fromJson({
        'id': 'ride-2',
        'clientId': 'client-1',
        'title': 'Corrida',
        'category': 'carro',
        'originLat': -23.55,
        'originLng': -46.63,
        'originAddress': 'Rua A, 100',
        'status': 'PENDING',
        'createdAt': '2026-01-01T00:00:00.000Z',
        'updatedAt': '2026-01-01T00:00:00.000Z',
      }).notifiedDrivers,
      isEmpty,
    );
  });

  testWidgets('card mostra o carro e o círculo pulsante', (tester) async {
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: NotifyingDriverCard(
            drivers: const [
              NotifiedDriver(
                id: 'provider-1',
                name: 'Joao da Silva',
                vehicleType: 'carro',
                avatarUrl: 'https://social.example/joao.png',
                vehicleColor: 'Prata',
                vehiclePlate: 'ABC1D23',
              ),
            ],
            statusLabel: 'Aguardando resposta',
          ),
        ),
      ),
    );

    expect(find.text('MOTORISTA NOTIFICADO'), findsOneWidget);
    expect(find.text('Joao da Silva'), findsOneWidget);
    expect(find.text('Carro • Prata • ABC1D23'), findsOneWidget);
    final avatarFinder = find.byKey(
      const ValueKey('notified-driver-avatar-provider-1'),
    );
    expect(tester.getSize(avatarFinder), const Size(48, 48));
    expect(
      find.descendant(
        of: avatarFinder,
        matching: find.byIcon(Icons.person_rounded),
      ),
      findsOneWidget,
    );
    expect(find.byType(Image), findsNothing);
    expect(find.text('Notificando o prestador…'), findsOneWidget);
    expect(find.text('Aguardando resposta'), findsOneWidget);

    // A animação de pulso precisa estar em execução: um AnimatedBuilder para
    // o círculo do rodapé e um para o ponto ao lado do motorista (o terceiro
    // pertence ao MaterialApp).
    await tester.pump(const Duration(milliseconds: 400));
    expect(
      find.descendant(
        of: find.byType(NotifyingDriverCard),
        matching: find.byType(AnimatedBuilder),
      ),
      findsNWidgets(2),
    );
  });

  testWidgets('mantém o avatar genérico mesmo com foto disponível', (
    tester,
  ) async {
    const avatarUrl = 'data:image/png;base64,YQ==';

    Widget buildCard() => MaterialApp(
      home: Scaffold(
        body: NotifyingDriverCard(
          drivers: const [
            NotifiedDriver(
              id: 'provider-1',
              name: 'Joao da Silva',
              vehicleType: 'carro',
              avatarUrl: avatarUrl,
            ),
          ],
          statusLabel: 'Aguardando resposta',
        ),
      ),
    );

    await tester.pumpWidget(buildCard());
    expect(find.byType(Image), findsNothing);
    expect(
      find.descendant(
        of: find.byKey(const ValueKey('notified-driver-avatar-provider-1')),
        matching: find.byIcon(Icons.person_rounded),
      ),
      findsOneWidget,
    );

    await tester.pumpWidget(buildCard());
    expect(find.byType(Image), findsNothing);
    expect(
      find.descendant(
        of: find.byKey(const ValueKey('notified-driver-avatar-provider-1')),
        matching: find.byIcon(Icons.person_rounded),
      ),
      findsOneWidget,
    );
  });

  testWidgets('card fica vazio sem prestadores notificados', (tester) async {
    await tester.pumpWidget(
      const MaterialApp(
        home: Scaffold(
          body: NotifyingDriverCard(drivers: [], statusLabel: 'Notificando'),
        ),
      ),
    );
    expect(find.text('MOTORISTA NOTIFICADO'), findsNothing);
  });
}
