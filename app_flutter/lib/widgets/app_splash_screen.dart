import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../theme/app_appearance.dart';

/// Splash exibido imediatamente ao abrir o app (antes do bootstrap terminar).
///
/// A imagem native de launch (Android/iOS) e esta tela usam a mesma marca
/// (`assets/branding/flowai_app_icon.png`) e o mesmo fundo branco, para que a
/// transição engine -> Flutter não pisque nem mude de layout.
class AppSplashScreen extends StatefulWidget {
  const AppSplashScreen({super.key});

  // Recorte da marca (sem a margem branca do app icon) para o splash ficar
  // visualmente idêntico ao splash nativo.
  static const String logoAsset = 'assets/branding/flowai_splash_logo.png';

  @override
  State<AppSplashScreen> createState() => _AppSplashScreenState();
}

class _AppSplashScreenState extends State<AppSplashScreen>
    with SingleTickerProviderStateMixin {
  late final AnimationController _vehicleController = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 2200),
  );
  bool? _animationsDisabled;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    final animationsDisabled = MediaQuery.of(context).disableAnimations;
    if (_animationsDisabled == animationsDisabled) return;
    _animationsDisabled = animationsDisabled;
    if (animationsDisabled) {
      _vehicleController.stop();
    } else {
      _vehicleController.repeat();
    }
  }

  @override
  void dispose() {
    _vehicleController.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final size = MediaQuery.sizeOf(context);
    final shortest = size.shortestSide;
    final logoSize = (shortest * 0.30).clamp(96.0, 180.0);
    final trackWidth = (size.width * 0.58).clamp(150.0, 220.0).toDouble();

    return AnnotatedRegion<SystemUiOverlayStyle>(
      value: SystemUiOverlayStyle.light.copyWith(
        statusBarColor: AppAppearance.paletteTransparent,
        systemNavigationBarColor: AppAppearance.background,
        statusBarIconBrightness: Brightness.dark,
        statusBarBrightness: Brightness.light,
        systemNavigationBarIconBrightness: Brightness.dark,
      ),
      child: Material(
        color: AppAppearance.background,
        child: Stack(
          children: [
            Center(
              child: Padding(
                padding: const EdgeInsets.all(24),
                child: Image.asset(
                  AppSplashScreen.logoAsset,
                  height: logoSize,
                  fit: BoxFit.contain,
                  filterQuality: FilterQuality.high,
                  // Sem animação: a tela nativa já mostra a mesma marca, então
                  // o logo aparece parado desde o primeiro frame.
                  gaplessPlayback: true,
                  errorBuilder: (context, error, stack) =>
                      const SizedBox.shrink(),
                ),
              ),
            ),
            // Veículos em movimento mantêm a indicação de carregamento sem
            // adicionar atividade ao bootstrap.
            Positioned(
              left: 0,
              right: 0,
              bottom: size.height * 0.18,
              child: Center(
                child: SizedBox(
                  width: trackWidth,
                  height: 36,
                  child: AnimatedBuilder(
                    animation: _vehicleController,
                    builder: (context, _) {
                      final carProgress = _vehicleController.value;
                      final motoProgress = (carProgress + 0.52) % 1.0;
                      const vehicleSize = 24.0;
                      final travelWidth = trackWidth + vehicleSize;

                      return Stack(
                        clipBehavior: Clip.none,
                        children: [
                          Positioned(
                            left: 0,
                            right: 0,
                            top: 17,
                            child: Container(
                              height: 2,
                              color: AppAppearance.driverNavigationShadow,
                            ),
                          ),
                          Positioned(
                            left: carProgress * travelWidth - vehicleSize,
                            top: 5,
                            child: const Icon(
                              Icons.directions_car_filled_rounded,
                              size: vehicleSize,
                              color: AppAppearance.mapMarkerBorderColor,
                            ),
                          ),
                          Positioned(
                            left: motoProgress * travelWidth - vehicleSize,
                            top: 5,
                            child: const Icon(
                              Icons.two_wheeler_rounded,
                              size: vehicleSize,
                              color: AppAppearance.colorFF4A4A4A,
                            ),
                          ),
                        ],
                      );
                    },
                  ),
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

/// Raiz mostrada no primeiro frame: exibe [AppSplashScreen] e troca para o
/// app real assim que [bootstrap] termina.
class SplashGate extends StatefulWidget {
  const SplashGate({super.key, required this.bootstrap, required this.app});

  final Future<void> Function() bootstrap;
  final Widget app;

  @override
  State<SplashGate> createState() => _SplashGateState();
}

class _SplashGateState extends State<SplashGate> {
  late Future<void> _ready;

  @override
  void initState() {
    super.initState();
    _ready = widget.bootstrap();
  }

  void _retry() {
    setState(() {
      _ready = widget.bootstrap();
    });
  }

  @override
  Widget build(BuildContext context) {
    return Directionality(
      textDirection: TextDirection.ltr,
      child: FutureBuilder<void>(
        future: _ready,
        builder: (context, snapshot) {
          if (snapshot.connectionState != ConnectionState.done) {
            return const AppSplashScreen();
          }
          if (snapshot.hasError) {
            return _StartupErrorScreen(onRetry: _retry);
          }
          return widget.app;
        },
      ),
    );
  }
}

class _StartupErrorScreen extends StatelessWidget {
  const _StartupErrorScreen({required this.onRetry});

  final VoidCallback onRetry;

  @override
  Widget build(BuildContext context) => Scaffold(
    backgroundColor: AppAppearance.background,
    body: Center(
      child: Padding(
        padding: const EdgeInsets.all(AppAppearance.spacing24),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            const Icon(
              Icons.wifi_off_rounded,
              size: AppAppearance.iconLarge,
              color: AppAppearance.muted,
            ),
            const SizedBox(height: AppAppearance.spacing16),
            Text(
              'Não foi possível iniciar o aplicativo.',
              textAlign: TextAlign.center,
              style: Theme.of(context).textTheme.titleMedium,
            ),
            const SizedBox(height: AppAppearance.spacing16),
            FilledButton.icon(
              onPressed: onRetry,
              icon: const Icon(Icons.refresh_rounded),
              label: const Text('Tentar novamente'),
            ),
          ],
        ),
      ),
    ),
  );
}
