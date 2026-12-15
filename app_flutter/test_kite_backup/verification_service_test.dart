import 'dart:convert';

import 'package:flowai/constants/api_config.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:flowai/services/verification_service.dart';

class _StreamingUploadClient extends http.BaseClient {
  bool sendStarted = false;
  int? contentLength;
  String? authorization;
  List<int> receivedBytes = [];

  @override
  Future<http.StreamedResponse> send(http.BaseRequest request) async {
    sendStarted = true;
    contentLength = request.contentLength;
    authorization = request.headers['Authorization'];
    receivedBytes = await request.finalize().fold<List<int>>(
      [],
      (collected, chunk) => collected..addAll(chunk),
    );
    return http.StreamedResponse(const Stream<List<int>>.empty(), 200);
  }
}

class _PreviewClient extends http.BaseClient {
  http.BaseRequest? request;

  @override
  Future<http.StreamedResponse> send(http.BaseRequest request) async {
    this.request = request;
    return http.StreamedResponse(
      Stream.value(
        utf8.encode('{"url":"https://private.example.test/signed"}'),
      ),
      200,
      headers: {'content-type': 'application/json'},
    );
  }
}

void main() {
  test('streams uploads with the exact signed content length', () async {
    final client = _StreamingUploadClient();
    final service = VerificationService(
      client: client,
      tokenProvider: () => 'test-session-token',
    );
    addTearDown(service.dispose);

    await service.uploadToPrivateStorage(
      uploadUrl: '${ApiConfig.baseUrl}/uploads/test-asset',
      contentType: 'video/mp4',
      sizeBytes: 3,
      bytes: (() async* {
        expect(client.sendStarted, isTrue);
        yield [1, 2, 3];
      })(),
    );

    expect(client.contentLength, 3);
    expect(client.authorization, 'Bearer test-session-token');
    expect(client.receivedBytes, [1, 2, 3]);
  });

  test(
    'does not send the session token to an external signed storage URL',
    () async {
      final client = _StreamingUploadClient();
      final service = VerificationService(
        client: client,
        tokenProvider: () => 'test-session-token',
      );
      addTearDown(service.dispose);

      await service.uploadToPrivateStorage(
        uploadUrl: 'https://storage.example.test/signed-upload',
        contentType: 'video/mp4',
        sizeBytes: 3,
        bytes: (() async* {
          yield [1, 2, 3];
        })(),
      );

      expect(client.authorization, isNull);
    },
  );

  test('parses independent identity and vehicle review states', () {
    final status = VerificationStatusInfo.fromJson({
      'configured': true,
      'status': 'APPROVED',
      'vehicleVerificationStatus': 'REJECTED',
      'vehicleVerificationRejectionReason': 'Placa ilegível',
    });

    expect(status.isApproved, isTrue);
    expect(status.isVehicleApproved, isFalse);
    expect(status.vehicleVerificationStatus, 'REJECTED');
    expect(status.vehicleVerificationRejectionReason, 'Placa ilegível');
  });

  test('preserves repeated vehicle-photo types for the upload count', () {
    final status = VerificationStatusInfo.fromJson({
      'assets': [
        {'type': 'VEHICLE_PHOTO'},
        {'type': 'VEHICLE_PHOTO'},
      ],
      'requiredAssets': ['VEHICLE_PHOTO'],
    });

    expect(status.assetTypes, ['VEHICLE_PHOTO', 'VEHICLE_PHOTO']);
    expect(status.requiredAssets, ['VEHICLE_PHOTO']);
  });

  test('requests a temporary preview URL for the selected own asset', () async {
    final client = _PreviewClient();
    final service = VerificationService(client: client);
    addTearDown(service.dispose);

    final url = await service.getAssetPreviewUrl('ID_FRONT');

    expect(url, 'https://private.example.test/signed');
    expect(
      client.request?.url.path,
      endsWith('/verification/provider/assets/ID_FRONT/url'),
    );
    expect(client.request?.method, 'GET');
  });

  test('uses the delivery-driver upload and submit routes', () async {
    final requests = <http.Request>[];
    final service = VerificationService(
      client: MockClient((request) async {
        requests.add(request);
        return http.Response(
          jsonEncode({
            if (request.method == 'POST' &&
                request.url.path.endsWith('/assets/presign'))
              'assetId': 'asset-1',
            if (request.method == 'POST' &&
                request.url.path.endsWith('/assets/presign'))
              'uploadUrl': 'https://storage.example.test/upload',
            if (request.url.path.endsWith('/submit')) 'status': 'IN_REVIEW',
          }),
          request.url.path.endsWith('/assets/presign') ? 201 : 200,
        );
      }),
      documentRole: 'delivery-driver',
    );
    addTearDown(service.dispose);

    await service.presignAsset(
      type: 'VEHICLE_PHOTO',
      contentType: 'image/jpeg',
      sizeBytes: 1024,
    );
    expect(await service.submitDocuments(), 'IN_REVIEW');

    expect(requests.map((request) => request.url.path), [
      '/api/v1/verification/delivery-driver/assets/presign',
      '/api/v1/verification/delivery-driver/submit',
    ]);
  });
}
