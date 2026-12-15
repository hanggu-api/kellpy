import 'package:flutter/material.dart';
import 'package:go_router/go_router.dart';
import 'package:provider/provider.dart';
import 'package:url_launcher/url_launcher.dart';

import '../../services/store_cart.dart';
import '../../theme/brand_theme.dart';
import '../../widgets/remote_asset_image.dart';
import 'package:flowai/theme/app_appearance.dart';

class PublicHomeScreen extends StatefulWidget {
  const PublicHomeScreen({super.key});

  @override
  State<PublicHomeScreen> createState() => _PublicHomeScreenState();
}

class _PublicHomeScreenState extends State<PublicHomeScreen> {
  StoreCart? _cart;
  bool _routePending = false;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    final cart = Provider.of<StoreCart?>(context);
    if (!identical(_cart, cart)) {
      _cart?.removeListener(_restoreCartStore);
      _cart = cart;
      _cart?.addListener(_restoreCartStore);
    }
    _restoreCartStore();
  }

  void _restoreCartStore() {
    final route = _cart?.activeRoute;
    if (route == null || _routePending) return;
    _routePending = true;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      _routePending = false;
      if (!mounted || _cart?.activeRoute != route) return;
      final router = GoRouter.maybeOf(context);
      if (router != null && router.state.uri.toString() != route) {
        router.go(route);
      }
    });
  }

  @override
  void dispose() {
    _cart?.removeListener(_restoreCartStore);
    super.dispose();
  }

  Future<void> _openContactLink(BuildContext context, Uri uri) async {
    if (!await launchUrl(uri, mode: LaunchMode.externalApplication) &&
        context.mounted) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Não foi possível abrir este contato.')),
      );
    }
  }

  @override
  Widget build(BuildContext context) {
    final isDark = MediaQuery.platformBrightnessOf(context) == Brightness.dark;
    final background = isDark ? AppAppearance.ink : BrandColors.background;
    final surface = isDark ? AppAppearance.colorFF1D1D1D : BrandColors.surface;
    final ink = isDark ? AppAppearance.colorFFF5F5F5 : BrandColors.ink;
    final muted = isDark ? AppAppearance.colorFFB8B8B8 : BrandColors.muted;
    final divider = isDark
        ? AppAppearance.colorFF3A3A3A
        : BrandColors.inputBorder;

    return Scaffold(
      backgroundColor: background,
      body: SafeArea(
        child: LayoutBuilder(
          builder: (context, constraints) {
            final compact = constraints.maxWidth < 760;
            final horizontalPadding = AppAppearance.pageGutter(context);
            return SingleChildScrollView(
              child: Center(
                child: ConstrainedBox(
                  constraints: const BoxConstraints(maxWidth: 1200),
                  child: Padding(
                    padding: EdgeInsets.symmetric(
                      horizontal: horizontalPadding,
                      vertical: compact ? 16 : 22,
                    ),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        _Header(ink: ink, muted: muted, compact: compact),
                        SizedBox(height: compact ? 32 : 42),
                        _Hero(
                          compact: compact,
                          surface: surface,
                          ink: ink,
                          muted: muted,
                          isDark: isDark,
                        ),
                        SizedBox(height: compact ? 42 : 72),
                        Divider(height: 1, color: divider),
                        SizedBox(height: compact ? 34 : 54),
                        Text(
                          'Uma plataforma para os dois lados da viagem',
                          style: TextStyle(
                            color: ink,
                            fontSize: compact ? 26 : 34,
                            fontWeight: AppAppearance.fontWeightExtraBold,
                            height: 1.15,
                            letterSpacing: AppAppearance.letterSpacingMinus0_8,
                          ),
                        ),
                        const SizedBox(height: 24),
                        _AudienceSections(
                          compact: compact,
                          ink: ink,
                          muted: muted,
                          divider: divider,
                        ),
                        SizedBox(height: compact ? 40 : 68),
                        Container(
                          color: surface,
                          padding: EdgeInsets.all(compact ? 22 : 32),
                          child: _PaymentSection(
                            compact: compact,
                            ink: ink,
                            muted: muted,
                          ),
                        ),
                        SizedBox(height: compact ? 38 : 62),
                        Divider(height: 1, color: divider),
                        const SizedBox(height: 22),
                        Text(
                          'VeloDireto',
                          style: TextStyle(
                            color: ink,
                            fontWeight: AppAppearance.fontWeightExtraBold,
                            fontSize: AppAppearance.fontSizeTitle,
                          ),
                        ),
                        const SizedBox(height: 6),
                        Text(
                          'Plataforma digital que conecta passageiros e motoristas para viagens locais. A disponibilidade e as formas de pagamento podem variar conforme a cidade.',
                          style: TextStyle(
                            color: muted,
                            fontSize: AppAppearance.fontSizeSmall,
                            height: 1.5,
                          ),
                        ),
                        const SizedBox(height: 18),
                        Text(
                          'Contato',
                          style: TextStyle(
                            color: ink,
                            fontWeight: AppAppearance.fontWeightBold,
                            fontSize: AppAppearance.fontSizeBodyCompact,
                          ),
                        ),
                        Wrap(
                          spacing: 8,
                          runSpacing: 4,
                          children: [
                            TextButton.icon(
                              onPressed: () => _openContactLink(
                                context,
                                Uri(
                                  scheme: 'mailto',
                                  path: 'carrobomebarato@gmail.com',
                                ),
                              ),
                              icon: const Icon(Icons.email_outlined),
                              label: const Text('carrobomebarato@gmail.com'),
                              style: AppAppearance.textButtonStyle(
                                foregroundColor: ink,
                              ),
                            ),
                            TextButton.icon(
                              onPressed: () => _openContactLink(
                                context,
                                Uri(scheme: 'tel', path: '+5599996453068'),
                              ),
                              icon: const Icon(Icons.phone_outlined),
                              label: const Text('+55 (99) 99645-3068'),
                              style: AppAppearance.textButtonStyle(
                                foregroundColor: ink,
                              ),
                            ),
                          ],
                        ),
                      ],
                    ),
                  ),
                ),
              ),
            );
          },
        ),
      ),
    );
  }
}

class _Header extends StatelessWidget {
  const _Header({
    required this.ink,
    required this.muted,
    required this.compact,
  });

  final Color ink;
  final Color muted;
  final bool compact;

  @override
  Widget build(BuildContext context) {
    return Row(
      children: [
        Text(
          'VeloDireto',
          style: TextStyle(
            color: ink,
            fontWeight: AppAppearance.fontWeightBlack,
            fontSize: AppAppearance.fontSizeHeadingSmall,
            letterSpacing: AppAppearance.letterSpacingMinus0_7,
          ),
        ),
        const Spacer(),
        if (!compact)
          Text(
            'Passageiros e motoristas',
            style: TextStyle(
              color: muted,
              fontSize: AppAppearance.fontSizeBody,
            ),
          ),
        TextButton(
          onPressed: () => context.go('/login'),
          child: const Text('Entrar'),
        ),
      ],
    );
  }
}

class _Hero extends StatelessWidget {
  const _Hero({
    required this.compact,
    required this.surface,
    required this.ink,
    required this.muted,
    required this.isDark,
  });

  final bool compact;
  final Color surface;
  final Color ink;
  final Color muted;
  final bool isDark;

  @override
  Widget build(BuildContext context) {
    final copy = Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          'Sua cidade em movimento.',
          style: TextStyle(
            color: ink,
            fontSize: compact ? 42 : 58,
            fontWeight: AppAppearance.fontWeightBlack,
            height: 1.02,
            letterSpacing: AppAppearance.letterSpacingMinus2_2,
          ),
        ),
        const SizedBox(height: 18),
        ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 490),
          child: Text(
            'O VeloDireto conecta pessoas a motoristas locais para solicitar ou oferecer corridas pelo aplicativo.',
            style: TextStyle(
              color: muted,
              fontSize: AppAppearance.fontSizeLarge,
              height: 1.5,
            ),
          ),
        ),
        const SizedBox(height: 24),
        Wrap(
          spacing: 12,
          runSpacing: 12,
          children: [
            FilledButton(
              onPressed: () => context.go('/register'),
              style: AppAppearance.filledButtonStyle(
                backgroundColor: isDark
                    ? AppAppearance.paletteWhite
                    : AppAppearance.paletteBlack,
                foregroundColor: isDark
                    ? AppAppearance.paletteBlack
                    : AppAppearance.paletteWhite,
              ),
              child: const Text('Criar conta'),
            ),
            OutlinedButton(
              onPressed: () => context.go('/login'),
              style: AppAppearance.outlinedButtonStyle(
                foregroundColor: ink,
                side: BorderSide(color: muted.withValues(alpha: 0.45)),
                minimumSize: const Size(110, 52),
              ),
              child: const Text('Entrar'),
            ),
          ],
        ),
        const SizedBox(height: 12),
        Text(
          'Na criação da conta, escolha Passageiro ou Motorista.',
          style: TextStyle(color: muted, fontSize: AppAppearance.fontSizeSmall),
        ),
      ],
    );

    final image = ClipRRect(
      borderRadius: BorderRadius.circular(BrandColors.radiusCard),
      child: ColoredBox(
        color: surface,
        child: Padding(
          padding: const EdgeInsets.all(18),
          child: RemoteAssetImage(
            assetPath: 'assets/icon/icone2/taxi.webp',
            semanticLabel: 'Ilustração de um táxi para viagens locais',
            fit: BoxFit.contain,
            height: compact ? 250 : 360,
            width: double.infinity,
            fallbackToLocal: false,
          ),
        ),
      ),
    );

    if (compact) {
      return Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [copy, const SizedBox(height: 24), image],
      );
    }

    return Row(
      crossAxisAlignment: CrossAxisAlignment.center,
      children: [
        Expanded(flex: 6, child: copy),
        const SizedBox(width: 42),
        Expanded(flex: 5, child: image),
      ],
    );
  }
}

class _AudienceSections extends StatelessWidget {
  const _AudienceSections({
    required this.compact,
    required this.ink,
    required this.muted,
    required this.divider,
  });

  final bool compact;
  final Color ink;
  final Color muted;
  final Color divider;

  @override
  Widget build(BuildContext context) {
    final passenger = _AudienceCopy(
      title: 'Para passageiros',
      body:
          'Solicite uma viagem pelo app, acompanhe a corrida e escolha entre as formas de pagamento disponíveis.',
      icon: Icons.person_pin_circle_outlined,
      ink: ink,
      muted: muted,
    );
    final driver = _AudienceCopy(
      title: 'Para motoristas',
      body:
          'Cadastre seus dados e veículo, conclua a verificação de recebimento e acompanhe suas corridas pelo app.',
      icon: Icons.directions_car_outlined,
      ink: ink,
      muted: muted,
    );

    if (compact) {
      return Column(
        children: [
          passenger,
          Divider(height: 32, color: divider),
          driver,
        ],
      );
    }
    return Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Expanded(child: passenger),
        SizedBox(
          height: 112,
          child: VerticalDivider(width: 48, color: divider),
        ),
        Expanded(child: driver),
      ],
    );
  }
}

class _AudienceCopy extends StatelessWidget {
  const _AudienceCopy({
    required this.title,
    required this.body,
    required this.icon,
    required this.ink,
    required this.muted,
  });

  final String title;
  final String body;
  final IconData icon;
  final Color ink;
  final Color muted;

  @override
  Widget build(BuildContext context) {
    return Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Icon(icon, size: 28, color: ink),
        const SizedBox(width: 14),
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                title,
                style: TextStyle(
                  color: ink,
                  fontSize: AppAppearance.fontSizeTitleLarge,
                  fontWeight: AppAppearance.fontWeightExtraBold,
                ),
              ),
              const SizedBox(height: 8),
              Text(
                body,
                style: TextStyle(
                  color: muted,
                  fontSize: AppAppearance.fontSizeBodyCompact,
                  height: 1.5,
                ),
              ),
            ],
          ),
        ),
      ],
    );
  }
}

class _PaymentSection extends StatelessWidget {
  const _PaymentSection({
    required this.compact,
    required this.ink,
    required this.muted,
  });

  final bool compact;
  final Color ink;
  final Color muted;

  @override
  Widget build(BuildContext context) {
    final content = Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          'Pagamento processado pela plataforma',
          style: TextStyle(
            color: ink,
            fontSize: compact ? 21 : 25,
            fontWeight: AppAppearance.fontWeightExtraBold,
          ),
        ),
        const SizedBox(height: 10),
        Text(
          'O passageiro paga pelo app. Após a conclusão da corrida, a plataforma encaminha ao motorista o valor correspondente, sujeito à verificação da conta de recebimento.',
          style: TextStyle(
            color: muted,
            fontSize: AppAppearance.fontSizeBodyCompact,
            height: 1.5,
          ),
        ),
      ],
    );

    if (compact) {
      return Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Icon(Icons.swap_horiz_rounded, size: 30, color: ink),
          const SizedBox(height: 16),
          content,
        ],
      );
    }
    return Row(
      children: [
        Icon(Icons.swap_horiz_rounded, size: 36, color: ink),
        const SizedBox(width: 22),
        Expanded(child: content),
      ],
    );
  }
}
