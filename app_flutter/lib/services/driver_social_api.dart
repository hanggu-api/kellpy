import 'dart:io';

import 'package:image_picker/image_picker.dart';

import 'provider_api.dart';

typedef DriverSocialJson = Map<String, dynamic>;

class DriverSocialApi {
  DriverSocialApi(this._api);

  final ProviderApi _api;
  ProviderApi get providerApi => _api;

  Future<List<DriverSocialJson>> _list(String path, {String? key}) async {
    final response = await _api.request('GET', path);
    final value = key == null ? response : _map(response)[key];
    if (value is! List) {
      throw const FormatException('Resposta inválida da rede de motoristas.');
    }
    return value.map(_map).toList(growable: false);
  }

  DriverSocialJson _map(dynamic value) {
    if (value is Map<String, dynamic>) return value;
    if (value is Map) {
      return value.map((key, item) => MapEntry(key.toString(), item));
    }
    throw const FormatException('Registro inválido da rede de motoristas.');
  }

  Future<List<DriverSocialJson>> feed() =>
      _list('/driver-network/feed', key: 'posts');

  Future<List<DriverSocialJson>> stories({String? providerId}) => _list(
    '/driver-network/stories${providerId == null ? '' : '/$providerId'}',
    key: 'stories',
  );

  Future<List<DriverSocialJson>> comments(String postId) =>
      _list('/driver-network/feed/$postId/comments', key: 'comments');

  Future<DriverSocialJson> like(String postId) async =>
      _map(await _api.request('POST', '/driver-network/feed/$postId/like'));

  Future<void> addComment(String postId, String body) async {
    await _api.request('POST', '/driver-network/feed/$postId/comments', {
      'body': body,
    });
  }

  Future<void> createPost({
    required String text,
    required List<XFile> images,
    String? audioPath,
    double? locationLat,
    double? locationLng,
  }) async {
    if (images.length > 10) {
      throw const FormatException('Escolha no máximo 10 fotos.');
    }
    final hasLocation = locationLat != null || locationLng != null;
    if (hasLocation &&
        (locationLat == null ||
            locationLng == null ||
            !locationLat.isFinite ||
            !locationLng.isFinite ||
            locationLat < -90 ||
            locationLat > 90 ||
            locationLng < -180 ||
            locationLng > 180)) {
      throw const FormatException('A localização da publicação é inválida.');
    }
    final uploadedMediaIds = <String>[];
    final photoIds = <String>[];
    try {
      for (final image in images) {
        final id = await uploadImage(image);
        photoIds.add(id);
        uploadedMediaIds.add(id);
      }
      final audioId = audioPath == null ? null : await _uploadAudio(audioPath);
      if (audioId != null) uploadedMediaIds.add(audioId);
      final postBody = <String, dynamic>{'text': text, 'photoIds': photoIds};
      if (audioId != null) postBody['audioId'] = audioId;
      if (hasLocation) {
        postBody
          ..['locationLat'] = locationLat
          ..['locationLng'] = locationLng;
      }
      await _api.request('POST', '/driver-network/feed', postBody);
    } catch (error) {
      await _discardMedia(uploadedMediaIds, error);
      rethrow;
    }
  }

  Future<String> _uploadAudio(String audioPath) async {
    final bytes = await File(audioPath).readAsBytes();
    if (bytes.length > 20 * 1024 * 1024) {
      throw const FormatException('O áudio deve ter no máximo 20 MB.');
    }
    final reservation = _map(
      await _api.request('POST', '/driver-network/media', {
        'mediaType': 'AUDIO',
        'contentType': 'audio/mp4',
        'sizeBytes': bytes.length,
      }),
    );
    final id = reservation['id'];
    final uploadPath = reservation['uploadPath'];
    if (id is! String || uploadPath is! String) {
      throw const FormatException('Não foi possível iniciar o envio do áudio.');
    }
    try {
      await _api.uploadBytes(uploadPath, bytes, contentType: 'audio/mp4');
    } catch (error) {
      await _discardMedia([id], error);
      rethrow;
    }
    return id;
  }

  Future<void> createTextStory({
    required String content,
    required String bgColor,
  }) async {
    await _api.request('POST', '/driver-network/stories', {
      'type': 'text',
      'content': content,
      'bgColor': bgColor,
    });
  }

  Future<void> createImageStory({
    required String content,
    required String bgColor,
    required XFile image,
  }) async {
    final mediaId = await uploadImage(image);
    try {
      await _api.request('POST', '/driver-network/stories', {
        'type': 'image',
        'content': content,
        'bgColor': bgColor,
        'mediaId': mediaId,
      });
    } catch (error) {
      await _discardMedia([mediaId], error);
      rethrow;
    }
  }

  Future<String> uploadImage(XFile image) async {
    final contentType = _imageContentType(image);
    final bytes = await image.readAsBytes();
    if (bytes.length > 10 * 1024 * 1024) {
      throw const FormatException('A imagem deve ter no máximo 10 MB.');
    }
    final reservation = _map(
      await _api.request('POST', '/driver-network/media', {
        'mediaType': 'IMAGE',
        'contentType': contentType,
        'sizeBytes': bytes.length,
      }),
    );
    final id = reservation['id'];
    final uploadPath = reservation['uploadPath'];
    if (id is! String || uploadPath is! String) {
      throw const FormatException(
        'Não foi possível iniciar o envio da imagem.',
      );
    }
    try {
      await _api.uploadBytes(uploadPath, bytes, contentType: contentType);
    } catch (error) {
      await _discardMedia([id], error);
      rethrow;
    }
    return id;
  }

  Future<void> _discardMedia(
    List<String> mediaIds,
    Object originalError,
  ) async {
    final cleanupErrors = <String>[];
    for (final id in mediaIds) {
      try {
        await _api.request('DELETE', '/driver-network/media/$id');
      } catch (error) {
        cleanupErrors.add(error.toString());
      }
    }
    if (cleanupErrors.isNotEmpty) {
      throw Exception(
        '$originalError. Não foi possível remover toda mídia não utilizada: '
        '${cleanupErrors.join('; ')}',
      );
    }
  }

  String _imageContentType(XFile image) {
    final name = image.name.toLowerCase();
    final mimeType = image.mimeType?.toLowerCase();
    if (name.endsWith('.png') || mimeType == 'image/png') return 'image/png';
    if (name.endsWith('.webp') || mimeType == 'image/webp') {
      return 'image/webp';
    }
    if (name.endsWith('.jpg') ||
        name.endsWith('.jpeg') ||
        mimeType == 'image/jpeg') {
      return 'image/jpeg';
    }
    throw const FormatException('Use uma imagem JPG, PNG ou WebP.');
  }

  Future<DriverSocialJson> connections() async =>
      _map(await _api.request('GET', '/driver-network/connections'));

  Future<List<DriverSocialJson>> searchDrivers(String query) => _list(
    '/driver-network/drivers/search?q=${Uri.encodeQueryComponent(query)}',
  );

  Future<void> inviteDriver(String providerId) async {
    await _api.request('POST', '/driver-network/connections', {
      'providerId': providerId,
    });
  }

  Future<void> respondConnection(String id, {required bool accept}) async {
    await _api.request('POST', '/driver-network/connections/$id/respond', {
      'accept': accept,
    });
  }

  Future<void> removeConnection(String id) async {
    await _api.request('DELETE', '/driver-network/connections/$id');
  }

  Future<List<DriverSocialJson>> conversations() =>
      _list('/driver-network/conversations', key: 'conversations');

  Future<String> createConversation(String providerId) async {
    final response = _map(
      await _api.request('POST', '/driver-network/conversations', {
        'providerId': providerId,
      }),
    );
    final id = response['id'];
    if (id is! String) {
      throw const FormatException('Não foi possível abrir a conversa.');
    }
    return id;
  }

  Future<List<DriverSocialJson>> directMessages(String conversationId) => _list(
    '/driver-network/conversations/$conversationId/messages',
    key: 'messages',
  );

  Future<void> sendDirectMessage(String conversationId, String body) async {
    await _api.request(
      'POST',
      '/driver-network/conversations/$conversationId/messages',
      {'kind': 'TEXT', 'body': body},
    );
  }

  Future<List<DriverSocialJson>> groups() =>
      _list('/driver-network/groups', key: 'groups');

  Future<void> createGroup({
    required String name,
    required String description,
    required bool isPrivate,
  }) async {
    await _api.request('POST', '/driver-network/groups', {
      'name': name,
      'description': description,
      'isPrivate': isPrivate,
    });
  }

  Future<void> inviteToGroup(String groupId, String providerId) async {
    await _api.request('POST', '/driver-network/groups/$groupId/invites', {
      'providerId': providerId,
    });
  }

  Future<void> joinGroup(String groupId) async {
    await _api.request('POST', '/driver-network/groups/$groupId/join');
  }

  Future<void> leaveGroup(String groupId) async {
    await _api.request('DELETE', '/driver-network/groups/$groupId/members/me');
  }

  Future<void> respondGroupInvite(
    String groupId,
    String inviteId, {
    required bool accept,
  }) async {
    await _api.request(
      'POST',
      '/driver-network/groups/$groupId/invites/$inviteId/respond',
      {'accept': accept},
    );
  }

  Future<List<DriverSocialJson>> groupMessages(String groupId) =>
      _list('/driver-network/groups/$groupId/messages', key: 'messages');

  Future<void> sendGroupMessage(String groupId, String body) async {
    await _api.request('POST', '/driver-network/groups/$groupId/messages', {
      'kind': 'TEXT',
      'body': body,
    });
  }
}
