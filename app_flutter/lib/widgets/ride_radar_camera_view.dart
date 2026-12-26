import 'dart:async';
import 'dart:math' as math;

import 'package:camera/camera.dart';
import 'package:flutter/material.dart';

import '../theme/app_appearance.dart';
import '../theme/brand_theme.dart';
import '../utils/ride_radar_geometry.dart';

class RideRadarCameraView extends StatefulWidget {
  const RideRadarCameraView({
    super.key,
    required this.relativeBearing,
    required this.targetAligned,
    required this.targetMarker,
    this.showGuidanceMarker = true,
  });

  final double? relativeBearing;
  final bool targetAligned;
  final Widget targetMarker;
  final bool showGuidanceMarker;

  @override
  State<RideRadarCameraView> createState() => _RideRadarCameraViewState();
}

class _RideRadarCameraViewState extends State<RideRadarCameraView>
    with WidgetsBindingObserver {
  CameraController? _controller;
  String? _errorMessage;
  int _initializationGeneration = 0;
  bool _loading = true;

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
      if (mounted) setState(() => _loading = true);
      unawaited(_disposeController(controller));
    } else if (state == AppLifecycleState.resumed && _controller == null) {
      unawaited(_initializeCamera());
    }
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    _initializationGeneration++;
    unawaited(_disposeController(_controller));
    super.dispose();
  }

  Future<void> _disposeController(CameraController? controller) async {
    if (controller == null) return;
    await controller.dispose();
  }

  Future<void> _initializeCamera() async {
    final generation = ++_initializationGeneration;
    final previousController = _controller;
    CameraController? candidateController;
    _controller = null;
    if (mounted) {
      setState(() {
        _loading = true;
        _errorMessage = null;
      });
    }

    try {
      await _disposeController(previousController);
      final cameras = await availableCameras();
      if (!mounted || generation != _initializationGeneration) return;
      if (cameras.isEmpty) {
        setState(() {
          _loading = false;
          _errorMessage = 'Este aparelho não encontrou uma câmera disponível.';
        });
        return;
      }

      final camera = cameras.firstWhere(
        (item) => item.lensDirection == CameraLensDirection.back,
        orElse: () => cameras.first,
      );
      final controller = CameraController(
        camera,
        ResolutionPreset.medium,
        enableAudio: false,
      );
      candidateController = controller;
      await controller.initialize();
      if (!mounted || generation != _initializationGeneration) {
        await _disposeController(controller);
        candidateController = null;
        return;
      }
      setState(() {
        _controller = controller;
        _loading = false;
      });
      candidateController = null;
    } on CameraException catch (error) {
      await _disposeController(candidateController);
      candidateController = null;
      if (!mounted || generation != _initializationGeneration) return;
      setState(() {
        _loading = false;
        _errorMessage = _cameraError(error);
      });
    } catch (error, stackTrace) {
      await _disposeController(candidateController);
      candidateController = null;
      if (!mounted || generation != _initializationGeneration) return;
      debugPrint('Falha ao iniciar a câmera do radar: $error\n$stackTrace');
      setState(() {
        _loading = false;
        _errorMessage = 'Não foi possível abrir a câmera. Tente novamente.';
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

  Widget _buildPreview(CameraController controller) {
    return LayoutBuilder(
      builder: (context, constraints) {
        final viewportSize = constraints.biggest;
        final isPortrait =
            MediaQuery.orientationOf(context) == Orientation.portrait;
        final aspectRatio = isPortrait
            ? 1 / controller.value.aspectRatio
            : controller.value.aspectRatio;
        final previewSize = aspectRatio > viewportSize.aspectRatio
            ? Size(viewportSize.height * aspectRatio, viewportSize.height)
            : Size(viewportSize.width, viewportSize.width / aspectRatio);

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

  Widget _buildFallback() {
    final bearing = widget.relativeBearing;
    final message = _errorMessage;
    return ColoredBox(
      color: AppAppearance.rideRadarCameraFallbackBackground,
      child: Center(
        child: Padding(
          padding: const EdgeInsets.all(24),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              if (bearing != null)
                Transform.rotate(
                  angle: bearing * math.pi / 180,
                  child: const Icon(
                    Icons.navigation_rounded,
                    color: BrandColors.primary,
                    size: 64,
                  ),
                )
              else
                const Icon(
                  Icons.explore_outlined,
                  color: AppAppearance.paletteWhite,
                  size: 64,
                ),
              const SizedBox(height: 16),
              Text(
                message ??
                    (_loading
                        ? 'Abrindo a câmera…'
                        : 'Aguardando a direção do carro.'),
                textAlign: TextAlign.center,
                style: const TextStyle(
                  color: AppAppearance.paletteWhite,
                  fontSize: AppAppearance.fontSizeBodyLarge,
                  fontWeight: AppAppearance.fontWeightSemiBold,
                ),
              ),
              const SizedBox(height: 16),
              if (_loading) ...[
                const SizedBox(
                  width: 28,
                  height: 28,
                  child: CircularProgressIndicator(strokeWidth: 3),
                ),
                const SizedBox(height: 16),
              ],
              FilledButton.icon(
                onPressed: _loading ? null : _initializeCamera,
                icon: const Icon(Icons.camera_alt_outlined),
                label: const Text('Tentar câmera novamente'),
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _buildTargetMarker() {
    final alignment = rideRadarCameraMarkerHorizontalAlignment(
      relativeBearing: widget.relativeBearing,
      targetAligned: widget.targetAligned,
    );
    if (alignment == null) {
      return const Positioned(
        top: 16,
        left: 0,
        right: 0,
        child: Center(
          child: DecoratedBox(
            decoration: BoxDecoration(
              color: AppAppearance.rideRadarCameraGuidanceScrim,
              borderRadius: BorderRadius.all(
                Radius.circular(AppAppearance.radiusCardSmall),
              ),
            ),
            child: Padding(
              padding: EdgeInsets.symmetric(horizontal: 12, vertical: 8),
              child: Text(
                'Aguardando a bússola',
                style: TextStyle(color: AppAppearance.paletteWhite),
              ),
            ),
          ),
        ),
      );
    }

    return Positioned.fill(
      child: IgnorePointer(
        child: AnimatedAlign(
          alignment: Alignment(alignment, 0),
          duration: const Duration(milliseconds: 120),
          curve: Curves.easeOutCubic,
          child: SizedBox(width: 88, height: 141, child: widget.targetMarker),
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final controller = _controller;
    if (controller == null || !controller.value.isInitialized) {
      return _buildFallback();
    }

    return ClipRect(
      child: Stack(
        fit: StackFit.expand,
        children: [
          _buildPreview(controller),
          if (widget.showGuidanceMarker) _buildTargetMarker(),
        ],
      ),
    );
  }
}
