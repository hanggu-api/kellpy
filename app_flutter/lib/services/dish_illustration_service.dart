import 'dart:async';
import 'dart:convert';

import 'package:http/http.dart' as http;

import '../constants/api_config.dart';

class DishIllustrationImage {
  const DishIllustrationImage({
    this.pageId,
    required this.imageUrl,
    required this.title,
    required this.artist,
    required this.license,
    required this.licenseUrl,
    required this.sourceUrl,
  });

  final int? pageId;
  final String imageUrl;
  final String title;
  final String artist;
  final String license;
  final String licenseUrl;
  final String sourceUrl;

  factory DishIllustrationImage.fromJson(Map<String, dynamic> json) =>
      DishIllustrationImage(
        pageId: _optionalPositiveInteger(json['pageId']),
        imageUrl: _requiredHttpUrl(json['imageUrl'], 'imageUrl'),
        title: _optionalString(json['title']),
        artist: _optionalString(json['artist']),
        license: _optionalString(json['license']),
        licenseUrl: _optionalString(json['licenseUrl']),
        sourceUrl: _requiredHttpUrl(json['sourceUrl'], 'sourceUrl'),
      );
}

class DishIllustrationException implements Exception {
  const DishIllustrationException(this.message);

  final String message;

  @override
  String toString() => message;
}

class DishIllustrationService {
  DishIllustrationService({http.Client? client})
    : _client = client ?? http.Client(),
      _ownsClient = client == null;

  static final DishIllustrationService instance = DishIllustrationService();

  final http.Client _client;
  final bool _ownsClient;
  final Map<String, _CachedIllustrations> _cache = {};
  final Map<String, Future<List<DishIllustrationImage>>> _inFlight = {};

  Future<List<DishIllustrationImage>> search({
    required String name,
    String? category,
  }) async {
    final trimmedName = name.trim();
    final trimmedCategory = category?.trim() ?? '';
    if (trimmedName.length < 2 || trimmedName.length > 120) {
      return const [];
    }

    final cacheKey =
        '${trimmedName.toLowerCase()}|${trimmedCategory.toLowerCase()}';
    final cached = _cache[cacheKey];
    if (cached != null && cached.expiresAt.isAfter(DateTime.now())) {
      return cached.images;
    }
    if (cached != null) _cache.remove(cacheKey);

    final existingRequest = _inFlight[cacheKey];
    if (existingRequest != null) return existingRequest;

    final request = _fetch(name: trimmedName, category: trimmedCategory);
    _inFlight[cacheKey] = request;
    try {
      final images = await request;
      _cache[cacheKey] = _CachedIllustrations(
        images: images,
        expiresAt: DateTime.now().add(
          images.isEmpty
              ? const Duration(minutes: 10)
              : const Duration(days: 30),
        ),
      );
      if (_cache.length > 200) _cache.remove(_cache.keys.first);
      return images;
    } finally {
      _inFlight.remove(cacheKey);
    }
  }

  Future<List<DishIllustrationImage>> _fetch({
    required String name,
    required String category,
  }) async {
    final uri = Uri.parse('${ApiConfig.storeApiBaseUrl}/dish-illustrations')
        .replace(
          queryParameters: {
            'name': name,
            if (category.isNotEmpty) 'category': category,
          },
        );
    final response = await _client
        .get(uri, headers: const {'Accept': 'application/json'})
        .timeout(const Duration(seconds: 9));
    if (response.statusCode != 200) {
      throw DishIllustrationException(
        'A busca de imagens respondeu com HTTP ${response.statusCode}.',
      );
    }

    final decoded = jsonDecode(response.body);
    if (decoded is! Map || decoded['images'] is! List) {
      throw const FormatException(
        'Resposta inválida ao buscar imagens ilustrativas.',
      );
    }
    return (decoded['images'] as List)
        .whereType<Map>()
        .map(
          (image) =>
              DishIllustrationImage.fromJson(Map<String, dynamic>.from(image)),
        )
        .toList(growable: false);
  }

  void close() {
    if (_ownsClient) _client.close();
  }
}

class _CachedIllustrations {
  const _CachedIllustrations({required this.images, required this.expiresAt});

  final List<DishIllustrationImage> images;
  final DateTime expiresAt;
}

String _requiredHttpUrl(Object? value, String field) {
  if (value is String) {
    final uri = Uri.tryParse(value);
    if (uri != null &&
        uri.hasAuthority &&
        uri.host.isNotEmpty &&
        {'http', 'https'}.contains(uri.scheme.toLowerCase())) {
      return uri.toString();
    }
  }
  throw FormatException('URL inválida em $field.');
}

String _optionalString(Object? value) => value is String ? value.trim() : '';

int? _optionalPositiveInteger(Object? value) {
  if (value == null) return null;
  if (value is num &&
      value.isFinite &&
      value > 0 &&
      value == value.roundToDouble()) {
    return value.toInt();
  }
  throw const FormatException('Identificador inválido para imagem do Commons.');
}
