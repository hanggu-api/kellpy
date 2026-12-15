import 'dart:async';

import 'package:http/http.dart' as http;

class MediaUploadFile {
  const MediaUploadFile({
    required this.contentType,
    required this.sizeBytes,
    required this.bytes,
  });

  final String contentType;
  final int sizeBytes;
  final Stream<List<int>> bytes;
}

class MediaUploadPolicy {
  const MediaUploadPolicy({
    required this.allowedContentTypes,
    required this.maxBytes,
  });

  final Set<String> allowedContentTypes;
  final int maxBytes;

  void validate(MediaUploadFile file) {
    if (file.sizeBytes <= 0) {
      throw const FormatException('O arquivo selecionado está vazio.');
    }
    if (file.sizeBytes > maxBytes) {
      throw FormatException(
        'O arquivo deve ter no máximo ${maxBytes ~/ 1024 ~/ 1024} MB.',
      );
    }
    if (!allowedContentTypes.contains(file.contentType)) {
      throw const FormatException('Este tipo de arquivo não é permitido.');
    }
  }
}

typedef MediaUploadProgress = void Function(int transferredBytes, int totalBytes);

class MediaUploadService {
  const MediaUploadService(this._client);

  final http.Client _client;

  Future<void> putStream({
    required Uri url,
    required int sizeBytes,
    required String contentType,
    required Stream<List<int>> bytes,
    Map<String, String> headers = const {},
    MediaUploadProgress? onProgress,
  }) async {
    if (sizeBytes <= 0) {
      throw const FormatException('O trecho selecionado está vazio.');
    }
    final request = http.StreamedRequest('PUT', url)
      ..contentLength = sizeBytes
      ..headers.addAll(headers)
      ..headers['Content-Type'] = contentType;
    var transferredBytes = 0;
    final responseFuture = _client.send(request).timeout(
      const Duration(minutes: 5),
    );
    await request.sink.addStream(bytes.map((chunk) {
      transferredBytes += chunk.length;
      onProgress?.call(transferredBytes, sizeBytes);
      return chunk;
    }));
    await request.sink.close();
    final response = await responseFuture;
    if (response.statusCode < 200 || response.statusCode >= 300) {
      final body = await response.stream.bytesToString();
      throw http.ClientException(
        body.isEmpty
            ? 'Falha ao enviar trecho (${response.statusCode}).'
            : body,
        url,
      );
    }
    await response.stream.drain();
  }

  Future<http.StreamedResponse> upload({
    required Uri url,
    required MediaUploadFile file,
    required MediaUploadPolicy policy,
    Map<String, String> headers = const {},
    MediaUploadProgress? onProgress,
  }) async {
    policy.validate(file);
    final request = http.StreamedRequest('PUT', url)
      ..contentLength = file.sizeBytes
      ..headers.addAll(headers)
      ..headers['Content-Type'] = file.contentType;
    var transferredBytes = 0;
    final response = _client.send(request);
    await request.sink.addStream(file.bytes.map((chunk) {
      transferredBytes += chunk.length;
      onProgress?.call(transferredBytes, file.sizeBytes);
      return chunk;
    }));
    await request.sink.close();
    return response.timeout(const Duration(seconds: 30));
  }

  Future<void> put({
    required Uri url,
    required MediaUploadFile file,
    required MediaUploadPolicy policy,
    Map<String, String> headers = const {},
    MediaUploadProgress? onProgress,
  }) async {
    final completed = await upload(
      url: url,
      file: file,
      policy: policy,
      headers: headers,
      onProgress: onProgress,
    );
    if (completed.statusCode < 200 || completed.statusCode >= 300) {
      await completed.stream.drain();
      throw Exception('Falha ao enviar arquivo (${completed.statusCode}).');
    }
    await completed.stream.drain();
  }
}
