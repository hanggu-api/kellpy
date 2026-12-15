import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:image_picker/image_picker.dart';

import 'package:flowai/services/driver_social_api.dart';
import 'package:flowai/services/provider_api.dart';

class _SocialApiTestClient extends http.BaseClient {
  final requests = <({String method, String path, String? body})>[];

  @override
  Future<http.StreamedResponse> send(http.BaseRequest request) async {
    final requestBytes = await request.finalize().toBytes();
    final path = request.url.path;
    final isJson = request.headers.entries.any(
      (header) =>
          header.key.toLowerCase() == 'content-type' &&
          header.value == 'application/json',
    );
    final requestBody = isJson ? utf8.decode(requestBytes) : null;
    requests.add((method: request.method, path: path, body: requestBody));

    final (statusCode, responseBody) = switch ((request.method, path)) {
      ('POST', _) when path.endsWith('/driver-network/media') => (
        201,
        '{"id":"media-id","uploadPath":"/driver-network/media/upload"}',
      ),
      ('PUT', _) when path.endsWith('/driver-network/media/upload') => (
        204,
        '',
      ),
      ('POST', _) when path.endsWith('/driver-network/feed') => (
        400,
        '{"error":"Falha ao criar publicação."}',
      ),
      ('DELETE', _) when path.endsWith('/driver-network/media/media-id') => (
        204,
        '',
      ),
      _ => (500, '{"error":"Requisição inesperada."}'),
    };

    return http.StreamedResponse(
      Stream.value(utf8.encode(responseBody)),
      statusCode,
    );
  }
}

void main() {
  test('removes uploaded post images when post creation fails', () async {
    final client = _SocialApiTestClient();
    final api = DriverSocialApi(
      ProviderApi(token: () => 'test-token', client: client),
    );

    await expectLater(
      api.createPost(
        text: 'Publicação de teste',
        images: [
          XFile.fromData(
            Uint8List.fromList([1, 2, 3]),
            name: 'photo.png',
            mimeType: 'image/png',
          ),
        ],
      ),
      throwsA(isA<Exception>()),
    );

    expect(
      client.requests.any(
        (request) =>
            request.method == 'DELETE' &&
            request.path.endsWith('/driver-network/media/media-id'),
      ),
      isTrue,
    );
  });

  test('uploads recorded audio and includes its id in the post', () async {
    final client = _SocialApiTestClient();
    final api = DriverSocialApi(
      ProviderApi(token: () => 'test-token', client: client),
    );
    final audioFile = File(
      '${Directory.systemTemp.path}/driver-social-audio-test.m4a',
    );
    await audioFile.writeAsBytes([1, 2, 3]);

    try {
      await expectLater(
        api.createPost(
          text: 'Publicação com áudio',
          images: const [],
          audioPath: audioFile.path,
        ),
        throwsA(isA<Exception>()),
      );
    } finally {
      await audioFile.delete();
    }

    final createMediaRequest = client.requests.firstWhere(
      (request) =>
          request.method == 'POST' &&
          request.path.endsWith('/driver-network/media'),
    );
    expect(jsonDecode(createMediaRequest.body!)['mediaType'], 'AUDIO');
    final postRequest = client.requests.firstWhere(
      (request) =>
          request.method == 'POST' &&
          request.path.endsWith('/driver-network/feed'),
    );
    expect(jsonDecode(postRequest.body!)['audioId'], 'media-id');
  });

  test('rejects more than ten photos before uploading', () async {
    final client = _SocialApiTestClient();
    final api = DriverSocialApi(
      ProviderApi(token: () => 'test-token', client: client),
    );
    final images = List.generate(
      11,
      (index) => XFile.fromData(
        Uint8List.fromList([index]),
        name: 'photo-$index.png',
        mimeType: 'image/png',
      ),
    );

    await expectLater(
      api.createPost(text: 'Carrossel', images: images),
      throwsA(isA<FormatException>()),
    );
    expect(client.requests, isEmpty);
  });

  test('includes explicit location coordinates in post creation', () async {
    final client = _SocialApiTestClient();
    final api = DriverSocialApi(
      ProviderApi(token: () => 'test-token', client: client),
    );

    await expectLater(
      api.createPost(
        text: '',
        images: const [],
        locationLat: -5.526,
        locationLng: -47.479,
      ),
      throwsA(isA<Exception>()),
    );

    final postRequest = client.requests.firstWhere(
      (request) =>
          request.method == 'POST' &&
          request.path.endsWith('/driver-network/feed'),
    );
    expect(jsonDecode(postRequest.body!), {
      'text': '',
      'photoIds': <String>[],
      'locationLat': -5.526,
      'locationLng': -47.479,
    });
  });

  test('rejects incomplete or non-finite location coordinates', () async {
    final api = DriverSocialApi(
      ProviderApi(token: () => 'test-token', client: _SocialApiTestClient()),
    );

    await expectLater(
      api.createPost(text: 'Publicação', images: const [], locationLat: -5.526),
      throwsA(isA<FormatException>()),
    );
    await expectLater(
      api.createPost(
        text: 'Publicação',
        images: const [],
        locationLat: double.nan,
        locationLng: -47.479,
      ),
      throwsA(isA<FormatException>()),
    );
  });
}
