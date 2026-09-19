import 'dart:async';
import 'package:audioplayers/audioplayers.dart';
import 'package:flutter/material.dart';
import 'package:sensors_plus/sensors_plus.dart';
import 'inclination_meter.dart';

class AlignmentProcessScreen extends StatefulWidget {
  const AlignmentProcessScreen({
    super.key,
    required this.vehicle,
    this.events,
    this.beep,
  });
  final VehicleModel vehicle;
  final Stream<AccelerometerEvent>? events;
  final Future<void> Function(bool success)? beep;

  @override
  State<AlignmentProcessScreen> createState() => _AlignmentProcessScreenState();
}

class _AlignmentProcessScreenState extends State<AlignmentProcessScreen>
    with WidgetsBindingObserver {
  final _meter = InclinationMeter();
  StreamSubscription<AccelerometerEvent>? _subscription;
  AudioPlayer? _player;
  Timer? _watchdog;
  DateTime? _lastSample;
  DateTime? _lastBeep;
  bool _playing = false;
  bool _sound = true;
  bool _active = true;
  String? _error;
  String? _audioError;
  int _step = 0;
  double get _target => _step == 0 ? 0 : widget.vehicle.targetCamber;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    _start();
    _watchdog = Timer.periodic(const Duration(seconds: 1), (_) {
      if (_active &&
          _lastSample != null &&
          DateTime.now().difference(_lastSample!) >
              const Duration(seconds: 2)) {
        _sensorError('Sem leituras recentes. Verifique o sensor.');
      }
    });
  }

  void _start() {
    _lastSample = DateTime.now();
    try {
      _subscription =
          (widget.events ??
                  accelerometerEventStream(
                    samplingPeriod: const Duration(milliseconds: 100),
                  ))
              .listen(
                (event) {
                  if (!mounted || !_active) return;
                  _lastSample = DateTime.now();
                  setState(() {
                    _error = null;
                    _meter.add(event.x, event.y, event.z, _target);
                  });
                  if (_meter.aligned(_target)) {
                    unawaited(_play(true));
                  } else if (_meter.calibrated && _meter.movingAway) {
                    unawaited(_play(false));
                  }
                },
                onError: (Object error) {
                  _sensorError('Acelerômetro indisponível. Tente novamente.');
                },
                onDone: () {
                  _sensorError('Leitura do sensor encerrada. Tente novamente.');
                },
              );
    } catch (_) {
      _sensorError('Não foi possível iniciar o acelerômetro.');
    }
  }

  void _sensorError(String message) {
    if (!mounted || !_active) return;
    setState(() {
      _error = message;
      _meter.resetReading();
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
          _audioError = 'Som indisponível; use o indicador visual.';
          _sound = false;
        });
      }
    } finally {
      _playing = false;
    }
  }

  Future<void> _stopAudio() async {
    try {
      await _player?.stop();
    } catch (_) {
      /* Visual feedback remains. */
    }
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    _active = state == AppLifecycleState.resumed;
    if (!_active) {
      _subscription?.pause();
      unawaited(_stopAudio());
      _meter.resetReading();
    } else {
      _lastSample = DateTime.now();
      _subscription?.resume();
    }
    if (mounted) setState(() {});
  }

  Future<void> _retry() async {
    await _subscription?.cancel();
    if (!mounted) return;
    setState(() {
      _error = null;
      _meter.resetReading();
    });
    _start();
  }

  void _calibrate() {
    if (!_meter.calibrate()) return;
    setState(() {});
    ScaffoldMessenger.of(context).showSnackBar(
      const SnackBar(
        content: Text(
          'Referência zerada. Mantenha a mesma orientação do celular.',
        ),
      ),
    );
  }

  Future<void> _next() async {
    if (!_meter.aligned(_target)) return;
    await _stopAudio();
    if (!mounted) return;
    if (_step < 2) {
      setState(() {
        _step++;
        // Different mounting positions require a new reference.
        _meter.resetReading(resetCalibration: true);
      });
    } else {
      Navigator.of(context).pop();
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text(
            'Medição demonstrativa concluída. Não certifica alinhamento.',
          ),
        ),
      );
    }
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    _active = false;
    _watchdog?.cancel();
    unawaited(_subscription?.cancel());
    unawaited(_disposeAudio());
    super.dispose();
  }

  Future<void> _disposeAudio() async {
    try {
      await _player?.dispose();
    } catch (_) {
      /* Already unavailable. */
    }
  }

  Widget _buildScreen(BuildContext context) {
    final aligned = _active && _error == null && _meter.aligned(_target);
    const steps = [
      'VOLANTE',
      'RODA DIANTEIRA ESQUERDA',
      'RODA DIANTEIRA DIREITA',
    ];
    final status =
        _error ??
        (!_meter.calibrated
            ? 'Calibre uma referência estável'
            : !_meter.stable
            ? 'Mantenha o celular imóvel'
            : aligned
            ? 'DENTRO DO ALVO DEMONSTRATIVO'
            : _meter.movingAway
            ? 'Afastando-se do alvo'
            : 'Fora do alvo demonstrativo');
    return Scaffold(
      backgroundColor: aligned ? const Color(0xFF1B5E20) : null,
      appBar: AppBar(title: Text(widget.vehicle.name)),
      body: SafeArea(
        child: ListView(
          padding: const EdgeInsets.all(24),
          children: [
            Text(
              'Etapa ${_step + 1}/3 • ${steps[_step]}',
              textAlign: TextAlign.center,
              style: const TextStyle(fontSize: 22),
            ),
            const SizedBox(height: 16),
            const Text(
              'Use um suporte rígido e a mesma orientação dos eixos na '
              'referência e na medição. Zerar no piso não compensa uma mudança '
              'de montagem. Repita a referência a cada etapa. Não faça ajustes '
              'mecânicos com base apenas neste app.',
            ),
            const SizedBox(height: 24),
            Text(
              _meter.angle == null
                  ? '—'
                  : '${_meter.angle!.toStringAsFixed(1)}°',
              textAlign: TextAlign.center,
              style: TextStyle(
                fontSize: 64,
                fontWeight: FontWeight.bold,
                color: aligned ? Colors.greenAccent : Colors.white,
              ),
            ),
            Text(
              'Alvo de exemplo: $_target° • tolerância demonstrativa ±0,5°',
              textAlign: TextAlign.center,
            ),
            const SizedBox(height: 24),
            Text(
              status,
              textAlign: TextAlign.center,
              style: TextStyle(
                color: aligned ? Colors.greenAccent : Colors.orange,
              ),
            ),
            if (_error != null)
              TextButton(
                onPressed: _retry,
                child: const Text('Tentar sensor novamente'),
              ),
            const SizedBox(height: 24),
            OutlinedButton.icon(
              onPressed: _active && _error == null && _meter.stable
                  ? _calibrate
                  : null,
              icon: const Icon(Icons.straighten),
              label: const Text('Zerar referência (calibrar)'),
            ),
            Material(
              type: MaterialType.transparency,
              child: SwitchListTile(
                title: const Text('Feedback sonoro'),
                value: _sound,
                onChanged: (value) {
                  setState(() {
                    _sound = value;
                    _audioError = null;
                  });
                  if (!value) unawaited(_stopAudio());
                },
              ),
            ),
            if (_audioError != null) Text(_audioError!),
            FilledButton(
              onPressed: aligned ? _next : null,
              child: Text(_step == 2 ? 'FINALIZAR' : 'PRÓXIMA ETAPA'),
            ),
            const SizedBox(height: 16),
            const Text(
              'Inclinação relativa experimental. Não mede cáster, '
              'convergência ou centralização da direção. Alvos não homologados.',
            ),
          ],
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) => _buildScreen(context);
}
