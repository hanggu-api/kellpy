import 'package:connectivity_plus/connectivity_plus.dart';
import 'package:flutter/services.dart';

import '../utils/app_logger.dart';

class ImageNetworkProfile {
  ImageNetworkProfile._();

  static final ImageNetworkProfile instance = ImageNetworkProfile._();
  static const _slowThroughputBytesPerSecond = 45 * 1024;
  static const _fastThroughputBytesPerSecond = 180 * 1024;
  static const _minimumSampleBytes = 32 * 1024;
  static const _slowProfileDuration = Duration(minutes: 3);

  DateTime? _slowUntil;
  bool _mobileConnection = true;
  bool _initialized = false;
  int _fastSamples = 0;

  bool get prefersLowData =>
      _mobileConnection || (_slowUntil?.isAfter(DateTime.now()) ?? false);

  int get imageQuality => prefersLowData ? 60 : 78;

  Future<void> initialize() async {
    if (_initialized) return;
    _initialized = true;

    final connectivity = Connectivity();
    try {
      _applyConnectivity(await connectivity.checkConnectivity());
      connectivity.onConnectivityChanged.listen(
        _applyConnectivity,
        onError: (Object error, StackTrace stackTrace) {
          AppLogger.warn(
            'ImageNetworkProfile',
            'Falha ao acompanhar a conexão para imagens.',
            error: error,
            stack: stackTrace,
          );
        },
      );
    } on MissingPluginException catch (error, stackTrace) {
      AppLogger.warn(
        'ImageNetworkProfile',
        'Detecção de conexão indisponível; usando perfil econômico.',
        error: error,
        stack: stackTrace,
      );
    } on PlatformException catch (error, stackTrace) {
      AppLogger.warn(
        'ImageNetworkProfile',
        'Falha ao detectar a conexão; usando perfil econômico.',
        error: error,
        stack: stackTrace,
      );
    }
  }

  void recordTransfer({required int bytes, required Duration elapsed}) {
    if (bytes < _minimumSampleBytes ||
        elapsed < const Duration(milliseconds: 200)) {
      return;
    }

    final bytesPerSecond = bytes / elapsed.inMilliseconds * 1000;
    if (bytesPerSecond < _slowThroughputBytesPerSecond) {
      _slowUntil = DateTime.now().add(_slowProfileDuration);
      _fastSamples = 0;
    } else if (bytesPerSecond > _fastThroughputBytesPerSecond) {
      _fastSamples++;
      if (_fastSamples >= 2) {
        _slowUntil = null;
        _fastSamples = 0;
      }
    }
  }

  void _applyConnectivity(List<ConnectivityResult> results) {
    final hasUnmeteredConnection =
        results.contains(ConnectivityResult.wifi) ||
        results.contains(ConnectivityResult.ethernet);
    _mobileConnection =
        results.contains(ConnectivityResult.mobile) || !hasUnmeteredConnection;
  }
}
