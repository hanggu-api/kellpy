import 'dart:async';

import 'package:flutter/material.dart';
import 'package:go_router/go_router.dart';
import 'package:provider/provider.dart';

import '../../providers/auth_provider.dart';
import '../../services/face_liveness_native.dart';
import '../../services/verification_service.dart';
import '../../theme/brand_theme.dart';
import '../../widgets/screen_layout_body.dart';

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
            padding: const EdgeInsets.fromLTRB(20, 8, 20, 32),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                const SizedBox(height: 16),
                const Text(
                  'Confirmar que é você',
                  style: TextStyle(
                    fontSize: 26,
                    fontWeight: FontWeight.w900,
                    color: BrandColors.ink,
                    letterSpacing: -0.6,
                  ),
                ),
                const SizedBox(height: 8),
                const Text(
                  'Usamos reconhecimento facial oficial de AWS para garantir que '
                  'a conta é realmente sua. Nenhuma imagem sua fica no app.',
                  style: TextStyle(fontSize: 14, color: BrandColors.muted),
                ),
                const SizedBox(height: 22),
                if (_loading)
                  const Padding(
                    padding: EdgeInsets.only(top: 40),
                    child: Center(child: CircularProgressIndicator()),
                  )
                else if (_error != null)
                  _MessageCard(
                    icon: Icons.cloud_off_rounded,
                    color: Colors.red.shade700,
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
                    color: BrandColors.success,
                    title: 'Identidade verificada ✓',
                    body: 'Você pode usar o VeloDireto normalmente.',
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
                        color: Colors.red.shade700,
                        title: 'Verificação não aprovada',
                        body:
                            _status!.rejectionReason ??
                            'Os dados de identidade não puderam ser confirmados.',
                      ),
                      const SizedBox(height: 14),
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
            size: 44,
            color: BrandColors.primary,
          ),
          const SizedBox(height: 12),
          const Text(
            'Consentimento de verificação',
            style: TextStyle(
              fontSize: 17,
              fontWeight: FontWeight.w800,
              color: BrandColors.ink,
            ),
          ),
          const SizedBox(height: 8),
          const Text(
            'Autorizo a captura temporária do meu rosto somente para o '
            'desafio de liveness (movimento + luz) e a conferência de '
            'identidade. A imagem não é armazenada no banco e a sessão expira '
            'automaticamente.',
            style: TextStyle(
              fontSize: 13.5,
              height: 1.4,
              color: BrandColors.muted,
            ),
          ),
          if (notice != null) ...[
            const SizedBox(height: 10),
            Text(
              notice!,
              style: const TextStyle(fontSize: 13, color: Colors.orange),
            ),
          ],
          const SizedBox(height: 16),
          if (working)
            const Center(child: CircularProgressIndicator())
          else
            FilledButton.icon(
              onPressed: onStart,
              style: FilledButton.styleFrom(
                backgroundColor: BrandColors.primary,
                minimumSize: const Size.fromHeight(52),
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
          Icon(icon, size: 42, color: color),
          const SizedBox(height: 10),
          Text(
            title,
            style: const TextStyle(
              fontSize: 17,
              fontWeight: FontWeight.w800,
              color: BrandColors.ink,
            ),
          ),
          const SizedBox(height: 6),
          Text(
            body,
            style: const TextStyle(
              fontSize: 13.5,
              height: 1.4,
              color: BrandColors.muted,
            ),
          ),
          if (action != null) ...[const SizedBox(height: 8), action!],
        ],
      ),
    );
  }
}
