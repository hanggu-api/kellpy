import 'dart:typed_data';

import 'package:flowai/modules/media/media_upload_service.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;

class _UploadClient extends http.BaseClient {
  http.BaseRequest? request;
  List<int> receivedBytes = [];

  @override
  Future<http.StreamedResponse> send(http.BaseRequest request) async {
    this.request = request;
    receivedBytes = await request.finalize().fold<List<int>>(
      [],
      (bytes, chunk) => bytes..addAll(chunk),
    );
    return http.StreamedResponse(const Stream<List<int>>.empty(), 201);
  }
}

void main() {
  test('sends an allowed file once and reports its progress', () async {
    final client = _UploadClient();
    final progress = <int>[];

    await MediaUploadService(client).put(
      url: Uri.parse('https://upload.example.test/media'),
      file: MediaUploadFile(
        contentType: 'image/jpeg',
        sizeBytes: 3,
        bytes: Stream.value(Uint8List.fromList([1, 2, 3])),
      ),
      policy: const MediaUploadPolicy(
        allowedContentTypes: {'image/jpeg'},
        maxBytes: 4,
      ),
      headers: const {'Authorization': 'Bearer test'},
      onProgress: (sent, _) => progress.add(sent),
    );

    expect(client.request?.headers['Authorization'], 'Bearer test');
    expect(client.request?.headers['Content-Type'], 'image/jpeg');
    expect(client.receivedBytes, [1, 2, 3]);
    expect(progress, [3]);
  });

  test('rejects invalid media before a request starts', () async {
    final client = _UploadClient();

    await expectLater(
      MediaUploadService(client).put(
        url: Uri.parse('https://upload.example.test/media'),
        file: MediaUploadFile(
          contentType: 'video/mp4',
          sizeBytes: 5,
          bytes: const Stream.empty(),
        ),
        policy: const MediaUploadPolicy(
          allowedContentTypes: {'image/jpeg'},
          maxBytes: 4,
        ),
      ),
      throwsFormatException,
    );
    expect(client.request, isNull);
  });
}
