import 'package:flutter/material.dart';

import '../services/verification_service.dart';
import '../theme/app_appearance.dart';
import '../theme/brand_theme.dart';

class ProviderDocumentCompletionCard extends StatelessWidget {
  const ProviderDocumentCompletionCard({
    required this.status,
    required this.onContinue,
    required this.onRetry,
    this.errorMessage,
    this.showInReview = false,
    this.accessRestricted = false,
    super.key,
  });

  final VerificationStatusInfo? status;
  final String? errorMessage;
  final VoidCallback onContinue;
  final VoidCallback onRetry;
  final bool showInReview;
  final bool accessRestricted;

  static const _documentLabels = <String, String>{
    'ID_FRONT': 'CNH — frente',
    'ID_BACK': 'CNH — verso',
    'VEHICLE_DOCUMENT': 'CRLV do veículo',
    'VEHICLE_PHOTO': 'Fotos do veículo',
    'VEHICLE_VIDEO': 'Vídeo do veículo (exterior e interior)',
  };

  @override
  Widget build(BuildContext context) {
    final isError = errorMessage != null;
    final verification = status;
    if (!isError &&
        (verification == null ||
            verification.status == 'APPROVED' ||
            (verification.status == 'IN_REVIEW' && !showInReview))) {
      return const SizedBox.shrink();
    }

    final inReview = verification?.status == 'IN_REVIEW';
    final requiredAssets = verification?.requiredAssets.isNotEmpty == true
        ? verification!.requiredAssets
        : _documentLabels.keys.toList(growable: false);
    final uploadedAssets = verification?.assetTypes.toSet() ?? const <String>{};
    final missingAssets = inReview
        ? const <String>[]
        : requiredAssets
              .where((type) => !uploadedAssets.contains(type))
              .toList(growable: false);
    final rejected = verification?.status == 'REJECTED';
    final title = isError
        ? 'Não foi possível verificar seus documentos'
        : inReview
        ? 'Documentação em análise'
        : rejected
        ? 'Revise seus documentos'
        : 'Conclua seu cadastro';
    final description = isError
        ? 'Confira sua conexão e tente verificar novamente.'
        : inReview
        ? 'Sua documentação foi recebida e está sendo analisada.'
        : rejected
        ? verification?.rejectionReason ??
              'A documentação precisa de ajustes. Revise os arquivos e envie novamente.'
        : missingAssets.isNotEmpty
        ? 'Faltam ${missingAssets.length} '
              '${missingAssets.length == 1 ? 'documento' : 'documentos'} '
              'para concluir seu cadastro.'
        : 'Todos os arquivos foram enviados. Continue para revisar e enviar para análise.';
    final actionLabel = inReview
        ? 'Acompanhar análise'
        : isError
        ? 'Tentar novamente'
        : 'Continuar cadastro';

    return Material(
      key: const ValueKey('provider-document-completion-card'),
      color: AppAppearance.paletteWhite,
      elevation: AppAppearance.layoutSize8,
      shadowColor: BrandColors.primary.withValues(alpha: 0.18),
      borderRadius: BorderRadius.circular(AppAppearance.radiusCard),
      child: SingleChildScrollView(
        padding: const EdgeInsets.all(AppAppearance.spacing16),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Container(
                  width: 44,
                  height: 44,
                  decoration: BoxDecoration(
                    color: BrandColors.primary.withValues(alpha: 0.1),
                    shape: BoxShape.circle,
                  ),
                  child: Icon(
                    isError ? Icons.sync_problem_rounded : Icons.badge_outlined,
                    color: BrandColors.primary,
                  ),
                ),
                const SizedBox(width: AppAppearance.spacing12),
                Expanded(
                  child: Padding(
                    padding: const EdgeInsets.only(top: AppAppearance.spacing4),
                    child: Text(
                      title,
                      style: const TextStyle(
                        color: AppAppearance.paletteBlack,
                        fontSize: AppAppearance.fontSizeBodyLarge,
                        fontWeight: AppAppearance.fontWeightExtraBold,
                      ),
                    ),
                  ),
                ),
              ],
            ),
            const SizedBox(height: AppAppearance.spacing8),
            Text(
              description,
              style: const TextStyle(
                color: AppAppearance.paletteGrey,
                fontSize: AppAppearance.fontSizeBody,
              ),
            ),
            if (accessRestricted) ...[
              const SizedBox(height: AppAppearance.spacing8),
              const Text(
                'A Rede dos Motoristas só será liberada após o envio de toda a documentação e a aprovação do seu cadastro.',
                style: TextStyle(
                  color: AppAppearance.paletteBlack,
                  fontSize: AppAppearance.fontSizeBody,
                  fontWeight: AppAppearance.fontWeightBold,
                ),
              ),
            ],
            if (!isError && missingAssets.isNotEmpty) ...[
              const SizedBox(height: AppAppearance.spacing8),
              for (final type in missingAssets)
                Padding(
                  padding: const EdgeInsets.symmetric(
                    vertical: AppAppearance.spacing4,
                  ),
                  child: Row(
                    children: [
                      const Icon(
                        Icons.radio_button_unchecked_rounded,
                        color: BrandColors.primary,
                        size: AppAppearance.layoutSize18,
                      ),
                      const SizedBox(width: AppAppearance.spacing8),
                      Expanded(
                        child: Text(
                          _documentLabels[type] ?? type,
                          style: const TextStyle(
                            color: AppAppearance.paletteBlack,
                            fontSize: AppAppearance.fontSizeBody,
                          ),
                        ),
                      ),
                    ],
                  ),
                ),
            ],
            const SizedBox(height: AppAppearance.spacing12),
            FilledButton.icon(
              onPressed: isError ? onRetry : onContinue,
              style: AppAppearance.filledButtonStyle(
                backgroundColor: BrandColors.primary,
                foregroundColor: AppAppearance.paletteWhite,
                minimumSize: const Size.fromHeight(AppAppearance.layoutSize52),
              ),
              icon: Icon(
                isError || inReview
                    ? Icons.refresh_rounded
                    : Icons.arrow_forward_rounded,
              ),
              label: Text(actionLabel),
            ),
          ],
        ),
      ),
    );
  }
}
