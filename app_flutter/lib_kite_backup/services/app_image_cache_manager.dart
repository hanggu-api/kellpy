import 'package:flutter/painting.dart';
import 'package:flutter_cache_manager/flutter_cache_manager.dart';

class AppImageCacheManager extends CacheManager with ImageCacheManager {
  AppImageCacheManager._()
    : super(
        Config(
          'flowai-app-images-v1',
          stalePeriod: const Duration(days: 7),
          maxNrOfCacheObjects: 180,
        ),
      );

  static final AppImageCacheManager instance = AppImageCacheManager._();
}

void configureAppImageCache() {
  PaintingBinding.instance.imageCache
    ..maximumSize = 100
    ..maximumSizeBytes = 48 * 1024 * 1024;
}
