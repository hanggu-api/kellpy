import 'package:flutter/material.dart';
import 'package:go_router/go_router.dart';
import 'package:provider/provider.dart';

import '../providers/auth_provider.dart';
import '../services/verification_service.dart';
import '../theme/app_appearance.dart';
import '../theme/brand_theme.dart';

/// Franja compacta de estado de verificación (identidad / documentos / vehículo).
///
/// No bloquea nada: solo informa y lleva a la pantalla de verificación al tocar,
/// cuando el estado requiere acción (pendiente o rechazada).
class VerificationStatusBar extends StatefulWidget {
  const VerificationStatusBar({super.key});

  @override
  State<VerificationStatusBar> createState() => _VerificationStatusBarState();
}

class _VerificationStatusBarState extends State<VerificationStatusBar> {
  late final VerificationService _service;
  VerificationStatusInfo? _status;
  bool _loading = true;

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
    try {
      final status = await _service.getStatus();
      if (!mounted) return;
      setState(() => _status = status);
    } catch (_) {
      // Sin red / no existente -> ocultamos la franja.
    } finally {
      if (mounted) setState(() => _loading = false);
    }
  }

  void _open() {
    final isProvider = context.read<AuthProvider>().isProvider;
    context.go(isProvider ? '/provider/verification' : '/client/verification');
  }

  @override
  Widget build(BuildContext context) {
    final auth = context.read<AuthProvider>();
    if (!auth.isProvider) {
      return const SizedBox.shrink(); // Cliente não precisa de verificação
    }
    if (_loading || _status == null) return const SizedBox.shrink();
    final status = _status!;
    final Color color;
    final String text;
    final IconData icon;
    if (status.isApproved) {
      return const SizedBox.shrink(); // aprovado: não ocupa espaço
    } else if (status.isPending || status.status == null) {
      color = BrandColors.primary;
      icon = Icons.verified_user_rounded;
      text = status.isPending
          ? 'Verificación en análisis'
          : 'Completa tu verificación';
    } else {
      color = AppAppearance.paletteRed.shade700;
      icon = Icons.error_rounded;
      text = 'Verificación rechazada — revisar';
    }
    return GestureDetector(
      onTap: _open,
      child: Container(
        padding: const EdgeInsets.fromLTRB(
          AppAppearance.spacing14,
          AppAppearance.spacing12,
          AppAppearance.spacing14,
          AppAppearance.spacing12,
        ),
        decoration: BoxDecoration(
          color: color.withValues(alpha: .12),
          borderRadius: BorderRadius.circular(AppAppearance.radiusMedium),
        ),
        child: Row(
          children: [
            Icon(icon, size: AppAppearance.layoutSize22, color: color),
            const SizedBox(width: AppAppearance.spacing10),
            Expanded(
              child: Text(
                text,
                style: TextStyle(
                  fontSize: AppAppearance.fontSizeSmallHalf,
                  fontWeight: AppAppearance.fontWeightBold,
                  color: color,
                ),
              ),
            ),
            Icon(
              Icons.chevron_right_rounded,
              size: AppAppearance.layoutSize18,
              color: color,
            ),
          ],
        ),
      ),
    );
  }
}
