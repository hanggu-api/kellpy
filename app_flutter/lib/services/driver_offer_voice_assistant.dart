import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:permission_handler/permission_handler.dart';
import 'package:speech_to_text/speech_to_text.dart';

import '../utils/app_logger.dart';
import 'driver_offer_notification.dart';
import 'ride_offer_voice_scripts.dart';

class DriverOfferVoiceAssistant {
  final SpeechToText _speech = SpeechToText();
  bool _initialized = false;
  bool _commandHandled = false;
  bool _disposed = false;
  ValueChanged<String>? _onStatus;

  bool get isListening => _speech.isListening;

  Future<bool> listenForCommand({
    required ValueChanged<String> onStatus,
    required Future<void> Function(DriverOfferAction) onCommand,
  }) async {
    if (kIsWeb || _disposed) {
      onStatus('Comando de voz indisponível. Use os botões da oferta.');
      return false;
    }

    await stop();
    _onStatus = onStatus;
    _commandHandled = false;
    onStatus('Preparando o microfone…');

    try {
      final permission = await Permission.microphone.status;
      if (!permission.isGranted) {
        final requested = await Permission.microphone.request();
        if (!requested.isGranted) {
          _reportStatus(
            'Permissão do microfone negada. Habilite-a em Ajustes do aplicativo.',
          );
          return false;
        }
      }
      if (!_initialized) {
        _initialized = await _speech.initialize(
          onError: (error) {
            AppLogger.warn(
              'DriverOfferVoice',
              'Reconhecimento de voz indisponível: ${error.errorMsg}',
            );
            _reportStatus('Não foi possível ouvir. Use os botões da oferta.');
          },
          onStatus: _handleRecognitionStatus,
          options: const [],
        );
      }
      if (!_initialized) {
        _reportStatus('Microfone indisponível. Use os botões da oferta.');
        return false;
      }

      final locale = await _brazilianPortugueseLocale();
      if (locale == null) {
        _reportStatus(
          'Reconhecimento em português (Brasil) indisponível neste aparelho.',
        );
        return false;
      }

      await _speech.listen(
        onResult: (result) {
          if (!result.finalResult || _commandHandled) return;
          final action = RideOfferVoiceScripts.command(result.recognizedWords);
          if (action == null) {
            _reportStatus('Não reconheci. Diga “aceitar” ou “recusar”.');
            return;
          }
          _commandHandled = true;
          _reportStatus(
            action == DriverOfferAction.accept
                ? 'Comando “aceitar” reconhecido.'
                : 'Comando “recusar” reconhecido.',
          );
          unawaited(onCommand(action));
        },
        listenOptions: SpeechListenOptions(
          cancelOnError: true,
          partialResults: false,
          listenMode: ListenMode.confirmation,
          listenFor: const Duration(seconds: 10),
          pauseFor: const Duration(seconds: 10),
          localeId: locale.localeId,
        ),
      );
      return true;
    } catch (error) {
      AppLogger.warn(
        'DriverOfferVoice',
        'Não foi possível iniciar o reconhecimento de voz.',
        error: error,
      );
      _reportStatus('Não foi possível ouvir. Use os botões da oferta.');
      return false;
    }
  }

  Future<LocaleName?> _brazilianPortugueseLocale() async {
    final locales = await _speech.locales();
    for (final locale in locales) {
      final normalized = locale.localeId.toLowerCase().replaceAll('-', '_');
      if (normalized == 'pt_br') return locale;
      if (normalized.startsWith('pt_br')) return locale;
    }
    return null;
  }

  void _handleRecognitionStatus(String status) {
    if (_commandHandled || _disposed) return;
    if (status == 'listening') {
      _reportStatus(
        'Ouvindo por até 10 segundos: diga “aceitar” ou “recusar”.',
      );
    } else if (status == 'done' || status == 'notListening') {
      _reportStatus('Tempo de escuta encerrado. Use os botões da oferta.');
    }
  }

  void _reportStatus(String status) {
    if (!_disposed) _onStatus?.call(status);
  }

  Future<void> stop() async {
    if (!_initialized || !_speech.isListening) return;
    try {
      await _speech.cancel();
    } catch (error) {
      AppLogger.warn(
        'DriverOfferVoice',
        'Não foi possível encerrar o reconhecimento de voz.',
        error: error,
      );
    }
  }

  Future<void> dispose() async {
    _disposed = true;
    await stop();
    _onStatus = null;
  }
}
