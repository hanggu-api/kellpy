import 'dart:developer' as dev;
import 'package:flutter/foundation.dart' show kReleaseMode;

/// Níveis de log em ordem crescente de severidade.
enum LogLevel { debug, info, warn, error }

/// Logger centralizado do app.
///
/// O nível mínimo é controlado via dart-define:
///   flutter run --dart-define=LOG_LEVEL=debug   (padrão em debug)
///   flutter build web --dart-define=LOG_LEVEL=info
///
/// Em RELEASE o padrão é `error` e o `print()` é desativado — assim nenhum
/// dado de requisição (rotas, coordenadas, ids) vaza no logcat da Play Store.
/// É possível forçar mais verbosidade em release apenas com
/// --dart-define=LOG_LEVEL=warn, para diagnóstico pontual de um build.
class AppLogger {
  static const String _levelEnv = String.fromEnvironment(
    'LOG_LEVEL',
    defaultValue: 'debug',
  );

  static LogLevel get minLevel {
    // Em release, sem dart-define explícito, só erro aparece.
    if (kReleaseMode && _levelEnv == 'debug') return LogLevel.error;
    switch (_levelEnv.toLowerCase()) {
      case 'info':
        return LogLevel.info;
      case 'warn':
      case 'warning':
        return LogLevel.warn;
      case 'error':
        return LogLevel.error;
      default:
        return LogLevel.debug;
    }
  }

  static bool get isVerbose => minLevel == LogLevel.debug;

  static void _emit(
    LogLevel level,
    String name,
    String message, {
    Object? error,
    StackTrace? stack,
  }) {
    if (level.index < minLevel.index) return;
    final prefix = switch (level) {
      LogLevel.debug => '🔍 DEBUG',
      LogLevel.info => 'ℹ️  INFO',
      LogLevel.warn => '⚠️  WARN',
      LogLevel.error => '❌ ERROR',
    };
    final ts = DateTime.now().toIso8601String();
    var line = '$prefix [$name] $message';
    if (error != null) line += ' | error: $error';
    if (stack != null && isVerbose) line += '\n$stack';
    dev.log('[$ts] $line', name: 'UberApp', level: level.index * 300);
    // print() só em debug: em release o dev.log já vai para o logcat com
    // o nível correto, e print() duplicaria tudo no stdout do dispositivo.
    if (!kReleaseMode) {
      // ignore: avoid_print
      print('[$ts] $line');
    }
  }

  static void debug(
    String name,
    String message, {
    Object? error,
    StackTrace? stack,
  }) => _emit(LogLevel.debug, name, message, error: error, stack: stack);

  static void info(
    String name,
    String message, {
    Object? error,
    StackTrace? stack,
  }) => _emit(LogLevel.info, name, message, error: error, stack: stack);

  static void warn(
    String name,
    String message, {
    Object? error,
    StackTrace? stack,
  }) => _emit(LogLevel.warn, name, message, error: error, stack: stack);

  static void error(
    String name,
    String message, {
    Object? error,
    StackTrace? stack,
  }) => _emit(LogLevel.error, name, message, error: error, stack: stack);

  /// Mede a latência de uma operação assíncrona e loga o resultado.
  static Future<T> timed<T>(
    String name,
    String operation,
    Future<T> Function() fn,
  ) async {
    final sw = Stopwatch()..start();
    try {
      final result = await fn();
      sw.stop();
      debug(name, '$operation ✓ (${sw.elapsedMilliseconds}ms)');
      return result;
    } catch (e, s) {
      sw.stop();
      error(
        name,
        '$operation ✗ FALHOU (${sw.elapsedMilliseconds}ms)',
        error: e,
        stack: s,
      );
      rethrow;
    }
  }
}
