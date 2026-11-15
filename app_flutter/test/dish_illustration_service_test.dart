import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:flowai/services/dish_illustration_service.dart';

void main() {
  test(
    'queries the Cloudflare endpoint and reuses cached search results',
    () async {
      final requests = <http.Request>[];
      final service = DishIllustrationService(
        client: MockClient((request) async {
          requests.add(request);
          return http.Response(
            jsonEncode({
              'images': [
                {
                  'imageUrl': 'https://upload.wikimedia.org/fries.jpg',
                  'title': 'Batata frita',
                  'artist': 'Autor',
                  'license': 'CC BY 4.0',
                  'licenseUrl': 'https://creativecommons.org/licenses/by/4.0/',
                  'sourceUrl':
                      'https://commons.wikimedia.org/wiki/File:Batata_frita.jpg',
                },
              ],
            }),
            200,
          );
        }),
      );

      final first = await service.search(
        name: ' Batata frita ',
        category: 'Lanches',
      );
      final second = await service.search(
        name: 'batata frita',
        category: 'lanches',
      );

      expect(first, hasLength(1));
      expect(first.single.artist, 'Autor');
      expect(second.single.sourceUrl, first.single.sourceUrl);
      expect(requests, hasLength(1));
      expect(requests.single.url.path, '/api/v1/dish-illustrations');
      expect(requests.single.url.queryParameters, {
        'name': 'Batata frita',
        'category': 'Lanches',
      });
    },
  );

  test('does not request images for names that are too short', () async {
    final service = DishIllustrationService(
      client: MockClient((_) async => http.Response('{}', 200)),
    );

    expect(await service.search(name: 'x'), isEmpty);
  });

  test('rejects invalid URLs in image search responses', () async {
    final service = DishIllustrationService(
      client: MockClient(
        (_) async => http.Response(
          jsonEncode({
            'images': [
              {
                'imageUrl': 'javascript:alert(1)',
                'title': 'Invalid',
                'artist': 'Autor',
                'license': 'CC BY 4.0',
                'licenseUrl': 'https://creativecommons.org/licenses/by/4.0/',
                'sourceUrl': 'https://commons.wikimedia.org/wiki/File:Invalid',
              },
            ],
          }),
          200,
        ),
      ),
    );

    expect(
      service.search(name: 'Prato válido'),
      throwsA(isA<FormatException>()),
    );
  });

  test('reports failed Cloudflare search requests', () async {
    final service = DishIllustrationService(
      client: MockClient((_) async => http.Response('{}', 503)),
    );

    expect(
      service.search(name: 'Prato válido'),
      throwsA(isA<DishIllustrationException>()),
    );
  });
}
