import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:flowai/services/verification_service.dart';

class _StreamingUploadClient extends http.BaseClient {
  bool sendStarted = false;
  int? contentLength;
  List<int> receivedBytes = [];

  @override
  Future<http.StreamedResponse> send(http.BaseRequest request) async {
    sendStarted = true;
    contentLength = request.contentLength;
    receivedBytes = await request.finalize().fold<List<int>>(
      [],
      (collected, chunk) => collected..addAll(chunk),
    );
    return http.StreamedResponse(const Stream<List<int>>.empty(), 200);
  }
}

void main() {
  test('streams uploads with the exact signed content length', () async {
    final client = _StreamingUploadClient();
    final service = VerificationService(client: client);
    addTearDown(service.dispose);

    await service.uploadToPrivateStorage(
      uploadUrl: 'https://storage.example.test/upload',
      contentType: 'video/mp4',
      sizeBytes: 3,
      bytes: (() async* {
        expect(client.sendStarted, isTrue);
        yield [1, 2, 3];
      })(),
    );

    expect(client.contentLength, 3);
    expect(client.receivedBytes, [1, 2, 3]);
  });
}
