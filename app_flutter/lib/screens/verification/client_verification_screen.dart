import 'dart:async';

import 'package:flutter/material.dart';
import '../../theme/app_appearance.dart';
import 'package:go_router/go_router.dart';
import 'package:provider/provider.dart';

import '../../providers/auth_provider.dart';
import '../../services/face_liveness_native.dart';
import '../../services/verification_service.dart';
import '../../theme/brand_theme.dart';
import '../../widgets/screen_layout_body.dart';
import '../../widgets/skeleton.dart';

/// Verificação facial do cliente via AWS Rekognition Face Liveness.
///
/// O app NÃO faz uma selfie simples: cria uma sessão de liveness no backend
/// (anti-spoofing oficial da AWS) e dispara o SDK nativo no dispositivo.
class ClientVerificationScreen extends StatefulWidget {
  const ClientVerificationScreen({super.key});

  @override
  State<ClientVerificationScreen> createState() =>
      _ClientVerificationScreenState();
}

class _ClientVerificationScreenState extends State<ClientVerificationScreen> {
  late final VerificationService _service;
  VerificationStatusInfo? _status;
  bool _loading = true;
  bool _working = false;
  String? _error;
  String? _notice;
  String _screenTitle = 'Verificação de identidade';

  @override
  void initState() {
    super.initState();
    _service = VerificationService(
      tokenProvider: () => context.read<AuthProvider>().token,
    );
    _refresh();
  }

  @override
  void dispose() {
    _service.dispose();
    super.dispose();
  }

  Future<void> _refresh() async {
    setState(() {
      _loading = true;
      _error = null;
    });
    try {
      final status = await _service.getStatus();
      if (!mounted) return;
      setState(() => _status = status);
    } catch (e) {
      if (!mounted) return;
      setState(() => _error = e.toString().replaceFirst('Exception: ', ''));
    } finally {
      if (mounted) setState(() => _loading = false);
    }
  }

  Future<void> _startLiveness() async {
    setState(() {
      _working = true;
      _error = null;
      _notice = null;
    });
    try {
      final session = await _service.startClientLiveness(consent: true);
      if (!mounted) return;

      if (!await FaceLivenessNative.isSupported()) {
        if (!mounted) return;
        setState(() {
          _notice =
              'Desafio de liveness disponível apenas no app Android/iOS. '
              'Sua verificação ficou pendente e poderá ser concluída no celular.';
        });
        return;
      }

      final credentials = await _service.getLivenessCredentials();
      await FaceLivenessNative.start(
        sessionId: session.sessionId,
        credentials: credentials,
      );

      // Rekognition processa em alguns segundos; consulta até concluir.
      for (var i = 0; i < 10; i++) {
        await Future<void>.delayed(const Duration(seconds: 2));
        if (!mounted) return;
        final result = await _service.getLivenessResult(session.sessionId);
        if (result.status != 'PENDING') break;
      }
      await _refresh();
    } on FaceLivenessUnavailableException catch (e) {
      if (!mounted) return;
      setState(() => _notice = e.message);
    } catch (e) {
      if (!mounted) return;
      setState(() => _error = e.toString().replaceFirst('Exception: ', ''));
    } finally {
      if (mounted) setState(() => _working = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: Text(_screenTitle)),
      body: ScreenLayoutBody(
        screenKey: 'client_verification',
        tokenProvider: () => context.read<AuthProvider>().token,
        loadingWidget: const ClientScreenSkeleton(itemCount: 2),
        renderScreenTitle: false,
        onLayoutLoaded: (layout) {
          final title = layout.screenTitle;
          if (mounted && title != null && title != _screenTitle) {
            setState(() => _screenTitle = title);
          }
        },
        actions: {
          'verification.client.start_liveness': (_) async => _startLiveness(),
          'navigation.client.home': (_) async => context.go('/client/home'),
        },
        child: SafeArea(
          child: SingleChildScrollView(
            padding: EdgeInsets.fromLTRB(
              AppAppearance.pageGutter(context),
              AppAppearance.spacing8,
              AppAppearance.pageGutter(context),
              AppAppearance.spacing32,
            ),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                const SizedBox(height: AppAppearance.layoutSize16),
                const Text(
                  'Confirmar que é você',
                  style: TextStyle(
                    fontSize: AppAppearance.fontSizeDisplayLarge,
                    fontWeight: AppAppearance.fontWeightBlack,
                    color: BrandColors.ink,
                    letterSpacing: AppAppearance.letterSpacingMinus0_6,
                  ),
                ),
                const SizedBox(height: AppAppearance.layoutSize8),
                const Text(
                  'Usamos reconhecimento facial oficial de AWS para garantir que '
                  'a conta é realmente sua. Nenhuma imagem sua fica no app.',
                  style: TextStyle(
                    fontSize: AppAppearance.fontSizeBody,
                    color: BrandColors.muted,
                  ),
                ),
                const SizedBox(height: AppAppearance.layoutSize22),
                if (_loading)
                  const Padding(
                    padding: EdgeInsets.only(top: AppAppearance.spacing16),
                    child: ClientListCardSkeletonList(itemCount: 2),
                  )
                else if (_error != null)
                  _MessageCard(
                    icon: Icons.cloud_off_rounded,
                    color: AppAppearance.appRed,
                    title: 'Não foi possível consultar',
                    body: '$_error\nVerifique sua conexão e tente novamente.',
                    action: TextButton(
                      onPressed: _working ? null : _refresh,
                      child: const Text('Tentar novamente'),
                    ),
                  )
                else if (_status == null || _status!.status == null)
                  _ConsentCard(
                    notice: _notice,
                    working: _working,
                    onStart: _startLiveness,
                  )
                else if (_status!.isApproved)
                  _MessageCard(
                    icon: Icons.verified_rounded,
                    color: BrandColors.positive,
                    title: 'Identidade verificada ✓',
                    body: 'Você pode usar o Killpy normalmente.',
                  )
                else if (_status!.isPending)
                  _MessageCard(
                    icon: Icons.manage_search_rounded,
                    color: BrandColors.primary,
                    title: 'Em análise',
                    body:
                        'Sua verificação facial está sendo analisada. '
                        'Você poderá refazer se não for confirmada.',
                  )
                else
                  Column(
                    children: [
                      _MessageCard(
                        icon: Icons.error_rounded,
                        color: AppAppearance.appRed,
                        title: 'Verificação não aprovada',
                        body:
                            _status!.rejectionReason ??
                            'Os dados de identidade não puderam ser confirmados.',
                      ),
                      const SizedBox(height: AppAppearance.layoutSize14),
                      _ConsentCard(
                        notice: _notice,
                        working: _working,
                        onRetry: true,
                        onStart: _startLiveness,
                      ),
                    ],
                  ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

class _ConsentCard extends StatelessWidget {
  const _ConsentCard({
    this.notice,
    this.working = false,
    this.onRetry = false,
    this.onStart,
  });

  final String? notice;
  final bool working;
  final bool onRetry;
  final VoidCallback? onStart;

  @override
  Widget build(BuildContext context) {
    return SoftCard(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          const Icon(
            Icons.face_retouching_natural_rounded,
            size: AppAppearance.layoutSize44,
            color: BrandColors.primary,
          ),
          const SizedBox(height: AppAppearance.layoutSize12),
          const Text(
            'Consentimento de verificação',
            style: TextStyle(
              fontSize: AppAppearance.fontSizeLarge,
              fontWeight: AppAppearance.fontWeightExtraBold,
              color: BrandColors.ink,
            ),
          ),
          const SizedBox(height: AppAppearance.layoutSize8),
          const Text(
            'Autorizo a captura temporária do meu rosto somente para o '
            'desafio de liveness (movimento + luz) e a conferência de '
            'identidade. A imagem não é armazenada no banco e a sessão expira '
            'automaticamente.',
            style: TextStyle(
              fontSize: AppAppearance.fontSizeSmallHalf,
              height: AppAppearance.layoutSize1_4,
              color: BrandColors.muted,
            ),
          ),
          if (notice != null) ...[
            const SizedBox(height: AppAppearance.layoutSize10),
            Text(
              notice!,
              style: const TextStyle(
                fontSize: AppAppearance.fontSizeSmall,
                color: AppAppearance.paletteOrange,
              ),
            ),
          ],
          const SizedBox(height: AppAppearance.layoutSize16),
          if (working)
            const Center(child: CircularProgressIndicator())
          else
            FilledButton.icon(
              onPressed: onStart,
              style: AppAppearance.filledButtonStyle(
                backgroundColor: BrandColors.primary,
                minimumSize: const Size.fromHeight(AppAppearance.layoutSize52),
              ),
              icon: const Icon(Icons.face_rounded),
              label: Text(
                onRetry
                    ? 'Tentar verificação novamente'
                    : 'Iniciar verificação facial',
              ),
            ),
        ],
      ),
    );
  }
}

class _MessageCard extends StatelessWidget {
  const _MessageCard({
    required this.icon,
    required this.color,
    required this.title,
    required this.body,
    this.action,
  });

  final IconData icon;
  final Color color;
  final String title;
  final String body;
  final Widget? action;

  @override
  Widget build(BuildContext context) {
    return SoftCard(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Icon(icon, size: AppAppearance.layoutSize42, color: color),
          const SizedBox(height: AppAppearance.layoutSize10),
          Text(
            title,
            style: const TextStyle(
              fontSize: AppAppearance.fontSizeLarge,
              fontWeight: AppAppearance.fontWeightExtraBold,
              color: BrandColors.ink,
            ),
          ),
          const SizedBox(height: AppAppearance.layoutSize6),
          Text(
            body,
            style: const TextStyle(
              fontSize: AppAppearance.fontSizeSmallHalf,
              height: AppAppearance.layoutSize1_4,
              color: BrandColors.muted,
            ),
          ),
          if (action != null) ...[
            const SizedBox(height: AppAppearance.layoutSize8),
            action!,
          ],
        ],
      ),
    );
  }
}
