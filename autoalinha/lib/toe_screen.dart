import 'dart:async';
import 'package:audioplayers/audioplayers.dart';
import 'package:flutter/material.dart';
import 'package:sensors_plus/sensors_plus.dart';
import 'toe_meter.dart';

// Etapa 1 = eixo/referência traseira. Etapa 2 = dianteira do mesmo lado.
// Mesma orientação do celular nas duas rodas.
// Exibe: referência traseira (zero), leitura dianteira atual e diferença
// dianteira − traseira projetada no plano paralelo ao chão.
// Positivo = dianteira mais para a DIREITA; negativo = mais para a ESQUERDA.
enum ToeSide { esquerda, direita }

class ToeProcessScreen extends StatefulWidget {
  const ToeProcessScreen({
    super.key,
    this.accelEvents,
    this.magEvents,
    this.beep,
  });
  final Stream<AccelerometerEvent>? accelEvents;
  final Stream<MagnetometerEvent>? magEvents;
  final Future<void> Function(bool success)? beep;

  @override
  State<ToeProcessScreen> createState() => _ToeProcessScreenState();
}

class _ToeProcessScreenState extends State<ToeProcessScreen>
    with WidgetsBindingObserver {
  final _meter = ToeMeter(tolerance: 1);
  ToeSide _side = ToeSide.esquerda;
  StreamSubscription<AccelerometerEvent>? _accelSub;
  StreamSubscription<MagnetometerEvent>? _magSub;
  AudioPlayer? _player;
  Timer? _watchdog;
  DateTime? _lastAccel;
  DateTime? _lastMag;
  DateTime? _lastBeep;
  bool _playing = false;
  bool _sound = true;
  bool _active = true;
  String? _error;
  String? _audioError;
  int _step = 0;
  AccelerometerEvent? _latestAccel;
  MagnetometerEvent? _latestMag;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    _start();
    _watchdog = Timer.periodic(const Duration(seconds: 1), (_) {
      if (!_active) return;
      final now = DateTime.now();
      final staleAccel =
          _lastAccel == null ||
          now.difference(_lastAccel!) > const Duration(seconds: 2);
      final staleMag =
          _lastMag == null ||
          now.difference(_lastMag!) > const Duration(seconds: 2);
      if (staleAccel || staleMag) {
        _sensorError('Sem leituras recentes. Verifique os sensores.');
      }
    });
  }

  void _start() {
    _lastAccel = DateTime.now();
    _lastMag = DateTime.now();
    try {
      _accelSub =
          (widget.accelEvents ??
                  accelerometerEventStream(
                    samplingPeriod: const Duration(milliseconds: 100),
                  ))
              .listen(
                (event) {
                  if (!mounted || !_active) return;
                  _lastAccel = DateTime.now();
                  _latestAccel = event;
                  _fuse();
                },
                onError: (Object _) =>
                    _sensorError('Acelerometro indisponivel. Tente novamente.'),
                onDone: () => _sensorError(
                  'Leitura do acelerometro encerrada. Tente novamente.',
                ),
              );
      _magSub =
          (widget.magEvents ??
                  magnetometerEventStream(
                    samplingPeriod: const Duration(milliseconds: 100),
                  ))
              .listen(
                (event) {
                  if (!mounted || !_active) return;
                  _lastMag = DateTime.now();
                  _latestMag = event;
                  _fuse();
                },
                onError: (Object _) =>
                    _sensorError('Magnetometro indisponivel. Tente novamente.'),
                onDone: () => _sensorError(
                  'Leitura do magnetometro encerrada. Tente novamente.',
                ),
              );
    } catch (_) {
      _sensorError('Nao foi possivel iniciar os sensores.');
    }
  }

  void _fuse() {
    final accel = _latestAccel;
    final mag = _latestMag;
    if (accel == null || mag == null) return;
    setState(() {
      final accepted = _meter.add(
        accel.x,
        accel.y,
        accel.z,
        mag.x,
        mag.y,
        mag.z,
        0,
      );
      _error = accepted ? null : _rejectionMessage(_meter.lastReject);
    });
    if (_step == 1) {
      if (_meter.aligned()) {
        unawaited(_play(true));
      } else if (_meter.calibrated && _meter.movingAway) {
        unawaited(_play(false));
      }
    }
  }

  String _rejectionMessage(String? reason) {
    switch (reason) {
      case 'inclinacao':
        return 'Celular fora do eixo paralelo a roda. Enconste-o reto no '
            'plano da roda, tela para fora e topo para cima.';
      case 'movimento':
        return 'Movimento forte: segure o celular parado na roda.';
      case 'magnetico':
        return 'Magnetometro fora da faixa: afaste de metal, motor ou ima.';
      case 'sinal_fraco':
        return 'Sinal horizontal fraco: recoloque o celular reto na roda.';
      default:
        return 'Leitura invalida: recoloque o celular na mesma posicao.';
    }
  }

  void _sensorError(String message) {
    if (!mounted || !_active) return;
    setState(() {
      _error = message;
      _meter.resetReading();
      _latestAccel = null;
      _latestMag = null;
    });
  }

  Future<void> _play(bool success) async {
    final now = DateTime.now();
    if (!_sound ||
        !_active ||
        _playing ||
        (_lastBeep != null &&
            now.difference(_lastBeep!).inMilliseconds <
                (success ? 800 : 1200))) {
      return;
    }
    _lastBeep = now;
    _playing = true;
    try {
      if (widget.beep != null) {
        await widget.beep!(success);
      } else {
        _player ??= AudioPlayer();
        await _player!.play(
          AssetSource('sounds/beep_${success ? 'success' : 'warning'}.wav'),
        );
      }
    } catch (_) {
      if (mounted) {
        setState(() {
          _audioError = 'Som indisponivel; use o indicador visual.';
          _sound = false;
        });
      }
    } finally {
      _playing = false;
    }
  }

  void _calibrateRear() {
    if (!_meter.calibrate()) return;
    setState(() {});
    ScaffoldMessenger.of(context).showSnackBar(
      const SnackBar(content: Text('Referencia traseira zerada.')),
    );
  }

  void _toFront() {
    if (!_meter.calibrated || !_meter.stable) return;
    setState(() {
      _step = 1;
      _meter.resetReading();
      _latestAccel = null;
      _latestMag = null;
    });
  }

  void _backToRear() {
    setState(() {
      _step = 0;
      _meter.resetReading(resetCalibration: true);
      _latestAccel = null;
      _latestMag = null;
    });
  }

  Future<void> _retry() async {
    await _accelSub?.cancel();
    await _magSub?.cancel();
    if (!mounted) return;
    setState(() {
      _error = null;
      _meter.resetReading();
      _latestAccel = null;
      _latestMag = null;
    });
    _start();
  }

  Future<void> _stopAudio() async {
    try {
      await _player?.stop();
    } catch (_) {
      /* visual */
    }
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    _active = state == AppLifecycleState.resumed;
    if (!_active) {
      _accelSub?.pause();
      _magSub?.pause();
      unawaited(_stopAudio());
      _meter.resetReading();
      _latestAccel = null;
      _latestMag = null;
    } else {
      _lastAccel = DateTime.now();
      _lastMag = DateTime.now();
      _accelSub?.resume();
      _magSub?.resume();
    }
    if (mounted) setState(() {});
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    _active = false;
    _watchdog?.cancel();
    unawaited(_accelSub?.cancel());
    unawaited(_magSub?.cancel());
    try {
      _player?.dispose();
    } catch (_) {
      /* visual */
    }
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final relative = _meter.relative;
    final aligned = _active && _error == null && _step == 1 && _meter.aligned();
    final direction = relative == null
        ? 'sem leitura'
        : relative > 0.5
        ? 'dianteira para a DIREITA'
        : relative < -0.5
        ? 'dianteira para a ESQUERDA'
        : 'paralela a traseira';
    final status =
        _error ??
        (!_meter.calibrated && _step == 0
            ? 'Fixe na TRASEIRA e calibre'
            : !_meter.stable
            ? 'Mantenha o celular imovel'
            : _step == 0
            ? 'Referencia pronta'
            : aligned
            ? 'PARALELA (alvo 0 +-1)'
            : 'Fora do paralelo');
    return Scaffold(
      backgroundColor: aligned ? const Color(0xFF1B5E20) : null,
      appBar: AppBar(title: const Text('Paralelismo horizontal')),
      body: SafeArea(
        child: ListView(
          padding: const EdgeInsets.all(24),
          children: [
            Text(
              _step == 0
                  ? 'Etapa 1/2 TRASEIRA ${_side == ToeSide.esquerda ? 'ESQUERDA' : 'DIREITA'} (referencia)'
                  : 'Etapa 2/2 DIANTEIRA ${_side == ToeSide.esquerda ? 'ESQUERDA' : 'DIREITA'} (mesmo lado)',
              textAlign: TextAlign.center,
              style: const TextStyle(fontSize: 22),
            ),
            const SizedBox(height: 16),
            SegmentedButton<ToeSide>(
              segments: const [
                ButtonSegment(value: ToeSide.esquerda, label: Text('ESQUERDA')),
                ButtonSegment(value: ToeSide.direita, label: Text('DIREITA')),
              ],
              selected: {_side},
              onSelectionChanged: _step == 0
                  ? (selection) {
                      setState(() {
                        _side = selection.first;
                        _meter.resetReading(resetCalibration: true);
                        _latestAccel = null;
                        _latestMag = null;
                        _error = null;
                      });
                    }
                  : null,
            ),
            const SizedBox(height: 8),
            const Text(
              'EIXO Z (vertical): o celular mede o giro da roda em torno do '
              'eixo Z, projetado no plano paralelo ao chao. Mesma orientacao '
              'nas duas rodas. Zere na traseira e leve a dianteira sem girar '
              'o celular na mao. Positivo = direita.',
            ),
            const SizedBox(height: 16),
            // Ângulo no eixo paralelo às rodas em relação ao chão:
            // guinada projetada no plano horizontal (referência = gravidade).
            Text(
              'Traseira (referencia): ${_meter.rearReference == null ? '--' : '${_meter.rearReference!.toStringAsFixed(1)} graus'}',
              textAlign: TextAlign.center,
            ),
            Text(
              'Dianteira (atual): ${_meter.currentYaw == null ? '--' : '${_meter.currentYaw!.toStringAsFixed(1)} graus'}',
              textAlign: TextAlign.center,
            ),
            const SizedBox(height: 8),
            Text(
              relative == null ? '--' : '${relative.toStringAsFixed(1)}graus',
              textAlign: TextAlign.center,
              style: TextStyle(
                fontSize: 64,
                fontWeight: FontWeight.bold,
                color: aligned ? Colors.greenAccent : Colors.white,
              ),
            ),
            Text(
              _step == 0
                  ? 'Diferenca em relacao ao zero da traseira'
                  : 'Dianteira menos traseira no plano paralelo ao chao',
              textAlign: TextAlign.center,
            ),
            Text(direction, textAlign: TextAlign.center),
            const SizedBox(height: 24),
            Text(status, textAlign: TextAlign.center),
            if (_error != null)
              TextButton(
                onPressed: _retry,
                child: const Text('Tentar sensores novamente'),
              ),
            const SizedBox(height: 24),
            if (_step == 0)
              OutlinedButton.icon(
                onPressed: _active && _error == null && _meter.stable
                    ? _calibrateRear
                    : null,
                icon: const Icon(Icons.straighten),
                label: const Text('Zerar na TRASEIRA'),
              ),
            if (_step == 0) const SizedBox(height: 12),
            if (_step == 0)
              FilledButton(
                onPressed: _meter.calibrated && _meter.stable ? _toFront : null,
                child: const Text('IR PARA A DIANTEIRA'),
              ),
            if (_step == 1)
              OutlinedButton(
                onPressed: _backToRear,
                child: const Text('VOLTAR A TRASEIRA'),
              ),
            if (_audioError != null) ...[
              const SizedBox(height: 12),
              Text(_audioError!),
            ],
          ],
        ),
      ),
    );
  }
}
