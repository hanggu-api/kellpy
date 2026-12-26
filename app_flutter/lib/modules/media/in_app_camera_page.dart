import 'dart:async';

import 'package:camera/camera.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import 'package:flowai/theme/app_appearance.dart';
import 'captured_photo_processor.dart';

enum CameraCaptureMode { photo, video }

class InAppCameraPage extends StatefulWidget {
  const InAppCameraPage({
    super.key,
    required this.allowedModes,
    this.maxVideoDuration,
    this.imageQuality,
    this.maxWidth,
    this.maxHeight,
  }) : assert(allowedModes.length > 0),
       assert(
         imageQuality == null || (imageQuality >= 0 && imageQuality <= 100),
       ),
       assert(maxWidth == null || maxWidth > 0),
       assert(maxHeight == null || maxHeight > 0);

  final Set<CameraCaptureMode> allowedModes;
  final Duration? maxVideoDuration;
  final int? imageQuality;
  final double? maxWidth;
  final double? maxHeight;

  static Future<XFile?> capture(
    BuildContext context, {
    required Set<CameraCaptureMode> allowedModes,
    Duration? maxVideoDuration,
    int? imageQuality,
    double? maxWidth,
    double? maxHeight,
  }) => Navigator.of(context).push<XFile>(
    MaterialPageRoute<XFile>(
      fullscreenDialog: true,
      builder: (_) => InAppCameraPage(
        allowedModes: allowedModes,
        maxVideoDuration: maxVideoDuration,
        imageQuality: imageQuality,
        maxWidth: maxWidth,
        maxHeight: maxHeight,
      ),
    ),
  );

  @override
  State<InAppCameraPage> createState() => _InAppCameraPageState();
}

class _InAppCameraPageState extends State<InAppCameraPage>
    with WidgetsBindingObserver {
  CameraController? _controller;
  List<CameraDescription> _cameras = [];
  CameraDescription? _selectedCamera;
  FlashMode _flashMode = FlashMode.off;
  CameraCaptureMode? _selectedMode;
  String? _error;
  int _initializationGeneration = 0;
  bool _loading = true;
  bool _capturing = false;
  bool _recording = false;
  Duration _recordingDuration = Duration.zero;
  Timer? _recordingTimer;

  @override
  void initState() {
    super.initState();
    _selectedMode = widget.allowedModes.contains(CameraCaptureMode.photo)
        ? CameraCaptureMode.photo
        : CameraCaptureMode.video;
    WidgetsBinding.instance.addObserver(this);
    unawaited(_initializeCamera());
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.inactive ||
        state == AppLifecycleState.paused ||
        state == AppLifecycleState.detached) {
      _initializationGeneration++;
      _recordingTimer?.cancel();
      _recordingTimer = null;
      final controller = _controller;
      _controller = null;
      _recording = false;
      if (mounted) setState(() => _loading = true);
      unawaited(_disposeController(controller));
    } else if (state == AppLifecycleState.resumed && _controller == null) {
      unawaited(_initializeCamera(_selectedCamera));
    }
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    _recordingTimer?.cancel();
    unawaited(_disposeController(_controller));
    super.dispose();
  }

  Future<void> _disposeController(CameraController? controller) async {
    if (controller == null) return;
    if (controller.value.isRecordingVideo) {
      try {
        await controller.stopVideoRecording();
      } catch (error) {
        debugPrint('Falha ao encerrar gravação da câmera: $error');
      }
    }
    await controller.dispose();
  }

  Future<void> _initializeCamera([CameraDescription? preferredCamera]) async {
    final generation = ++_initializationGeneration;
    final previousController = _controller;
    _controller = null;
    if (mounted) {
      setState(() {
        _loading = true;
        _error = null;
      });
    }

    try {
      await _disposeController(previousController);
      _cameras = await availableCameras();
      if (!mounted || generation != _initializationGeneration) return;
      if (_cameras.isEmpty) {
        setState(() {
          _loading = false;
          _error = 'Este aparelho não encontrou uma câmera disponível.';
        });
        return;
      }

      final camera =
          preferredCamera ??
          _cameras.firstWhere(
            (item) => item.lensDirection == CameraLensDirection.back,
            orElse: () => _cameras.first,
          );
      final controller = CameraController(
        camera,
        ResolutionPreset.high,
        enableAudio: _selectedMode == CameraCaptureMode.video,
      );
      await controller.initialize();
      if (!mounted || generation != _initializationGeneration) {
        await _disposeController(controller);
        return;
      }
      _selectedCamera = camera;
      _flashMode = controller.value.flashMode;
      setState(() {
        _controller = controller;
        _loading = false;
      });
    } on CameraException catch (error) {
      if (!mounted || generation != _initializationGeneration) return;
      setState(() {
        _loading = false;
        _error = _cameraError(error);
      });
    } catch (error) {
      if (!mounted || generation != _initializationGeneration) return;
      debugPrint('Falha ao iniciar a câmera no app: $error');
      setState(() {
        _loading = false;
        _error = 'Não foi possível abrir a câmera. Tente novamente.';
      });
    }
  }

  String _cameraError(CameraException error) => switch (error.code) {
    'CameraAccessDenied' ||
    'CameraAccessDeniedWithoutPrompt' ||
    'CameraAccessRestricted' =>
      'Permita o acesso à câmera nas configurações do aparelho.',
    'AudioAccessDenied' ||
    'AudioAccessDeniedWithoutPrompt' ||
    'AudioAccessRestricted' =>
      'Permita o acesso ao microfone para gravar vídeos.',
    _ => 'Não foi possível abrir a câmera. Tente novamente.',
  };

  Future<void> _capture() async {
    if (_selectedMode == CameraCaptureMode.video) {
      if (_recording) {
        await _stopVideoRecording();
      } else {
        await _startVideoRecording();
      }
      return;
    }

    final controller = _controller;
    if (controller == null || _capturing || !controller.value.isInitialized) {
      return;
    }
    setState(() => _capturing = true);
    try {
      final photo = await _preparePhoto(await controller.takePicture());
      if (mounted) Navigator.of(context).pop<XFile>(photo);
    } on CameraException catch (error) {
      if (mounted) _showError(_cameraError(error));
    } catch (error) {
      debugPrint('Falha ao capturar foto: $error');
      if (mounted) {
        _showError('Não foi possível tirar a foto. Tente novamente.');
      }
    } finally {
      if (mounted) setState(() => _capturing = false);
    }
  }

  Future<XFile> _preparePhoto(XFile file) async {
    return CapturedPhotoProcessor.process(
      file,
      quality: widget.imageQuality,
      maxWidth: widget.maxWidth,
      maxHeight: widget.maxHeight,
    );
  }

  Future<void> _startVideoRecording() async {
    final controller = _controller;
    if (controller == null || _capturing || _recording) return;
    try {
      await controller.startVideoRecording();
      if (!mounted) {
        await controller.stopVideoRecording();
        return;
      }
      setState(() {
        _recording = true;
        _recordingDuration = Duration.zero;
      });
      _recordingTimer = Timer.periodic(const Duration(seconds: 1), (_) {
        if (!mounted) return;
        setState(() => _recordingDuration += const Duration(seconds: 1));
        final maxDuration = widget.maxVideoDuration;
        if (maxDuration != null && _recordingDuration >= maxDuration) {
          unawaited(_stopVideoRecording());
        }
      });
    } on CameraException catch (error) {
      if (mounted) _showError(_cameraError(error));
    } catch (error) {
      debugPrint('Falha ao iniciar gravação de vídeo: $error');
      if (mounted) {
        _showError('Não foi possível iniciar o vídeo. Tente novamente.');
      }
    }
  }

  Future<void> _stopVideoRecording() async {
    final controller = _controller;
    if (controller == null || !_recording || _capturing) return;
    _recordingTimer?.cancel();
    _recordingTimer = null;
    setState(() => _capturing = true);
    try {
      final video = await controller.stopVideoRecording();
      if (mounted) Navigator.of(context).pop<XFile>(video);
    } on CameraException catch (error) {
      if (mounted) _showError(_cameraError(error));
    } catch (error) {
      debugPrint('Falha ao finalizar gravação de vídeo: $error');
      if (mounted) {
        _showError('Não foi possível finalizar o vídeo. Tente novamente.');
      }
    } finally {
      if (mounted) {
        setState(() {
          _capturing = false;
          _recording = false;
        });
      }
    }
  }

  Future<void> _toggleFlash() async {
    final controller = _controller;
    if (controller == null || _capturing || _recording) return;
    final nextMode = _flashMode == FlashMode.off
        ? FlashMode.always
        : FlashMode.off;
    try {
      await controller.setFlashMode(nextMode);
      if (mounted) setState(() => _flashMode = nextMode);
    } on CameraException catch (error) {
      if (mounted) _showError(_cameraError(error));
    }
  }

  Future<void> _switchCamera() async {
    if (_cameras.length < 2 || _capturing || _recording) return;
    final currentDirection = _selectedCamera?.lensDirection;
    final nextCamera = _cameras.firstWhere(
      (camera) => camera.lensDirection != currentDirection,
      orElse: () => _cameras.first,
    );
    await _initializeCamera(nextCamera);
  }

  Future<void> _selectMode(CameraCaptureMode mode) async {
    if (!widget.allowedModes.contains(mode) ||
        mode == _selectedMode ||
        _capturing ||
        _recording) {
      return;
    }
    setState(() => _selectedMode = mode);
    await _initializeCamera(_selectedCamera);
    if (mode == CameraCaptureMode.video &&
        _controller == null &&
        _error?.contains('microfone') == true &&
        widget.allowedModes.contains(CameraCaptureMode.photo)) {
      final error = _error!;
      setState(() => _selectedMode = CameraCaptureMode.photo);
      _showError(error);
      await _initializeCamera(_selectedCamera);
    }
  }

  Future<void> _closeCamera() async {
    if (_capturing) return;
    _recordingTimer?.cancel();
    _recordingTimer = null;
    final controller = _controller;
    if (_recording && controller != null) {
      setState(() => _capturing = true);
      try {
        await controller.stopVideoRecording();
      } on CameraException catch (error) {
        debugPrint('Falha ao cancelar gravação de vídeo: ${error.code}');
      }
    }
    if (mounted) Navigator.of(context).pop();
  }

  void _showError(String message) {
    ScaffoldMessenger.of(
      context,
    ).showSnackBar(SnackBar(content: Text(message)));
  }

  Widget _buildPreview(CameraController controller) {
    return LayoutBuilder(
      builder: (context, constraints) {
        final screenSize = constraints.biggest;
        final isPortrait =
            MediaQuery.orientationOf(context) == Orientation.portrait;
        final aspectRatio = isPortrait
            ? 1 / controller.value.aspectRatio
            : controller.value.aspectRatio;
        final previewSize = aspectRatio > screenSize.aspectRatio
            ? Size(screenSize.height * aspectRatio, screenSize.height)
            : Size(screenSize.width, screenSize.width / aspectRatio);

        return FittedBox(
          fit: BoxFit.cover,
          clipBehavior: Clip.hardEdge,
          child: SizedBox(
            width: previewSize.width,
            height: previewSize.height,
            child: CameraPreview(controller),
          ),
        );
      },
    );
  }

  @override
  Widget build(BuildContext context) {
    final controller = _controller;
    return AnnotatedRegion<SystemUiOverlayStyle>(
      value: SystemUiOverlayStyle.light,
      child: Scaffold(
        backgroundColor: AppAppearance.paletteBlack,
        body: Stack(
          fit: StackFit.expand,
          children: [
            if (controller != null && controller.value.isInitialized)
              _buildPreview(controller)
            else
              _buildCameraStatus(),
            if (controller != null && controller.value.isInitialized)
              _buildCameraControls(),
          ],
        ),
      ),
    );
  }

  Widget _buildCameraStatus() {
    return SafeArea(
      child: Column(
        children: [
          Align(
            alignment: Alignment.topLeft,
            child: IconButton(
              tooltip: 'Fechar câmera',
              onPressed: () => Navigator.of(context).pop(),
              color: AppAppearance.paletteWhite,
              icon: const Icon(Icons.close_rounded),
            ),
          ),
          const Spacer(),
          if (_loading)
            const CircularProgressIndicator(color: AppAppearance.paletteWhite)
          else ...[
            const Icon(
              Icons.no_photography_outlined,
              color: AppAppearance.paletteWhite,
              size: AppAppearance.layoutSize44,
            ),
            const SizedBox(height: AppAppearance.layoutSize16),
            Padding(
              padding: const EdgeInsets.symmetric(
                horizontal: AppAppearance.spacing32,
              ),
              child: Text(
                _error ?? 'Câmera indisponível.',
                textAlign: TextAlign.center,
                style: const TextStyle(
                  color: AppAppearance.paletteWhite,
                  fontSize: AppAppearance.fontSizeBodyLarge,
                ),
              ),
            ),
            const SizedBox(height: AppAppearance.layoutSize20),
            OutlinedButton(
              onPressed: () => unawaited(_initializeCamera(_selectedCamera)),
              style: AppAppearance.outlinedButtonStyle(
                foregroundColor: AppAppearance.paletteWhite,
                side: const BorderSide(color: AppAppearance.paletteWhite),
                minimumSize: const Size(160, 48),
              ),
              child: const Text('Tentar novamente'),
            ),
          ],
          const Spacer(),
        ],
      ),
    );
  }

  Widget _buildCameraControls() {
    final recordingLimit = widget.maxVideoDuration;
    final remaining = recordingLimit == null
        ? null
        : recordingLimit - _recordingDuration;
    return SafeArea(
      child: Column(
        children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(
              AppAppearance.spacing12,
              AppAppearance.spacing8,
              AppAppearance.spacing12,
              AppAppearance.spacing0,
            ),
            child: Row(
              mainAxisAlignment: MainAxisAlignment.spaceBetween,
              children: [
                _cameraAction(
                  tooltip: 'Fechar câmera',
                  icon: Icons.close_rounded,
                  onPressed: _capturing ? null : _closeCamera,
                ),
                _cameraAction(
                  tooltip: _flashMode == FlashMode.off
                      ? 'Ligar flash'
                      : 'Desligar flash',
                  icon: _flashMode == FlashMode.off
                      ? Icons.flash_off_rounded
                      : Icons.flash_on_rounded,
                  onPressed: _recording || _capturing ? null : _toggleFlash,
                ),
              ],
            ),
          ),
          const Spacer(),
          if (_recording)
            Padding(
              padding: const EdgeInsets.only(bottom: AppAppearance.spacing12),
              child: Text(
                remaining == null
                    ? _formatDuration(_recordingDuration)
                    : _formatDuration(remaining),
                style: const TextStyle(
                  color: AppAppearance.paletteWhite,
                  fontWeight: AppAppearance.fontWeightSemiBold,
                ),
              ),
            ),
          if (widget.allowedModes.length > 1)
            Padding(
              padding: const EdgeInsets.only(bottom: AppAppearance.spacing16),
              child: SegmentedButton<CameraCaptureMode>(
                segments: const [
                  ButtonSegment(
                    value: CameraCaptureMode.photo,
                    icon: Icon(Icons.photo_camera_outlined),
                    label: Text('Foto'),
                  ),
                  ButtonSegment(
                    value: CameraCaptureMode.video,
                    icon: Icon(Icons.videocam_outlined),
                    label: Text('Vídeo'),
                  ),
                ],
                selected: {_selectedMode!},
                onSelectionChanged: _recording || _capturing
                    ? null
                    : (selection) => unawaited(_selectMode(selection.first)),
              ),
            ),
          Container(
            width: double.infinity,
            padding: const EdgeInsets.fromLTRB(
              AppAppearance.spacing24,
              AppAppearance.spacing24,
              AppAppearance.spacing24,
              AppAppearance.spacing20,
            ),
            decoration: const BoxDecoration(
              gradient: LinearGradient(
                begin: Alignment.topCenter,
                end: Alignment.bottomCenter,
                colors: [
                  AppAppearance.paletteTransparent,
                  AppAppearance.colorB8000000,
                ],
              ),
            ),
            child: Row(
              mainAxisAlignment: MainAxisAlignment.spaceEvenly,
              children: [
                const SizedBox(width: AppAppearance.layoutSize48),
                Semantics(
                  button: true,
                  label: _recording
                      ? 'Parar gravação'
                      : _selectedMode == CameraCaptureMode.photo
                      ? 'Tirar foto'
                      : 'Iniciar gravação',
                  child: Container(
                    width: AppAppearance.layoutSize76,
                    height: AppAppearance.layoutSize76,
                    decoration: BoxDecoration(
                      shape: BoxShape.circle,
                      border: Border.all(
                        color: AppAppearance.paletteWhite,
                        width: AppAppearance.layoutSize4,
                      ),
                    ),
                    padding: const EdgeInsets.all(AppAppearance.spacing6),
                    child: Material(
                      color: _recording
                          ? Theme.of(context).colorScheme.error
                          : AppAppearance.paletteWhite,
                      shape: const CircleBorder(),
                      child: IconButton(
                        tooltip: _recording
                            ? 'Parar gravação'
                            : _selectedMode == CameraCaptureMode.photo
                            ? 'Tirar foto'
                            : 'Iniciar gravação',
                        onPressed: _capturing ? null : _capture,
                        color: AppAppearance.paletteBlack,
                        iconSize: AppAppearance.layoutSize32,
                        icon: Icon(
                          _capturing
                              ? Icons.hourglass_top_rounded
                              : _recording
                              ? Icons.stop_rounded
                              : _selectedMode == CameraCaptureMode.photo
                              ? Icons.camera_alt_rounded
                              : Icons.fiber_manual_record_rounded,
                        ),
                      ),
                    ),
                  ),
                ),
                _cameraAction(
                  tooltip: 'Alternar câmera',
                  icon: Icons.flip_camera_android_rounded,
                  onPressed: _cameras.length > 1 && !_capturing && !_recording
                      ? _switchCamera
                      : null,
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }

  String _formatDuration(Duration duration) {
    final minutes = duration.inMinutes.toString().padLeft(2, '0');
    final seconds = duration.inSeconds.remainder(60).toString().padLeft(2, '0');
    return '$minutes:$seconds';
  }

  Widget _cameraAction({
    required String tooltip,
    required IconData icon,
    required VoidCallback? onPressed,
  }) {
    return SizedBox(
      width: AppAppearance.layoutSize48,
      height: AppAppearance.layoutSize48,
      child: IconButton(
        tooltip: tooltip,
        onPressed: onPressed,
        color: AppAppearance.paletteWhite,
        disabledColor: AppAppearance.paletteWhite38,
        icon: Icon(icon, size: AppAppearance.layoutSize26),
      ),
    );
  }
}
