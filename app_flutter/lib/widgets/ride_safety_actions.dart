import 'dart:async';

import 'package:flutter/material.dart';
import 'package:go_router/go_router.dart';
import 'package:provider/provider.dart';
import 'package:share_plus/share_plus.dart';

import '../providers/auth_provider.dart';
import '../services/ride_safety_service.dart';
import '../theme/app_appearance.dart';
import 'app_ui/app_dialog.dart';

class RideSafetyActions extends StatefulWidget {
  const RideSafetyActions({
    super.key,
    required this.serviceId,
    required this.status,
    required this.trustedContactsRoute,
    this.showRevokeLink = true,
  });

  final String serviceId;
  final String status;
  final String trustedContactsRoute;
  final bool showRevokeLink;

  @override
  State<RideSafetyActions> createState() => _RideSafetyActionsState();
}

class _RideSafetyActionsState extends State<RideSafetyActions> {
  static const _availableStatuses = {
    'PENDING',
    'OFFERED',
    'ACCEPTED',
    'MISSED_PICKUP',
    'ARRIVED',
    'IN_PROGRESS',
  };

  String? _busyAction;

  RideSafetyService get _service =>
      RideSafetyService(token: context.read<AuthProvider>().token);

  Future<void> _shareLink() async {
    if (_busyAction != null) return;
    setState(() => _busyAction = 'share');
    try {
      final url = await _service.createShareLink(widget.serviceId);
      if (!mounted) return;
      await SharePlus.instance.share(
        ShareParams(
          text:
              'Acompanhe a localização e o andamento da corrida: $url\nO link funciona somente até o fim da corrida.',
        ),
      );
    } catch (error) {
      if (mounted) _showError(error);
    } finally {
      if (mounted) setState(() => _busyAction = null);
    }
  }

  Future<void> _sendSos() async {
    final confirmed = await showAppConfirmationDialog(
      context: context,
      title: 'Enviar SOS?',
      message:
          'Um SMS com o link de acompanhamento será enviado aos seus contatos de confiança. Isso não aciona os serviços de emergência. Em perigo imediato, ligue para o número de emergência local.',
      confirmLabel: 'Enviar SOS',
      isDestructive: true,
    );
    if (confirmed != true || !mounted || _busyAction != null) return;

    setState(() => _busyAction = 'sos');
    try {
      final response = await _service.sendSos(widget.serviceId);
      if (!mounted) return;
      final count = (response['acceptedByProvider'] as num?)?.toInt() ?? 0;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(
            'O provedor aceitou o envio de SMS para $count contato(s). Isso não aciona os serviços de emergência.',
          ),
          duration: const Duration(seconds: 6),
        ),
      );
    } catch (error) {
      if (mounted) _showError(error);
    } finally {
      if (mounted) setState(() => _busyAction = null);
    }
  }

  Future<void> _revokeLinks() async {
    final confirmed = await showAppConfirmationDialog(
      context: context,
      title: 'Revogar links?',
      message:
          'Os links de acompanhamento desta corrida deixarão de funcionar para todas as pessoas que os receberam.',
      confirmLabel: 'Revogar links',
      isDestructive: true,
    );
    if (confirmed != true || !mounted || _busyAction != null) return;

    setState(() => _busyAction = 'revoke');
    try {
      await _service.revokeShareLink(widget.serviceId);
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Links de acompanhamento revogados.')),
      );
    } catch (error) {
      if (mounted) _showError(error);
    } finally {
      if (mounted) setState(() => _busyAction = null);
    }
  }

  void _showError(Object error) {
    final message = error.toString().replaceFirst('Exception: ', '');
    final needsContacts = message.contains('Cadastre pelo menos um contato');
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Text(message),
        action: needsContacts
            ? SnackBarAction(
                label: 'Cadastrar',
                onPressed: () {
                  context.push(widget.trustedContactsRoute);
                },
              )
            : null,
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    if (!_availableStatuses.contains(widget.status)) {
      return const SizedBox.shrink();
    }

    return Padding(
      padding: const EdgeInsets.only(top: AppAppearance.spacing12),
      child: Row(
        children: [
          Expanded(
            child: OutlinedButton.icon(
              key: ValueKey('ride-safety-share-${widget.serviceId}'),
              onPressed: _busyAction == null ? _shareLink : null,
              icon: _busyAction == 'share'
                  ? const SizedBox(
                      width: 18,
                      height: 18,
                      child: CircularProgressIndicator(strokeWidth: 2),
                    )
                  : const Icon(Icons.share_rounded),
              label: const Text('Enviar link'),
              style: AppAppearance.outlinedButtonStyle(
                minimumSize: const Size.fromHeight(52),
              ),
            ),
          ),
          const SizedBox(width: AppAppearance.spacing8),
          Expanded(
            child: ElevatedButton.icon(
              key: ValueKey('ride-safety-sos-${widget.serviceId}'),
              onPressed: _busyAction == null ? _sendSos : null,
              icon: _busyAction == 'sos'
                  ? const SizedBox(
                      width: 18,
                      height: 18,
                      child: CircularProgressIndicator(
                        strokeWidth: 2,
                        color: AppAppearance.paletteWhite,
                      ),
                    )
                  : const Icon(Icons.emergency_rounded),
              label: const Text('SOS'),
              style: AppAppearance.elevatedButtonStyle(
                backgroundColor: AppAppearance.appRed,
                foregroundColor: AppAppearance.paletteWhite,
                minimumSize: const Size.fromHeight(52),
              ),
            ),
          ),
          if (widget.showRevokeLink) ...[
            const SizedBox(width: 4),
            PopupMenuButton<String>(
              enabled: _busyAction == null,
              tooltip: 'Mais ações de segurança',
              onSelected: (action) {
                if (action == 'revoke') unawaited(_revokeLinks());
              },
              itemBuilder: (context) => const [
                PopupMenuItem(value: 'revoke', child: Text('Revogar links')),
              ],
              icon: const Icon(Icons.more_vert_rounded),
            ),
          ],
        ],
      ),
    );
  }
}
