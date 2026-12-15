import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:flowai/services/ws_service.dart';

void main() {
  late HttpServer server;
  late WsService socket;
  var persistLocation = true;

  setUp(() async {
    persistLocation = true;
    server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
    server.listen((request) async {
      if (!WebSocketTransformer.isUpgradeRequest(request)) {
        request.response.statusCode = HttpStatus.badRequest;
        await request.response.close();
        return;
      }
      final webSocket = await WebSocketTransformer.upgrade(request);
      webSocket.listen((raw) {
        final message = jsonDecode(raw as String) as Map<String, dynamic>;
        if (message['event'] != 'location:update') return;
        final sample = Map<String, dynamic>.from(message['data'] as Map);
        webSocket.add(
          jsonEncode({
            'event': 'location:ack',
            'data': {
              'accepted': true,
              'locationStatePersisted': true,
              'streamId': sample['streamId'],
              'sequence': (sample['sequence'] as int) + 1,
              'capturedAt': sample['capturedAt'],
            },
          }),
        );
        webSocket.add(
          jsonEncode({
            'event': 'location:ack',
            'data': {
              'accepted': persistLocation,
              'locationStatePersisted': persistLocation,
              'streamId': sample['streamId'],
              'sequence': sample['sequence'],
              'capturedAt': _normalizedCapturedAt(
                sample['capturedAt'] as String,
              ),
            },
          }),
        );
      });
    });
    socket = WsService(
      tokenProvider: () => 'test-token',
      serviceId: 'ride-1',
      baseUri: Uri.parse('ws://127.0.0.1:${server.port}/ws'),
    );
  });

  tearDown(() async {
    socket.dispose();
    await server.close(force: true);
  });

  test('waits for the matching server persistence acknowledgement', () async {
    socket.connect();
    await _waitUntilConnected(socket);

    await socket.sendLocationAndWait({
      'streamId': 'test-stream',
      'sequence': 4,
      'capturedAt': DateTime.now()
          .toUtc()
          .add(const Duration(microseconds: 1))
          .toIso8601String(),
      'lat': -5.5,
      'lng': -47.4,
    });
  });

  test('rejects a location that the server did not persist', () async {
    persistLocation = false;
    socket.connect();
    await _waitUntilConnected(socket);

    await expectLater(
      socket.sendLocationAndWait({
        'streamId': 'test-stream',
        'sequence': 5,
        'capturedAt': DateTime.now()
            .toUtc()
            .add(const Duration(microseconds: 1))
            .toIso8601String(),
        'lat': -5.5,
        'lng': -47.4,
      }),
      throwsA(isA<StateError>()),
    );
  });
}

Future<void> _waitUntilConnected(WsService socket) async {
  final deadline = DateTime.now().add(const Duration(seconds: 3));
  while (!socket.connected && DateTime.now().isBefore(deadline)) {
    await Future<void>.delayed(const Duration(milliseconds: 10));
  }
  expect(socket.connected, isTrue);
}

String _normalizedCapturedAt(String capturedAt) {
  final date = DateTime.parse(capturedAt);
  return DateTime.fromMillisecondsSinceEpoch(
    date.millisecondsSinceEpoch,
    isUtc: true,
  ).toIso8601String();
}
