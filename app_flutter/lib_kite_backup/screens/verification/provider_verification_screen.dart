import 'dart:async';

import 'package:file_picker/file_picker.dart';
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
import '../provider/provider_home_bottom_nav.dart';

/// Documentação do motorista: CNH, CRLV, fotos e vídeo do veículo.
/// Os arquivos seguem direto para o R2 privado por URL pré-assinada.

class ProviderVerificationScreen extends StatefulWidget {
  const ProviderVerificationScreen({super.key});

  @override
  State<ProviderVerificationScreen> createState() =>
      _ProviderVerificationScreenState();
}

class _ProviderVerificationScreenState
    extends State<ProviderVerificationScreen> {
  static const List<_VerificationAsset> _assets = [
    _VerificationAsset(
      type: 'ID_FRONT',
      label: 'CNH — frente',
      helper: 'Envie uma imagem nítida, com todos os dados legíveis.',
      allowsPdf: true,
    ),
    _VerificationAsset(
      type: 'ID_BACK',
      label: 'CNH — verso',
      helper: 'Envie uma imagem nítida, com todos os dados legíveis.',
      allowsPdf: true,
    ),
    _VerificationAsset(
      type: 'VEHICLE_DOCUMENT',
      label: 'CRLV',
      helper: 'Envie uma foto legível ou o arquivo PDF do veículo cadastrado.',
      allowsPdf: true,
    ),
    _VerificationAsset(
      type: 'VEHICLE_PHOTO',
      label: 'Fotos do veículo',
      helper:
          'Adicione quantas fotos precisar. Mostre o exterior e também o interior.',
      allowsMultiple: true,
    ),
    _VerificationAsset(
      type: 'VEHICLE_VIDEO',
      label: 'Vídeo do veículo',
      helper:
          'Envie um único vídeo contínuo mostrando o exterior e o interior do veículo.',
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
  String _screenTitle = 'Verificação do motorista';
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

  Future<void> _chooseUpload(String type) async {
    final asset = _assets.firstWhere((candidate) => candidate.type == type);
    if (!asset.allowsPdf) {
      await _uploadAsset(type);
      return;
    }

    final source = await showModalBottomSheet<_DocumentUploadSource>(
      context: context,
      builder: (context) => SafeArea(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            ListTile(
              leading: const Icon(Icons.camera_alt_outlined),
              title: const Text('Tirar foto com a câmera'),
              onTap: () => Navigator.pop(context, _DocumentUploadSource.camera),
            ),
            ListTile(
              leading: const Icon(Icons.photo_library_outlined),
              title: const Text('Escolher foto da galeria'),
              onTap: () =>
                  Navigator.pop(context, _DocumentUploadSource.gallery),
            ),
            ListTile(
              leading: const Icon(Icons.picture_as_pdf_outlined),
              title: const Text('Escolher arquivo PDF'),
              onTap: () => Navigator.pop(context, _DocumentUploadSource.pdf),
            ),
          ],
        ),
      ),
    );
    if (source == null) return;
    await _uploadAsset(type, source: source);
  }

  Future<void> _uploadAsset(
    String type, {
    _DocumentUploadSource source = _DocumentUploadSource.gallery,
  }) async {
    setState(() {
      _working = true;
      _assetBusy = type;
      _error = null;
    });
    try {
      final asset = _assets.firstWhere((candidate) => candidate.type == type);
      final isVideo = asset.isVideo;
      late final String contentType;
      late final int sizeBytes;
      late final Stream<List<int>> bytes;

      if (source == _DocumentUploadSource.pdf) {
        if (!asset.allowsPdf) {
          throw Exception('Este tipo de arquivo não aceita PDF.');
        }
        final files = await FilePicker.pickFiles(
          type: FileType.custom,
          allowedExtensions: const ['pdf'],
        );
        if (files.isEmpty) return;
        final file = files.first;
        final fileLength = await file.length();
        if (fileLength == null) {
          throw Exception('Não foi possível ler o PDF selecionado.');
        }
        contentType = 'application/pdf';
        sizeBytes = fileLength;
        bytes = file.readAsByteStream();
      } else {
        final imageSource = source == _DocumentUploadSource.camera
            ? ImageSource.camera
            : ImageSource.gallery;
        final XFile? file = isVideo
            ? await _picker.pickVideo(source: ImageSource.gallery)
            : await _picker.pickImage(source: imageSource, imageQuality: 85);
        if (file == null) return;
        contentType = file.mimeType?.isNotEmpty == true
            ? file.mimeType!
            : (isVideo ? 'video/mp4' : 'image/jpeg');
        sizeBytes = await file.length();
        bytes = file.openRead();
      }

      if (sizeBytes <= 0) {
        throw Exception('Arquivo vazio');
      }
      final allowedContentTypes = isVideo
          ? const {'video/mp4', 'video/quicktime'}
          : source == _DocumentUploadSource.pdf
          ? const {'application/pdf'}
          : const {'image/jpeg', 'image/png'};
      if (!allowedContentTypes.contains(contentType)) {
        throw Exception(
          isVideo
              ? 'Use um vídeo MP4 ou MOV.'
              : 'Use uma imagem JPEG ou PNG${asset.allowsPdf ? ' ou PDF' : ''}.',
        );
      }
      final maxBytes = isVideo ? 100 * 1024 * 1024 : 10 * 1024 * 1024;
      if (sizeBytes > maxBytes) {
        throw Exception(
          'O arquivo deve ter no máximo ${isVideo ? '100 MB' : '10 MB'}.',
        );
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
        bytes: bytes,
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
            await _chooseUpload(type);
          },
          'verification.provider.submit': (_) async => _submit(),
          'navigation.provider.home': (_) async => context.go('/provider/home'),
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
                  title: '1. CNH — frente e verso',
                  subtitle:
                      'Envie os dois lados da sua habilitação, com foto e dados legíveis.',
                ),
                const SizedBox(height: AppAppearance.layoutSize12),
                _assetTile(_assets[0], uploadedTypes),
                const SizedBox(height: AppAppearance.layoutSize10),
                _assetTile(_assets[1], uploadedTypes),
                const SizedBox(height: AppAppearance.layoutSize18),
                const _SectionHeader(
                  icon: Icons.description_outlined,
                  title: '2. CRLV do veículo',
                  subtitle:
                      'O documento deve corresponder ao veículo do seu perfil. Você pode enviar uma foto ou um PDF.',
                ),
                const SizedBox(height: AppAppearance.layoutSize12),
                _assetTile(_assets[2], uploadedTypes),
                const SizedBox(height: AppAppearance.layoutSize18),
                const _SectionHeader(
                  icon: Icons.photo_library_outlined,
                  title: '3. Fotos do veículo',
                  subtitle:
                      'Adicione várias fotos, sem quantidade fixa. Inclua imagens externas e do interior.',
                ),
                const SizedBox(height: AppAppearance.layoutSize12),
                _assetTile(_assets[3], uploadedTypes),
                const SizedBox(height: AppAppearance.layoutSize18),
                const _SectionHeader(
                  icon: Icons.videocam_outlined,
                  title: '4. Vídeo do veículo',
                  subtitle:
                      'Envie um único vídeo contínuo que mostre claramente o exterior e o interior.',
                ),
                const SizedBox(height: AppAppearance.layoutSize12),
                _assetTile(_assets[4], uploadedTypes),
                const SizedBox(height: AppAppearance.layoutSize18),
                if (_error != null)
                  Padding(
                    padding: const EdgeInsets.only(
                      bottom: AppAppearance.spacing12,
                    ),
                    child: Text(
                      _error!,
                      style: TextStyle(
                        color: AppAppearance.appRed,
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
      bottomNavigationBar: ProviderHomeBottomNav(
        selectedTab: 3,
        pointReady: false,
        onHomeTap: () => context.go('/provider/home'),
        onSocialTap: () => context.go('/provider/social'),
        onChargeTap: () => context.push('/provider/point-charge'),
        onProfileTap: () => context.go('/provider/settings'),
      ),
    );
  }

  Widget _assetTile(_VerificationAsset asset, List<String> uploadedTypes) {
    final uploadedCount = uploadedTypes
        .where((type) => type == asset.type)
        .length;
    return _AssetTile(
      label: asset.label,
      helper: asset.helper,
      icon: asset.isVideo ? Icons.videocam_rounded : Icons.image_outlined,
      uploaded: uploadedCount > 0,
      uploadedCount: uploadedCount,
      allowsMultiple: asset.allowsMultiple,
      busy: _assetBusy == asset.type,
      previewing: _assetPreviewing == asset.type,
      onUpload: () => _chooseUpload(asset.type),
      onPreview: () => _previewAsset(asset.type),
    );
  }
}

enum _DocumentUploadSource { camera, gallery, pdf }

class _VerificationAsset {
  const _VerificationAsset({
    required this.type,
    required this.label,
    required this.helper,
    this.isVideo = false,
    this.allowsPdf = false,
    this.allowsMultiple = false,
  });

  final String type;
  final String label;
  final String helper;
  final bool isVideo;
  final bool allowsPdf;
  final bool allowsMultiple;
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
        'Documentação aprovada ✓',
        status?.isVehicleApproved == true
            ? 'Seu perfil de prestador está aprovado.'
            : 'O veículo também precisa ser aprovado para receber chamadas.',
      ),
      'IN_REVIEW' => (
        Icons.manage_search_rounded,
        DriverColors.primary,
        'Em revisão manual',
        'Estamos revisando sua CNH, o CRLV e os arquivos do veículo.',
      ),
      'REJECTED' => (
        Icons.error_rounded,
        AppAppearance.appRed,
        'Documentação precisa de ajustes',
        status?.rejectionReason ??
            'Reenvie os arquivos com as correções indicadas.',
      ),
      _ => (
        Icons.verified_user_rounded,
        DriverColors.secondary,
        'Conclua sua documentação',
        'Envie a CNH, o CRLV, fotos e um vídeo do veículo para receber chamadas.',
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
            label: 'Documentos',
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
      'REJECTED' => AppAppearance.appRed,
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
    this.uploadedCount = 0,
    this.allowsMultiple = false,
    this.busy = false,
    this.previewing = false,
    this.onUpload,
    this.onPreview,
  });

  final String label;
  final String helper;
  final IconData icon;
  final bool uploaded;
  final int uploadedCount;
  final bool allowsMultiple;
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
                  helper,
                  style: const TextStyle(
                    fontSize: AppAppearance.fontSizeBodyHalf,
                    color: DriverColors.muted,
                  ),
                ),
                if (uploaded)
                  Text(
                    allowsMultiple
                        ? '$uploadedCount ${uploadedCount == 1 ? 'foto adicionada' : 'fotos adicionadas'} ✓'
                        : 'Enviado ✓',
                    style: const TextStyle(
                      fontSize: AppAppearance.fontSizeBodyHalf,
                      color: DriverColors.success,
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
                    child: Text(
                      allowsMultiple
                          ? 'Adicionar'
                          : uploaded
                          ? 'Refazer'
                          : 'Enviar',
                    ),
                  ),
          ),
        ],
      ),
    );
  }
}
