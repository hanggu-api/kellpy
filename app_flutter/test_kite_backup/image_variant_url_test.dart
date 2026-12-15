import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:flowai/constants/api_config.dart';
import 'package:flowai/utils/image_variant_url.dart';

void main() {
  test('bounds decode dimensions by layout, density, and cache limits', () {
    final size = imageDecodeSize(
      constraints: const BoxConstraints.tightFor(width: 100, height: 64),
      devicePixelRatio: 3,
      cacheWidth: 320,
    );

    expect(size.width, 320);
    expect(size.height, 240);
  });

  test('adds bounded variants only to supported app image routes', () {
    const imageId = '123e4567-e89b-12d3-a456-426614174000';
    final source = '${ApiConfig.baseUrl}/store-images/$imageId?token=abc';
    final result = Uri.parse(
      imageVariantUrl(
        source,
        size: const ImageDecodeSize(width: 640, height: 480),
        fit: BoxFit.cover,
        quality: 60,
      ),
    );

    expect(result.queryParameters, {
      'token': 'abc',
      'w': '640',
      'h': '480',
      'q': '60',
      'fit': 'cover',
    });
  });

  test('does not rewrite external or unsupported image URLs', () {
    const size = ImageDecodeSize(width: 320);

    expect(
      imageVariantUrl(
        'https://images.example.test/photo.jpg',
        size: size,
        fit: BoxFit.contain,
        quality: 60,
      ),
      'https://images.example.test/photo.jpg',
    );
    expect(
      imageVariantUrl(
        '${ApiConfig.baseUrl}/profile/photo.jpg',
        size: size,
        fit: BoxFit.contain,
        quality: 60,
      ),
      '${ApiConfig.baseUrl}/profile/photo.jpg',
    );
  });
}
