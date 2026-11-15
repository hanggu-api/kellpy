import 'dart:io' show Directory, File;

import 'package:flutter/foundation.dart' show kIsWeb;
import 'package:flutter/widgets.dart';
import 'package:flutter_map/flutter_map.dart';
import 'package:path/path.dart' as p;
import 'package:path_provider/path_provider.dart';

/// Cache de tiles offline para o mapa do app.
///
/// Guarda tiles em disco (não em memória) para que o mapa continue
/// visível quando o celular perde a conexão, focando na região
/// de **Imperatriz (±50 km)**, conforme [regionKey].
///
/// Usa a mesma convenção de diretório do [FlutterTileCache]
/// (`{cacheDir}/{hash}/{z}/{x}/{y}.png`) para ser compatível
/// com [tileCache] de [flutter_map].
class OfflineTileCache {
  /// Chave do hectare da região (definida em [Imperatriz]).
  static const regionKey = 'imperatriz-50km';

  /// Centro da região em graus.
  static const double centerLat = -5.2911702;
  static const double centerLng = -47.5528533;

  /// Raio da região em quilômetros.
  static const double radiusKm = 50;

  static String _baseDir = '';

  static Future<void> preload({String styleKey = 'default'}) async {
    await initialize(styleKey: styleKey);
    if (_baseDir.isEmpty) return;
    try {
      await Directory(_baseDir).create(recursive: true);
    } catch (_) {
      // Silencioso: o cache será usado caso exista.
    }
  }

  static String get baseDir => _baseDir;

  static Future<String> initialize({String styleKey = 'default'}) async {
    if (_baseDir.isNotEmpty) return _baseDir;
    // Web uses the browser's HTTP cache; path_provider and dart:io are native-only.
    if (kIsWeb) return '';
    _baseDir = await _cacheDir(styleKey);
    return _baseDir;
  }

  static Future<String> _cacheDir(String styleKey) async {
    final appDoc = await getApplicationDocumentsDirectory();
    final safeStyleKey = styleKey.replaceAll(RegExp(r'[^A-Za-z0-9_-]'), '_');
    return p.join(appDoc.path, 'flowai', 'tiles', regionKey, safeStyleKey);
  }

  static bool hasTile(int z, int x, int y) {
    if (_baseDir.isEmpty) return false;
    return File(tilePathSync(z, x, y)).existsSync();
  }

  static String tilePathSync(int z, int x, int y) =>
      p.join(_baseDir, '$z', '$x', '$y.png');

  /// Retorna o caminho local de um tile para o dado zoom e tile.
  static Future<String> tilePath(
    int z,
    int x,
    int y, {
    String styleKey = 'default',
  }) async =>
      p.join(await initialize(styleKey: styleKey), '$z', '$x', '$y.png');
}

class OfflineAwareTileProvider extends TileProvider {
  OfflineAwareTileProvider({required this.baseDir});

  final String baseDir;

  @override
  ImageProvider getImage(TileCoordinates coordinates, TileLayer options) {
    final remoteUrl = getTileUrl(coordinates, options);

    if (baseDir.isEmpty) {
      return NetworkImage(remoteUrl);
    }

    final localFile = File(
      p.join(
        baseDir,
        '${coordinates.z}',
        '${coordinates.x}',
        '${coordinates.y}.png',
      ),
    );
    if (localFile.existsSync()) {
      return FileImage(localFile);
    }

    return NetworkImage(remoteUrl);
  }
}
