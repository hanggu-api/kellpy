import 'package:flutter/material.dart';

import 'package:flowai/theme/app_appearance.dart';
import '../../theme/provider_theme.dart';

enum ProviderReadinessAction { editVehicle, uploadDocuments, retryLocation }

class ProviderReadinessSheet extends StatelessWidget {
  const ProviderReadinessSheet({
    required this.checks,
    required this.provider,
    this.verification,
    super.key,
  });

  final List<Map<String, dynamic>> checks;
  final Map<String, dynamic> provider;
  final Map<String, dynamic>? verification;

  static const _assetLabels = <String, String>{
    'ID_FRONT': 'CNH — frente',
    'ID_BACK': 'CNH — verso',
    'VEHICLE_DOCUMENT': 'CRLV do veículo',
    'VEHICLE_PHOTO': 'Fotos do veículo',
    'VEHICLE_VIDEO': 'Vídeo do veículo (exterior e interior)',
  };

  Map<String, dynamic>? _check(String key) {
    for (final check in checks) {
      if (check['key'] == key) return check;
    }
    return null;
  }

  String _statusLabel(String? status) => switch (status) {
    'APPROVED' => 'Aprovado',
    'REJECTED' => 'Recusado',
    'IN_REVIEW' => 'Em análise',
    'PENDING' => 'Pendente',
    _ => 'Não enviado',
  };

  List<String> _requiredAssets() {
    final raw = verification?['requiredAssets'];
    if (raw is List) {
      final values = raw.whereType<String>().toList();
      if (values.isNotEmpty) return values;
    }
    return _assetLabels.keys.toList();
  }

  Set<String> _uploadedAssets() {
    final raw = verification?['assets'];
    if (raw is! List) return {};
    return raw
        .whereType<Map>()
        .map((asset) => asset['type'])
        .whereType<String>()
        .toSet();
  }

  bool get _hasVehicleDetails =>
      [
        'vehicleType',
        'vehicleBrand',
        'vehicleModel',
        'vehicleColor',
        'vehicleYear',
        'vehiclePlate',
      ].every((key) {
        final value = provider[key];
        return value is String && value.trim().isNotEmpty;
      });

  String _vehicleTypeLabel(Object? type) => switch (type) {
    'carro' => 'Carro',
    'moto' => 'Moto',
    _ => 'Não cadastrado',
  };

  Widget _sectionTitle(String title) => Padding(
    padding: const EdgeInsets.only(bottom: AppAppearance.spacing8),
    child: Text(
      title,
      style: const TextStyle(
        color: DriverColors.ink,
        fontSize: AppAppearance.fontSizeBodyLarge,
        fontWeight: AppAppearance.fontWeightExtraBold,
      ),
    ),
  );

  Widget _statusLine(String label, String value, {bool pending = false}) =>
      Padding(
        padding: const EdgeInsets.symmetric(vertical: AppAppearance.spacing4),
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Icon(
              pending ? Icons.warning_amber_rounded : Icons.check_circle,
              size: AppAppearance.layoutSize18,
              color: pending ? DriverColors.warning : DriverColors.success,
            ),
            const SizedBox(width: AppAppearance.layoutSize8),
            Expanded(
              child: Text.rich(
                TextSpan(
                  style: const TextStyle(
                    color: DriverColors.ink,
                    fontSize: AppAppearance.fontSizeBody,
                  ),
                  children: [
                    TextSpan(
                      text: '$label: ',
                      style: const TextStyle(
                        fontWeight: AppAppearance.fontWeightBold,
                      ),
                    ),
                    TextSpan(text: value),
                  ],
                ),
              ),
            ),
          ],
        ),
      );

  @override
  Widget build(BuildContext context) {
    final identityCheck = _check('identity');
    final vehicleCheck = _check('vehicle');
    final locationCheck = _check('location');
    final identityStatus = verification?['status'] as String?;
    final vehicleStatus = provider['vehicleVerificationStatus'] as String?;
    final uploadedAssets = _uploadedAssets();
    final requiredAssets = _requiredAssets();
    final missingAssets = requiredAssets
        .where((type) => !uploadedAssets.contains(type))
        .toList();
    final identityPending = identityCheck?['ready'] != true;
    final vehiclePending = vehicleCheck?['ready'] != true;
    final locationPending = locationCheck?['ready'] != true;

    return SafeArea(
      child: Padding(
        padding: EdgeInsets.only(
          left: AppAppearance.spacing20,
          right: AppAppearance.spacing20,
          top: AppAppearance.spacing12,
          bottom:
              MediaQuery.viewInsetsOf(context).bottom + AppAppearance.spacing16,
        ),
        child: SingleChildScrollView(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            mainAxisSize: MainAxisSize.min,
            children: [
              Center(
                child: Container(
                  width: AppAppearance.layoutSize38,
                  height: AppAppearance.layoutSize4,
                  decoration: BoxDecoration(
                    color: DriverColors.muted.withValues(alpha: 0.3),
                    borderRadius: BorderRadius.circular(
                      AppAppearance.radiusThin,
                    ),
                  ),
                ),
              ),
              const SizedBox(height: AppAppearance.layoutSize18),
              Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  const Icon(
                    Icons.warning_amber_rounded,
                    color: DriverColors.warning,
                    size: AppAppearance.layoutSize28,
                  ),
                  const SizedBox(width: AppAppearance.layoutSize10),
                  const Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          'Você ainda não pode ficar online',
                          style: TextStyle(
                            color: DriverColors.ink,
                            fontSize: AppAppearance.fontSizeHeading,
                            fontWeight: AppAppearance.fontWeightExtraBold,
                          ),
                        ),
                        SizedBox(height: AppAppearance.layoutSize4),
                        Text(
                          'Resolva as pendências abaixo para começar a receber chamadas.',
                          style: TextStyle(color: DriverColors.muted),
                        ),
                      ],
                    ),
                  ),
                ],
              ),
              const SizedBox(height: AppAppearance.layoutSize20),
              _sectionTitle('Perfil e veículo'),
              _statusLine(
                'Veículo',
                '${_vehicleTypeLabel(provider['vehicleType'])} • '
                        '${provider['vehicleBrand'] ?? 'Marca não informada'} '
                        '${provider['vehicleModel'] ?? ''}'
                    .trim(),
                pending: vehiclePending,
              ),
              if (_hasVehicleDetails) ...[
                _statusLine(
                  'Cor e ano',
                  '${provider['vehicleColor']} • ${provider['vehicleYear']}',
                ),
                _statusLine('Placa', '${provider['vehiclePlate']}'),
              ] else
                _statusLine(
                  'Dados do veículo',
                  'Complete tipo, marca, modelo, cor, ano e placa.',
                  pending: true,
                ),
              if (vehiclePending)
                _statusLine(
                  'Aprovação do veículo',
                  _statusLabel(vehicleStatus),
                  pending: true,
                ),
              const SizedBox(height: AppAppearance.layoutSize18),
              if (identityPending) ...[
                _sectionTitle('Documentos e verificação'),
                _statusLine(
                  'Identidade',
                  _statusLabel(identityStatus),
                  pending: true,
                ),
                if (missingAssets.isEmpty)
                  _statusLine(
                    'Arquivos',
                    identityStatus == 'IN_REVIEW'
                        ? 'Todos enviados; aguarde a análise.'
                        : 'Todos enviados; envie para análise.',
                  )
                else
                  ...requiredAssets.map((type) {
                    final label = _assetLabels[type] ?? type;
                    final uploaded = uploadedAssets.contains(type);
                    return _statusLine(
                      label,
                      uploaded ? 'Enviado' : 'Pendente de envio',
                      pending: !uploaded,
                    );
                  }),
                const SizedBox(height: AppAppearance.layoutSize18),
              ],
              if (locationPending) ...[
                _sectionTitle('Localização'),
                _statusLine(
                  'GPS',
                  'Ative a localização e atualize sua posição.',
                  pending: true,
                ),
                const SizedBox(height: AppAppearance.layoutSize18),
              ],
              _sectionTitle('Próximos passos'),
              if (vehiclePending)
                _statusLine(
                  '1',
                  _hasVehicleDetails
                      ? 'Aguarde a aprovação dos dados do veículo.'
                      : 'Complete os dados do veículo no perfil.',
                  pending: true,
                ),
              if (identityPending)
                _statusLine(
                  vehiclePending ? '2' : '1',
                  missingAssets.isNotEmpty
                      ? 'Envie os arquivos pendentes e solicite a análise.'
                      : identityStatus == 'IN_REVIEW'
                      ? 'Aguarde a análise dos documentos.'
                      : 'Envie a verificação para análise.',
                  pending: true,
                ),
              if (locationPending)
                _statusLine(
                  '${(vehiclePending ? 1 : 0) + (identityPending ? 1 : 0) + 1}',
                  'Ative o GPS e tente ficar online novamente.',
                  pending: true,
                ),
              const SizedBox(height: AppAppearance.layoutSize18),
              if (identityPending)
                SizedBox(
                  width: double.infinity,
                  child: FilledButton.icon(
                    onPressed: () => Navigator.pop(
                      context,
                      ProviderReadinessAction.uploadDocuments,
                    ),
                    style: AppAppearance.filledButtonStyle(
                      backgroundColor: DriverColors.primary,
                      foregroundColor: AppAppearance.paletteWhite,
                      minimumSize: const Size.fromHeight(
                        AppAppearance.layoutSize52,
                      ),
                    ),
                    icon: const Icon(Icons.verified_user_outlined),
                    label: const Text('Abrir documentos e verificação'),
                  ),
                ),
              if (vehiclePending) ...[
                const SizedBox(height: AppAppearance.layoutSize8),
                SizedBox(
                  width: double.infinity,
                  child: OutlinedButton.icon(
                    onPressed: () => Navigator.pop(
                      context,
                      ProviderReadinessAction.editVehicle,
                    ),
                    style: AppAppearance.outlinedButtonStyle(
                      foregroundColor: DriverColors.ink,
                      minimumSize: const Size.fromHeight(
                        AppAppearance.layoutSize52,
                      ),
                    ),
                    icon: const Icon(Icons.directions_car_outlined),
                    label: const Text('Editar perfil e veículo'),
                  ),
                ),
              ],
              if (!identityPending && !vehiclePending && locationPending)
                SizedBox(
                  width: double.infinity,
                  child: FilledButton.icon(
                    onPressed: () => Navigator.pop(
                      context,
                      ProviderReadinessAction.retryLocation,
                    ),
                    style: AppAppearance.filledButtonStyle(
                      backgroundColor: DriverColors.primary,
                      foregroundColor: AppAppearance.paletteWhite,
                      minimumSize: const Size.fromHeight(
                        AppAppearance.layoutSize52,
                      ),
                    ),
                    icon: const Icon(Icons.my_location),
                    label: const Text('Tentar atualizar localização'),
                  ),
                ),
              const SizedBox(height: AppAppearance.layoutSize8),
              if (identityPending || vehiclePending)
                SizedBox(
                  width: double.infinity,
                  child: TextButton(
                    onPressed: () => Navigator.pop(context),
                    style: AppAppearance.textButtonStyle(
                      foregroundColor: DriverColors.muted,
                      minimumSize: const Size.fromHeight(
                        AppAppearance.layoutSize48,
                      ),
                    ),
                    child: const Text('Entendi'),
                  ),
                ),
            ],
          ),
        ),
      ),
    );
  }
}
