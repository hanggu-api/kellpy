import 'dart:async';
import 'dart:collection';

import 'package:flutter/foundation.dart';
import 'package:flutter_tts/flutter_tts.dart';

import '../utils/app_logger.dart';

/// Serviço de síntese de fala (TTS) para anúncios ao motorista.
///
/// Anuncia apenas informações essenciais da oferta de corrida:
/// valor, distância até o embarque e distância da viagem, além do endereço de
/// embarque. Usado para que o motorista não precise olhar a tela ao receber
/// uma oferta.
class TtsService {
  TtsService._();

  static final TtsService instance = TtsService._();

  static const String _tag = 'TtsService';

  final FlutterTts _tts = FlutterTts();
  bool _initialized = false;
  bool _speaking = false;
  final Completer<void> _initCompleter = Completer<void>();
  Completer<void>? _utteranceCompleter;
  String? _lastSpoken;
  final Queue<String> _queue = Queue<String>();

  Future<void> init() async {
    if (_initialized) return;
    _initialized = true;

    _tts.setStartHandler(() {
      _speaking = true;
      AppLogger.info(_tag, 'TTS iniciou fala');
    });
    _tts.setCompletionHandler(() {
      _speaking = false;
      AppLogger.info(_tag, 'TTS completou fala');
      final utteranceCompleter = _utteranceCompleter;
      _utteranceCompleter = null;
      if (utteranceCompleter?.isCompleted == false) {
        utteranceCompleter?.complete();
      }
      _dequeueNext();
    });
    _tts.setErrorHandler((_) {
      _speaking = false;
      AppLogger.warn(_tag, 'TTS erro na fala');
      final utteranceCompleter = _utteranceCompleter;
      _utteranceCompleter = null;
      if (utteranceCompleter?.isCompleted == false) {
        utteranceCompleter?.complete();
      }
      _dequeueNext();
    });

    try {
      try {
        await _selectGoogleAndroidEngine();
      } catch (error) {
        AppLogger.warn(
          _tag,
          'Não foi possível selecionar o motor Google TTS; usando o motor padrão.',
          error: error,
        );
      }
      await _tts.setLanguage('pt-BR');
      await _tts.setSpeechRate(0.5);
      await _tts.setVolume(1.0);
      await _tts.setPitch(1.0);
      try {
        await _selectBrazilianPortugueseFemaleVoice();
      } catch (error) {
        AppLogger.warn(
          _tag,
          'Voz feminina pt-BR não disponível; usando a voz padrão do aparelho.',
          error: error,
        );
      }
      AppLogger.info(_tag, 'TTS inicializado (pt-BR)');
      _initCompleter.complete();
    } catch (e) {
      AppLogger.warn(_tag, 'Falha ao inicializar TTS: $e');
      _initCompleter.completeError(e);
    }
  }

  Future<void> _initReady() async {
    return _initCompleter.future;
  }

  void _dequeueNext() {
    if (_queue.isEmpty) return;
    final next = _queue.removeFirst();
    _speakInternal(next);
  }

  Future<void> _speakInternal(String text) async {
    await _initReady();
    try {
      _speaking = true;
      await _tts.speak(text);
    } catch (e) {
      _speaking = false;
      AppLogger.warn(_tag, 'Falha ao falar TTS: $e');
    }
  }

  /// Fala um texto, substituindo qualquer fala em fila ou em andamento.
  ///
  /// Se o mesmo texto já foi falado recentemente, não repete.
  Future<void> speak(String text) async {
    if (kIsWeb) return;
    final normalized = text.trim();
    if (normalized.isEmpty) return;
    if (_lastSpoken == normalized) return;
    await init();
    await _initReady();
    _queue.clear();
    _queue.add(normalized);
    _lastSpoken = normalized;
    if (!_speaking) {
      _dequeueNext();
    }
  }

  /// Fila um texto para falar após o atual terminar (não interrompe).
  Future<void> enqueue(String text) async {
    if (kIsWeb) return;
    final normalized = text.trim();
    if (normalized.isEmpty) return;
    await init();
    await _initReady();
    _queue.add(normalized);
    if (!_speaking) {
      _dequeueNext();
    }
  }

  Future<void> speakAndWait(String text) async {
    if (kIsWeb) return;
    final normalized = text.trim();
    if (normalized.isEmpty) return;
    await init();
    await _initReady();
    await stop();
    await _tts.awaitSpeakCompletion(true);
    final utteranceCompleter = Completer<void>();
    _utteranceCompleter = utteranceCompleter;
    _lastSpoken = normalized;
    _speaking = true;
    try {
      try {
        await _tts.speak(normalized).timeout(const Duration(seconds: 5));
      } on TimeoutException {
        // No Android: o Future da chamada pode não finalizar junto com a
        // utterância. O completionHandler continua sendo a confirmação real.
      }
      await utteranceCompleter.future.timeout(const Duration(seconds: 20));
    } catch (error) {
      if (!utteranceCompleter.isCompleted) utteranceCompleter.complete();
      if (_utteranceCompleter == utteranceCompleter) {
        _utteranceCompleter = null;
      }
      _speaking = false;
      AppLogger.warn(_tag, 'Falha ao falar TTS', error: error);
      rethrow;
    }
  }

  Future<void> _selectBrazilianPortugueseFemaleVoice() async {
    final availableVoices = await _tts.getVoices;
    if (availableVoices is! List) return;

    for (final candidate in availableVoices.whereType<Map>()) {
      final voice = Map<String, dynamic>.from(candidate);
      final locale = voice['locale']?.toString() ?? '';
      if (locale.toLowerCase().replaceAll('_', '-') != 'pt-br') continue;

      final gender = voice['gender']?.toString().toLowerCase();
      final name = voice['name']?.toString() ?? '';
      final isFemale =
          gender == '2' ||
          gender == 'female' ||
          gender == 'feminine' ||
          name.toLowerCase().contains('female') ||
          name.toLowerCase().contains('feminina');
      if (!isFemale || name.isEmpty) continue;

      await _tts.setVoice({'name': name, 'locale': locale});
      AppLogger.info(_tag, 'Voz feminina pt-BR selecionada');
      return;
    }
  }

  Future<void> _selectGoogleAndroidEngine() async {
    if (defaultTargetPlatform != TargetPlatform.android) return;
    final engines = await _tts.getEngines;
    if (engines is! List ||
        !engines.any(
          (engine) => engine.toString() == 'com.google.android.tts',
        )) {
      return;
    }
    await _tts.setEngine('com.google.android.tts');
    AppLogger.info(_tag, 'Motor Google TTS selecionado');
  }

  /// Interrompe qualquer fala em andamento e limpa a fila.
  Future<void> stop() async {
    _queue.clear();
    _lastSpoken = null;
    final utteranceCompleter = _utteranceCompleter;
    _utteranceCompleter = null;
    if (utteranceCompleter?.isCompleted == false) {
      utteranceCompleter?.complete();
    }
    try {
      await _tts.stop();
      _speaking = false;
    } catch (e) {
      AppLogger.warn(_tag, 'Falha ao parar TTS: $e');
    }
  }

  /// Disponha o plugin quando não for mais necessário.
  Future<void> dispose() async {
    await stop();
  }

  bool get isSpeaking => _speaking;
}
