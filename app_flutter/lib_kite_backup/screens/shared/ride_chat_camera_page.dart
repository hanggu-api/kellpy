import 'dart:async';

import 'package:camera/camera.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:image_picker/image_picker.dart';

import 'package:flowai/theme/app_appearance.dart';

class RideChatMediaSelection {
  const RideChatMediaSelection({
    required this.kind,
    required this.contentType,
    required this.bytes,
  });

  final String kind;
  final String contentType;
  final Uint8List bytes;

  static Future<RideChatMediaSelection> fromFile(XFile file) async {
    final extension = file.name.split('.').last.toLowerCase();
    final mediaType = switch (extension) {
      'jpg' || 'jpeg' => ('IMAGE', 'image/jpeg'),
      'png' => ('IMAGE', 'image/png'),
      'webp' => ('IMAGE', 'image/webp'),
      'mp4' => ('VIDEO', 'video/mp4'),
      'mov' => ('VIDEO', 'video/quicktime'),
      'webm' => ('VIDEO', 'video/webm'),
      _ => switch (file.mimeType?.toLowerCase()) {
        'image/jpeg' || 'image/jpg' => ('IMAGE', 'image/jpeg'),
        'image/png' => ('IMAGE', 'image/png'),
        'image/webp' => ('IMAGE', 'image/webp'),
        'video/mp4' => ('VIDEO', 'video/mp4'),
        'video/quicktime' => ('VIDEO', 'video/quicktime'),
        'video/webm' => ('VIDEO', 'video/webm'),
        _ => null,
      },
    };
    if (mediaType == null) {
      throw const FormatException(
        'Escolha uma foto ou vídeo nos formatos aceitos.',
      );
    }

    return RideChatMediaSelection(
      kind: mediaType.$1,
      contentType: mediaType.$2,
      bytes: await file.readAsBytes(),
    );
  }
}

class RideChatCameraPage extends StatefulWidget {
  const RideChatCameraPage({super.key});

  @override
  State<RideChatCameraPage> createState() => _RideChatCameraPageState();
}

class _RideChatCameraPageState extends State<RideChatCameraPage>
    with WidgetsBindingObserver {
  CameraController? _controller;
  List<CameraDescription> _cameras = [];
  CameraDescription? _selectedCamera;
  FlashMode _flashMode = FlashMode.off;
  String? _error;
  int _initializationGeneration = 0;
  bool _loading = true;
  bool _capturing = false;
  bool _pickingGalleryMedia = false;
  final _imagePicker = ImagePicker();

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    unawaited(_initializeCamera());
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.inactive ||
        state == AppLifecycleState.paused ||
        state == AppLifecycleState.detached) {
      _initializationGeneration++;
      final controller = _controller;
      _controller = null;
      unawaited(controller?.dispose());
      if (mounted) setState(() => _loading = true);
    } else if (state == AppLifecycleState.resumed && _controller == null) {
      unawaited(_initializeCamera(_selectedCamera));
    }
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    unawaited(_controller?.dispose());
    super.dispose();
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
      await previousController?.dispose();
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
        enableAudio: false,
      );
      await controller.initialize();
      if (!mounted || generation != _initializationGeneration) {
        await controller.dispose();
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
      debugPrint('Falha ao iniciar a câmera do chat: $error');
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
    _ => 'Não foi possível abrir a câmera. Tente novamente.',
  };

  Future<void> _capturePhoto() async {
    final controller = _controller;
    if (controller == null || _capturing || !controller.value.isInitialized) {
      return;
    }
    setState(() => _capturing = true);
    try {
      final photo = await controller.takePicture();
      final media = await RideChatMediaSelection.fromFile(photo);
      if (mounted) Navigator.of(context).pop<RideChatMediaSelection>(media);
    } on CameraException catch (error) {
      if (mounted) _showError(_cameraError(error));
    } catch (error) {
      debugPrint('Falha ao capturar foto no chat: $error');
      if (mounted) {
        _showError('Não foi possível tirar a foto. Tente novamente.');
      }
    } finally {
      if (mounted) setState(() => _capturing = false);
    }
  }

  Future<void> _pickGalleryMedia() async {
    if (_capturing || _pickingGalleryMedia) return;
    setState(() => _pickingGalleryMedia = true);
    try {
      final file = await _imagePicker.pickMedia(
        maxWidth: 1800,
        imageQuality: 82,
      );
      if (file == null || !mounted) return;
      final media = await RideChatMediaSelection.fromFile(file);
      if (mounted) Navigator.of(context).pop<RideChatMediaSelection>(media);
    } on FormatException catch (error) {
      if (mounted) _showError(error.message);
    } catch (error) {
      debugPrint('Falha ao selecionar mídia da galeria no chat: $error');
      if (mounted) {
        _showError('Não foi possível selecionar a foto ou o vídeo.');
      }
    } finally {
      if (mounted) setState(() => _pickingGalleryMedia = false);
    }
  }

  Future<void> _toggleFlash() async {
    final controller = _controller;
    if (controller == null || _capturing) return;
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
    if (_cameras.length < 2 || _capturing) return;
    final currentDirection = _selectedCamera?.lensDirection;
    final nextCamera = _cameras.firstWhere(
      (camera) => camera.lensDirection != currentDirection,
      orElse: () => _cameras.first,
    );
    await _initializeCamera(nextCamera);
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
            child: _cameraAction(
              tooltip: 'Fechar câmera',
              icon: Icons.close_rounded,
              onPressed: () => Navigator.of(context).pop(),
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
            OutlinedButton.icon(
              onPressed: _pickingGalleryMedia ? null : _pickGalleryMedia,
              icon: const Icon(Icons.photo_library_outlined),
              label: const Text('Escolher foto ou vídeo'),
              style: AppAppearance.outlinedButtonStyle(
                foregroundColor: AppAppearance.paletteWhite,
                side: const BorderSide(color: AppAppearance.paletteWhite),
                minimumSize: const Size(
                  AppAppearance.layoutSize220,
                  AppAppearance.layoutSize48,
                ),
              ),
            ),
            const SizedBox(height: AppAppearance.layoutSize12),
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
                  onPressed: () => Navigator.of(context).pop(),
                ),
                _cameraAction(
                  tooltip: _flashMode == FlashMode.off
                      ? 'Ligar flash'
                      : 'Desligar flash',
                  icon: switch (_flashMode) {
                    FlashMode.off => Icons.flash_off_rounded,
                    FlashMode.auto => Icons.flash_auto_rounded,
                    FlashMode.always ||
                    FlashMode.torch => Icons.flash_on_rounded,
                  },
                  onPressed: _toggleFlash,
                ),
              ],
            ),
          ),
          const Spacer(),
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
                _cameraAction(
                  tooltip: 'Escolher foto ou vídeo',
                  icon: _pickingGalleryMedia
                      ? Icons.hourglass_top_rounded
                      : Icons.photo_library_outlined,
                  onPressed: _pickingGalleryMedia || _capturing
                      ? null
                      : _pickGalleryMedia,
                ),
                Semantics(
                  button: true,
                  label: 'Tirar foto',
                  child: GestureDetector(
                    onTap: _capturing ? null : _capturePhoto,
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
                      child: DecoratedBox(
                        decoration: BoxDecoration(
                          color: AppAppearance.paletteWhite,
                          shape: BoxShape.circle,
                        ),
                        child: _capturing
                            ? const Padding(
                                padding: EdgeInsets.all(
                                  AppAppearance.spacing14,
                                ),
                                child: CircularProgressIndicator(
                                  strokeWidth: AppAppearance.layoutSize2,
                                  color: AppAppearance.paletteBlack,
                                ),
                              )
                            : null,
                      ),
                    ),
                  ),
                ),
                _cameraAction(
                  tooltip: 'Alternar câmera',
                  icon: Icons.flip_camera_android_rounded,
                  onPressed: _cameras.length > 1 && !_capturing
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
