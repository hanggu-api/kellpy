import 'package:flutter/foundation.dart' show kIsWeb;
import 'package:flutter/services.dart';

import 'verification_service.dart';

/// Ponte para o SDK nativo oficial da AWS Rekognition Face Liveness.
///
/// A captura de liveness NUNCA é substituída por uma selfie simples: ou o
/// desafio oficial (anti-spoofing) roda no dispositivo, ou o fluxo permanece
/// "pendente" com mensagem clara. Em Web/desktop não há suporte nativo.
class FaceLivenessNative {
  static const MethodChannel _channel =
      MethodChannel('com.velodireto.app/face_liveness');

  /// Indica se o desafio nativo está disponível (Android/iOS com SDK embutido).
  static Future<bool> isSupported() async {
    if (kIsWeb) return false;
    try {
      final supported = await _channel.invokeMethod<bool>('isSupported');
      return supported ?? false;
    } on MissingPluginException {
      return false;
    } on PlatformException {
      return false;
    }
  }

  /// Inicia o desafio de liveness com a sessão criada no backend (Rekognition).
  ///
  /// Lança [FaceLivenessUnavailableException] quando o SDK nativo não está
  /// configurado no app (ex.: falta de credenciais Cognito/IAM no dispositivo).
  static Future<void> start({
    required String sessionId,
    required TemporaryAwsCredentials credentials,
  }) async {
    if (kIsWeb) {
      throw const FaceLivenessUnavailableException(
        'Verificação facial por liveness está disponível apenas no app Android/iOS.',
      );
    }
    try {
      await _channel.invokeMethod<void>('start', {
        'sessionId': sessionId,
        'accessKeyId': credentials.accessKeyId,
        'secretAccessKey': credentials.secretAccessKey,
        'sessionToken': credentials.sessionToken,
        'region': credentials.region,
      });
    } on MissingPluginException {
      throw const FaceLivenessUnavailableException(
        'SDK nativo de liveness não está embutido nesta build.',
      );
    } on PlatformException catch (e) {
      if (e.code == 'unavailable') {
        throw FaceLivenessUnavailableException(e.message ?? 'Liveness indisponível');
      }
      rethrow;
    }
  }
}

/// Erro de indisponibilidade do SDK nativo (não é falha de rede do usuário).
class FaceLivenessUnavailableException implements Exception {
  final String message;
  const FaceLivenessUnavailableException(this.message);

  @override
  String toString() => message;
}
