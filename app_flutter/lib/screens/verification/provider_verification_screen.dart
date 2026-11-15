import 'dart:async';

import 'package:flutter/material.dart';
import '../../theme/app_appearance.dart';
import 'package:go_router/go_router.dart';
import 'package:image_picker/image_picker.dart';
import 'package:provider/provider.dart';
import 'package:url_launcher/url_launcher.dart';

import '../../providers/auth_provider.dart';
import '../../services/provider_api.dart';
import '../../services/verification_service.dart';
import '../../theme/brand_theme.dart';
import '../../theme/provider_theme.dart';
import '../../widgets/screen_layout_body.dart';

/// Verificação do prestador: documento frente/verso, foto e vídeo do carro
/// (prova de condições) + dados do veículo. Upload direto ao R2 privado
/// via URL pré-assinada gerada pelo backend — nenhum arquivo passa no servidor.

class ProviderVerificationScreen extends StatefulWidget {
  const ProviderVerificationScreen({super.key});

  @override
  State<ProviderVerificationScreen> createState() =>
      _ProviderVerificationScreenState();
}

class _ProviderVerificationScreenState
    extends State<ProviderVerificationScreen> {
  static const List<({String type, String label, String helper, bool isVideo})>
  _assets = [
    (
      type: 'ID_FRONT',
      label: 'Documento — frente',
      helper: 'Foto nítida do documento com os dados legíveis',
      isVideo: false,
    ),
    (
      type: 'ID_BACK',
      label: 'Documento — verso',
      helper: 'Foto do verso do documento',
      isVideo: false,
    ),
    (
      type: 'VEHICLE_PHOTO',
      label: 'Foto do carro',
      helper: 'Foto externa mostrando o veículo inteiro',
      isVideo: false,
    ),
    (
      type: 'VEHICLE_VIDEO',
      label: 'Vídeo do carro',
      helper: 'Vídeo circulando o carro, provando as condições',
      isVideo: true,
    ),
  ];

  late final VerificationService _service;
  late final ProviderApi _providerApi;
  final ImagePicker _picker = ImagePicker();
  VerificationStatusInfo? _status;
  bool _loading = true;
  bool _working = false;
  String? _error;
  String? _assetBusy; // tipo sendo enviado agora
  String? _assetPreviewing;
  String _screenTitle = 'Verificação do prestador';
  Map<String, dynamic>? _providerProfile;

  @override
  void initState() {
    super.initState();
    _providerApi = ProviderApi(token: () => context.read<AuthProvider>().token);
    _service = VerificationService(
      tokenProvider: () => context.read<AuthProvider>().token,
    );
    _refresh();
  }

  @override
  void dispose() {
    _providerApi.dispose();
    _service.dispose();
    super.dispose();
  }

  Future<void> _refresh() async {
    setState(() {
      _loading = true;
      _error = null;
    });
    try {
      final values = await Future.wait([
        _service.getStatus(),
        _providerApi.request('GET', '/providers/me'),
      ]);
      if (!mounted) return;
      setState(() {
        _status = values[0] as VerificationStatusInfo;
        _providerProfile = Map<String, dynamic>.from(values[1] as Map);
      });
    } catch (e) {
      if (!mounted) return;
      setState(() => _error = e.toString().replaceFirst('Exception: ', ''));
    } finally {
      if (mounted) setState(() => _loading = false);
    }
  }

  Future<void> _uploadAsset(String type) async {
    setState(() {
      _working = true;
      _assetBusy = type;
      _error = null;
    });
    try {
      final isVideo = _assets.any((a) => a.type == type && a.isVideo);
      final XFile? file = isVideo
          ? await _picker.pickVideo(source: ImageSource.gallery)
          : await _picker.pickImage(
              source: ImageSource.gallery,
              imageQuality: 85,
            );
      if (file == null) {
        return;
      }

      final contentType = file.mimeType?.isNotEmpty == true
          ? file.mimeType!
          : (isVideo ? 'video/mp4' : 'image/jpeg');
      final sizeBytes = await file.length();
      if (sizeBytes <= 0) {
        throw Exception('Arquivo vazio');
      }

      final upload = await _service.presignAsset(
        type: type,
        contentType: contentType,
        sizeBytes: sizeBytes,
      );
      await _service.uploadToPrivateStorage(
        uploadUrl: upload.uploadUrl,
        contentType: contentType,
        sizeBytes: sizeBytes,
        bytes: file.openRead(),
      );
      await _refresh();
    } catch (e) {
      if (!mounted) {
        return;
      }
      setState(() => _error = e.toString().replaceFirst('Exception: ', ''));
    } finally {
      if (mounted) {
        setState(() {
          _working = false;
          _assetBusy = null;
        });
      }
    }
  }

  Future<void> _previewAsset(String type) async {
    setState(() {
      _assetPreviewing = type;
      _error = null;
    });
    try {
      final url = await _service.getAssetPreviewUrl(type);
      final opened = await launchUrl(
        Uri.parse(url),
        mode: LaunchMode.externalApplication,
      );
      if (!opened) throw Exception('Não foi possível abrir o arquivo enviado.');
    } catch (e) {
      if (!mounted) return;
      setState(() => _error = e.toString().replaceFirst('Exception: ', ''));
    } finally {
      if (mounted) setState(() => _assetPreviewing = null);
    }
  }

  Future<void> _submit() async {
    setState(() {
      _working = true;
      _error = null;
    });
    try {
      await _service.submitProvider();
      if (!mounted) return;
      ScaffoldMessenger.of(
        context,
      ).showSnackBar(const SnackBar(content: Text('Enviado para análise ✓')));
      await _refresh();
    } catch (e) {
      if (!mounted) return;
      setState(() => _error = e.toString().replaceFirst('Exception: ', ''));
    } finally {
      if (mounted) setState(() => _working = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final uploadedTypes = _status?.assetTypes ?? const <String>[];
    final allUploaded = _assets.every((a) => uploadedTypes.contains(a.type));

    return Scaffold(
      appBar: AppBar(title: Text(_screenTitle)),
      body: ScreenLayoutBody(
        screenKey: 'provider_verification',
        tokenProvider: () => context.read<AuthProvider>().token,
        renderScreenTitle: false,
        onLayoutLoaded: (layout) {
          final title = layout.screenTitle;
          if (mounted && title != null && title != _screenTitle) {
            setState(() => _screenTitle = title);
          }
        },
        actions: {
          'verification.provider.upload': (values) async {
            final type = values['assetType']?.toString();
            if (type == null || !_assets.any((asset) => asset.type == type)) {
              throw Exception('Escolha um tipo de documento válido.');
            }
            await _uploadAsset(type);
          },
          'verification.provider.submit': (_) async => _submit(),
          'navigation.provider.home': (_) async => context.go('/provider/home'),
        },
        child: SafeArea(
          child: SingleChildScrollView(
            padding: const EdgeInsets.fromLTRB(
              AppAppearance.spacing20,
              AppAppearance.spacing8,
              AppAppearance.spacing20,
              AppAppearance.spacing32,
            ),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                _StatusHero(status: _status, loading: _loading),
                const SizedBox(height: AppAppearance.layoutSize18),
                const _SectionHeader(
                  icon: Icons.directions_car_filled_rounded,
                  title: 'Veículo cadastrado',
                  subtitle:
                      'Confira os dados salvos no seu perfil. Para alterar o veículo, use o perfil do prestador.',
                ),
                const SizedBox(height: AppAppearance.layoutSize12),
                _VehicleSummary(profile: _providerProfile),
                const SizedBox(height: AppAppearance.layoutSize18),
                const _SectionHeader(
                  icon: Icons.badge_outlined,
                  title: 'Documentos para envio',
                  subtitle:
                      'Envie os documentos que comprovam sua identidade e o veículo cadastrado. '
                      'Os arquivos ficam no armazenamento privado do Killpy.',
                ),
                const SizedBox(height: AppAppearance.layoutSize12),
                for (var i = 0; i < _assets.length; i++) ...[
                  _AssetTile(
                    label: _assets[i].label,
                    helper: _assets[i].helper,
                    icon: _assets[i].isVideo
                        ? Icons.videocam_rounded
                        : Icons.image_outlined,
                    uploaded: uploadedTypes.contains(_assets[i].type),
                    busy: _assetBusy == _assets[i].type,
                    previewing: _assetPreviewing == _assets[i].type,
                    onUpload: () => _uploadAsset(_assets[i].type),
                    onPreview: () => _previewAsset(_assets[i].type),
                  ),
                  if (i < _assets.length - 1)
                    const SizedBox(height: AppAppearance.layoutSize10),
                ],
                const SizedBox(height: AppAppearance.layoutSize18),
                if (_error != null)
                  Padding(
                    padding: const EdgeInsets.only(
                      bottom: AppAppearance.spacing12,
                    ),
                    child: Text(
                      _error!,
                      style: TextStyle(
                        color: AppAppearance.paletteRed.shade700,
                        fontSize: AppAppearance.fontSizeSmall,
                      ),
                    ),
                  ),
                _working
                    ? const Center(
                        child: Padding(
                          padding: EdgeInsets.all(AppAppearance.spacing16),
                          child: CircularProgressIndicator(),
                        ),
                      )
                    : FilledButton.icon(
                        onPressed:
                            (_status?.isApproved == true &&
                                    _status?.isVehicleApproved == true) ||
                                _status?.status == 'IN_REVIEW' ||
                                _status?.vehicleVerificationStatus ==
                                    'IN_REVIEW' ||
                                allUploaded == false
                            ? null
                            : _submit,
                        style: AppAppearance.filledButtonStyle(
                          backgroundColor: DriverColors.primary,
                          minimumSize: const Size.fromHeight(
                            AppAppearance.layoutSize54,
                          ),
                        ),
                        icon: const Icon(Icons.send_rounded),
                        label: Text(
                          _status?.isApproved == true &&
                                  _status?.isVehicleApproved == true
                              ? 'Verificação aprovada ✓'
                              : _status?.status == 'IN_REVIEW' ||
                                    _status?.vehicleVerificationStatus ==
                                        'IN_REVIEW'
                              ? 'Em análise — aguarde'
                              : 'Enviar para análise',
                        ),
                      ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

class _VehicleSummary extends StatelessWidget {
  const _VehicleSummary({required this.profile});

  final Map<String, dynamic>? profile;

  @override
  Widget build(BuildContext context) {
    final data = profile ?? const <String, dynamic>{};
    String value(String key) {
      final result = data[key]?.toString().trim() ?? '';
      return result.isEmpty ? 'Não informado' : result;
    }

    return SoftCard(
      child: Column(
        children: [
          _SummaryRow(label: 'Tipo', value: value('vehicleType')),
          _SummaryRow(label: 'Marca', value: value('vehicleBrand')),
          _SummaryRow(label: 'Modelo', value: value('vehicleModel')),
          _SummaryRow(label: 'Cor', value: value('vehicleColor')),
          _SummaryRow(label: 'Ano', value: value('vehicleYear')),
          _SummaryRow(label: 'Placa', value: value('vehiclePlate')),
          _SummaryRow(
            label: 'Validação',
            value: value('vehicleVerificationStatus'),
          ),
        ],
      ),
    );
  }
}

class _SummaryRow extends StatelessWidget {
  const _SummaryRow({required this.label, required this.value});

  final String label;
  final String value;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: AppAppearance.spacing7),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          SizedBox(
            width: AppAppearance.layoutSize92,
            child: Text(
              label,
              style: const TextStyle(
                color: DriverColors.muted,
                fontWeight: AppAppearance.fontWeightSemiBold,
              ),
            ),
          ),
          Expanded(
            child: Text(
              value,
              style: const TextStyle(
                color: DriverColors.ink,
                fontWeight: AppAppearance.fontWeightBold,
              ),
            ),
          ),
        ],
      ),
    );
  }
}

class _StatusHero extends StatelessWidget {
  const _StatusHero({this.status, this.loading = false});

  final VerificationStatusInfo? status;
  final bool loading;

  @override
  Widget build(BuildContext context) {
    if (loading) {
      return const Center(
        child: Padding(
          padding: EdgeInsets.all(AppAppearance.spacing14),
          child: CircularProgressIndicator(
            strokeWidth: AppAppearance.layoutSize3,
          ),
        ),
      );
    }
    final (IconData, Color, String, String) hero = switch (status?.status) {
      'APPROVED' => (
        Icons.verified_rounded,
        DriverColors.success,
        'Identidade aprovada ✓',
        status?.isVehicleApproved == true
            ? 'Seu perfil de prestador está aprovado.'
            : 'O veículo também precisa ser aprovado para receber chamadas.',
      ),
      'IN_REVIEW' => (
        Icons.manage_search_rounded,
        DriverColors.primary,
        'Em revisão manual',
        'Estamos revisando seus documentos e o vídeo do carro.',
      ),
      'REJECTED' => (
        Icons.error_rounded,
        AppAppearance.paletteRed.shade700,
        'Não aprovado',
        status?.rejectionReason ??
            'Reenvie os arquivos com as correções indicadas.',
      ),
      _ => (
        Icons.verified_user_rounded,
        DriverColors.secondary,
        'Verifique sua identidade',
        'Documentos + vídeo do carro. Obrigatório para publicar serviços.',
      ),
    };
    return SoftCard(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Icon(hero.$1, size: AppAppearance.layoutSize40, color: hero.$2),
              const SizedBox(width: AppAppearance.layoutSize14),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      hero.$3,
                      style: const TextStyle(
                        fontSize: AppAppearance.fontSizeLarge,
                        fontWeight: AppAppearance.fontWeightExtraBold,
                        color: DriverColors.ink,
                      ),
                    ),
                    const SizedBox(height: AppAppearance.layoutSize3),
                    Text(
                      hero.$4,
                      style: const TextStyle(
                        fontSize: AppAppearance.fontSizeSmall,
                        color: DriverColors.muted,
                      ),
                    ),
                  ],
                ),
              ),
            ],
          ),
          const SizedBox(height: AppAppearance.layoutSize12),
          _StatusLine(
            label: 'Identidade',
            status: status?.status,
            reason: status?.rejectionReason,
          ),
          const SizedBox(height: AppAppearance.layoutSize8),
          _StatusLine(
            label: 'Veículo',
            status: status?.vehicleVerificationStatus,
            reason: status?.vehicleVerificationRejectionReason,
          ),
        ],
      ),
    );
  }
}

class _StatusLine extends StatelessWidget {
  const _StatusLine({required this.label, this.status, this.reason});

  final String label;
  final String? status;
  final String? reason;

  @override
  Widget build(BuildContext context) {
    final color = switch (status) {
      'APPROVED' => DriverColors.success,
      'REJECTED' => AppAppearance.paletteRed.shade700,
      'IN_REVIEW' => DriverColors.primary,
      _ => DriverColors.muted,
    };
    final text = switch (status) {
      'APPROVED' => 'Aprovado',
      'REJECTED' => 'Recusado',
      'IN_REVIEW' => 'Em análise',
      'PENDING' => 'Pendente',
      _ => 'Não enviado',
    };
    return Padding(
      padding: const EdgeInsets.only(left: AppAppearance.spacing2),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            '$label: ',
            style: const TextStyle(fontWeight: AppAppearance.fontWeightBold),
          ),
          Expanded(
            child: Text(
              reason == null || status != 'REJECTED' ? text : '$text — $reason',
              style: TextStyle(
                color: color,
                fontSize: AppAppearance.fontSizeSmall,
              ),
            ),
          ),
        ],
      ),
    );
  }
}

class _SectionHeader extends StatelessWidget {
  const _SectionHeader({
    required this.icon,
    required this.title,
    required this.subtitle,
  });

  final IconData icon;
  final String title;
  final String subtitle;

  @override
  Widget build(BuildContext context) {
    return Row(
      crossAxisAlignment: CrossAxisAlignment.center,
      children: [
        Container(
          width: AppAppearance.layoutSize40,
          height: AppAppearance.layoutSize40,
          decoration: const BoxDecoration(
            color: DriverColors.primaryContainer,
            shape: BoxShape.circle,
          ),
          child: Icon(
            icon,
            size: AppAppearance.layoutSize21,
            color: DriverColors.ink,
          ),
        ),
        const SizedBox(width: AppAppearance.layoutSize12),
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                title,
                style: const TextStyle(
                  fontSize: AppAppearance.fontSize15_5,
                  fontWeight: AppAppearance.fontWeightExtraBold,
                  color: DriverColors.ink,
                ),
              ),
              const SizedBox(height: AppAppearance.layoutSize2),
              Text(
                subtitle,
                style: const TextStyle(
                  fontSize: AppAppearance.fontSizeBodyHalf,
                  color: DriverColors.muted,
                ),
              ),
            ],
          ),
        ),
      ],
    );
  }
}

class _AssetTile extends StatelessWidget {
  const _AssetTile({
    required this.label,
    required this.helper,
    required this.icon,
    this.uploaded = false,
    this.busy = false,
    this.previewing = false,
    this.onUpload,
    this.onPreview,
  });

  final String label;
  final String helper;
  final IconData icon;
  final bool uploaded;
  final bool busy;
  final bool previewing;
  final VoidCallback? onUpload;
  final VoidCallback? onPreview;

  @override
  Widget build(BuildContext context) {
    return SoftCard(
      child: Row(
        children: [
          Container(
            width: AppAppearance.layoutSize42,
            height: AppAppearance.layoutSize42,
            decoration: BoxDecoration(
              color: uploaded
                  ? DriverColors.successContainer
                  : DriverColors.surfaceHigh,
              shape: BoxShape.circle,
            ),
            child: Icon(
              uploaded ? Icons.check_circle_rounded : icon,
              size: AppAppearance.layoutSize22,
              color: uploaded ? DriverColors.ink : DriverColors.muted,
            ),
          ),
          const SizedBox(width: AppAppearance.layoutSize12),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  label,
                  style: const TextStyle(
                    fontSize: AppAppearance.fontSizeBodyHalfLarge,
                    fontWeight: AppAppearance.fontWeightBold,
                    color: DriverColors.ink,
                  ),
                ),
                const SizedBox(height: AppAppearance.layoutSize2),
                Text(
                  uploaded ? 'Enviado ✓' : helper,
                  style: const TextStyle(
                    fontSize: AppAppearance.fontSizeBodyHalf,
                    color: DriverColors.muted,
                  ),
                ),
              ],
            ),
          ),
          if (uploaded)
            IconButton(
              tooltip: 'Visualizar arquivo enviado',
              onPressed: previewing || busy ? null : onPreview,
              icon: previewing
                  ? const SizedBox(
                      width: AppAppearance.layoutSize18,
                      height: AppAppearance.layoutSize18,
                      child: CircularProgressIndicator(
                        strokeWidth: AppAppearance.layoutSize2,
                      ),
                    )
                  : const Icon(Icons.visibility_outlined),
            ),
          SizedBox(
            width: AppAppearance.layoutSize96,
            height: AppAppearance.layoutSize40,
            child: busy
                ? const Center(
                    child: CircularProgressIndicator(
                      strokeWidth: AppAppearance.layoutSize2_5,
                    ),
                  )
                : OutlinedButton(
                    onPressed: onUpload,
                    child: Text(uploaded ? 'Refazer' : 'Enviar'),
                  ),
          ),
        ],
      ),
    );
  }
}
