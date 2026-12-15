import 'dart:async';
import 'dart:typed_data';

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
import '../../modules/media/in_app_camera_page.dart';
import '../../theme/brand_theme.dart';
import '../../theme/provider_theme.dart';
import '../../widgets/screen_layout_body.dart';
import '../provider/provider_home_bottom_nav.dart';

/// Documentação do motorista: CNH, CRLV, fotos e vídeo do veículo.
/// Os arquivos seguem direto para o R2 privado por URL pré-assinada.

class ProviderVerificationScreen extends StatefulWidget {
  const ProviderVerificationScreen({super.key, this.vehicleOnly = false});

  final bool vehicleOnly;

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
  final Map<String, String> _assetErrors = {};
  String? _assetPreviewing;
  Map<String, Future<Uint8List>> _assetPreviewImages = {};
  final Map<String, Uint8List> _localAssetPreviewImages = {};
  String _screenTitle = 'Verificação do motorista';
  Map<String, dynamic>? _providerProfile;

  List<_VerificationAsset> get _visibleAssets => widget.vehicleOnly
      ? _assets.where((asset) => asset.type.startsWith('VEHICLE_')).toList()
      : _assets;

  @override
  void initState() {
    super.initState();
    if (widget.vehicleOnly) _screenTitle = 'Documentos do novo veículo';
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
      final status = values[0] as VerificationStatusInfo;
      final previewImages = <String, Future<Uint8List>>{};
      for (final asset in status.assets.where(
        (asset) => _visibleAssets.any((visible) => visible.type == asset.type),
      )) {
        final localPreview = _localAssetPreviewImages[asset.id];
        if (localPreview != null) {
          previewImages[asset.id] = Future.value(localPreview);
        } else if (verificationPreviewImageContentTypes.contains(
          asset.contentType,
        )) {
          previewImages[asset.id] = _service.getAssetPreviewBytes(asset.id);
        }
      }
      setState(() {
        _status = status;
        _assetPreviewImages = previewImages;
        _providerProfile = Map<String, dynamic>.from(values[1] as Map);
      });
    } catch (e) {
      if (!mounted) return;
      setState(() => _error = e.toString().replaceFirst('Exception: ', ''));
    } finally {
      if (mounted) setState(() => _loading = false);
    }
  }

  Future<void> _chooseUpload(String type, {String? replaceAssetId}) async {
    final asset = _assets.firstWhere((candidate) => candidate.type == type);
    if (asset.isVideo) {
      await _uploadAsset(type, replaceAssetId: replaceAssetId);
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
            if (!asset.isVideo)
              ListTile(
                leading: const Icon(Icons.image_outlined),
                title: const Text('Escolher imagem dos arquivos'),
                onTap: () =>
                    Navigator.pop(context, _DocumentUploadSource.imageFile),
              ),
            if (asset.allowsPdf)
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
    await _uploadAsset(type, source: source, replaceAssetId: replaceAssetId);
  }

  Future<void> _uploadAsset(
    String type, {
    _DocumentUploadSource source = _DocumentUploadSource.gallery,
    String? replaceAssetId,
  }) async {
    setState(() {
      _working = true;
      _assetBusy = replaceAssetId ?? type;
      _error = null;
      _assetErrors.remove(type);
    });
    try {
      final asset = _assets.firstWhere((candidate) => candidate.type == type);
      final isVideo = asset.isVideo;
      late String contentType;
      late final int sizeBytes;
      late Stream<List<int>> bytes;
      XFile? imageFile;
      Uint8List? localPreviewBytes;

      if (source == _DocumentUploadSource.imageFile ||
          source == _DocumentUploadSource.pdf) {
        final isPdfSelection = source == _DocumentUploadSource.pdf;
        if (isPdfSelection && !asset.allowsPdf) {
          throw Exception('Este tipo de arquivo não aceita PDF.');
        }
        final files = await FilePicker.pickFiles(
          type: isPdfSelection ? FileType.custom : FileType.image,
          allowedExtensions: isPdfSelection ? const ['pdf'] : null,
        );
        if (files.isEmpty) {
          if (mounted) {
            setState(() {
              _assetErrors[type] =
                  'Nenhum arquivo selecionado. Toque em Enviar para tentar novamente.';
            });
          }
          return;
        }
        final file = files.first;
        final fileLength = await file.length();
        if (fileLength == null) {
          throw Exception('Não foi possível ler o arquivo selecionado.');
        }
        if (fileLength > 10 * 1024 * 1024) {
          throw Exception('O arquivo deve ter no máximo 10 MB.');
        }
        final fileBytes = await file.readAsBytes();
        if (fileBytes.length != fileLength) {
          throw Exception(
            'Não foi possível ler o arquivo selecionado por completo.',
          );
        }
        contentType =
            detectVerificationAssetContentType(fileBytes) ??
            (throw Exception(
              'Formato não reconhecido. Escolha uma imagem compatível ou PDF.',
            ));
        if (isPdfSelection && contentType != 'application/pdf') {
          throw Exception('Selecione um arquivo PDF válido.');
        }
        if (!isPdfSelection &&
            !verificationImageContentTypes.contains(contentType)) {
          throw Exception('Selecione uma imagem em formato compatível.');
        }
        if (verificationPreviewImageContentTypes.contains(contentType)) {
          localPreviewBytes = fileBytes;
        }
        sizeBytes = fileLength;
        bytes = Stream<List<int>>.value(fileBytes);
      } else if (source == _DocumentUploadSource.camera) {
        final file = await InAppCameraPage.capture(
          context,
          allowedModes: const {CameraCaptureMode.photo},
        );
        if (file == null) return;
        contentType = file.mimeType?.isNotEmpty == true
            ? file.mimeType!
            : 'image/jpeg';
        sizeBytes = await file.length();
        bytes = file.openRead();
        imageFile = file;
      } else {
        final XFile? file = isVideo
            ? await _picker.pickVideo(source: ImageSource.gallery)
            : await _picker.pickImage(
                source: ImageSource.gallery,
                imageQuality: 85,
              );
        if (file == null) return;
        contentType = file.mimeType?.isNotEmpty == true
            ? file.mimeType!
            : (isVideo ? 'video/mp4' : 'image/jpeg');
        sizeBytes = await file.length();
        bytes = file.openRead();
        if (!isVideo) imageFile = file;
      }

      if (sizeBytes <= 0) {
        throw Exception('Arquivo vazio');
      }
      final allowedContentTypes = isVideo
          ? const {'video/mp4', 'video/quicktime'}
          : contentType == 'application/pdf'
          ? const {'application/pdf'}
          : verificationImageContentTypes;
      if (!allowedContentTypes.contains(contentType)) {
        throw Exception(
          isVideo
              ? 'Use um vídeo MP4 ou MOV.'
              : 'Formato não aceito. Use uma imagem JPEG, PNG, WebP, GIF, BMP, AVIF, HEIC/HEIF ou TIFF${asset.allowsPdf ? ' ou PDF' : ''}.',
        );
      }
      final maxBytes = isVideo ? 100 * 1024 * 1024 : 10 * 1024 * 1024;
      if (sizeBytes > maxBytes) {
        throw Exception(
          'O arquivo deve ter no máximo ${isVideo ? '100 MB' : '10 MB'}.',
        );
      }
      if (imageFile != null) {
        final imageBytes = await imageFile.readAsBytes();
        if (imageBytes.length != sizeBytes) {
          throw Exception(
            'Não foi possível ler a imagem selecionada por completo.',
          );
        }
        contentType =
            detectVerificationAssetContentType(imageBytes) ??
            (throw Exception(
              'Formato de imagem não reconhecido. Escolha outro arquivo.',
            ));
        if (!verificationImageContentTypes.contains(contentType)) {
          throw Exception('Selecione uma imagem compatível.');
        }
        if (verificationPreviewImageContentTypes.contains(contentType)) {
          localPreviewBytes = imageBytes;
        }
        bytes = Stream<List<int>>.value(imageBytes);
      }

      final upload = await _service.presignAsset(
        type: type,
        contentType: contentType,
        sizeBytes: sizeBytes,
        replaceAssetId: replaceAssetId,
      );
      await _service.uploadToPrivateStorage(
        uploadUrl: upload.uploadUrl,
        contentType: contentType,
        sizeBytes: sizeBytes,
        bytes: bytes,
      );
      if (localPreviewBytes != null && mounted) {
        _localAssetPreviewImages[upload.assetId] = localPreviewBytes;
        setState(() {
          _assetPreviewImages = {
            ..._assetPreviewImages,
            upload.assetId: Future.value(localPreviewBytes),
          };
        });
      }
      await _refresh();
    } catch (e) {
      if (!mounted) {
        return;
      }
      final message = e.toString().replaceFirst('Exception: ', '');
      setState(() => _assetErrors[type] = message);
      ScaffoldMessenger.of(
        context,
      ).showSnackBar(SnackBar(content: Text(message)));
    } finally {
      if (mounted) {
        setState(() {
          _working = false;
          _assetBusy = null;
        });
      }
    }
  }

  Future<void> _previewAsset(VerificationAssetStatus asset) async {
    setState(() {
      _assetPreviewing = asset.id;
      _error = null;
    });
    try {
      final contentType = asset.contentType;
      final localPreview = _localAssetPreviewImages[asset.id];
      if (localPreview != null ||
          verificationPreviewImageContentTypes.contains(contentType)) {
        final bytes =
            localPreview ?? await _service.getAssetPreviewBytes(asset.id);
        if (!mounted) return;
        await showDialog<void>(
          context: context,
          builder: (_) => Dialog.fullscreen(
            child: Scaffold(
              appBar: AppBar(
                title: Text(
                  _assets.firstWhere((item) => item.type == asset.type).label,
                ),
              ),
              body: Center(
                child: InteractiveViewer(
                  minScale: 1,
                  maxScale: 4,
                  child: Image.memory(bytes, fit: BoxFit.contain),
                ),
              ),
            ),
          ),
        );
      } else {
        final url = await _service.getAssetPreviewUrl(asset.id);
        final opened = await launchUrl(
          Uri.parse(url),
          mode: LaunchMode.externalApplication,
        );
        if (!opened) {
          throw Exception('Não foi possível abrir o arquivo enviado.');
        }
      }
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
      if (widget.vehicleOnly) {
        await _service.submitVehicleDocuments();
      } else {
        await _service.submitProvider();
      }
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
    final allUploaded = _visibleAssets.every(
      (asset) => uploadedTypes.contains(asset.type),
    );

    if (widget.vehicleOnly) {
      return Scaffold(
        appBar: AppBar(title: Text(_screenTitle)),
        body: _loading
            ? const Center(child: CircularProgressIndicator())
            : _status == null && _error != null
            ? Center(
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Text(_error!),
                    TextButton(
                      onPressed: _refresh,
                      child: const Text('Tentar novamente'),
                    ),
                  ],
                ),
              )
            : _vehicleReplacementDocuments(),
      );
    }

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
                const SizedBox(height: AppAppearance.spacing4),
                OutlinedButton.icon(
                  onPressed: () =>
                      context.push('/provider/vehicle-replacement'),
                  icon: const Icon(Icons.swap_horiz_rounded),
                  label: const Text('Trocar veículo'),
                ),
                const SizedBox(height: AppAppearance.layoutSize18),
                const _SectionHeader(
                  icon: Icons.badge_outlined,
                  title: '1. CNH — frente e verso',
                  subtitle:
                      'Envie os dois lados da sua habilitação, com foto e dados legíveis.',
                ),
                const SizedBox(height: AppAppearance.layoutSize12),
                _assetTile(_assets[0]),
                const SizedBox(height: AppAppearance.layoutSize10),
                _assetTile(_assets[1]),
                const SizedBox(height: AppAppearance.layoutSize18),
                const _SectionHeader(
                  icon: Icons.description_outlined,
                  title: '2. CRLV do veículo',
                  subtitle:
                      'O documento deve corresponder ao veículo do seu perfil. Você pode enviar uma foto ou um PDF.',
                ),
                const SizedBox(height: AppAppearance.layoutSize12),
                _assetTile(_assets[2]),
                const SizedBox(height: AppAppearance.layoutSize18),
                const _SectionHeader(
                  icon: Icons.photo_library_outlined,
                  title: '3. Fotos do veículo',
                  subtitle:
                      'Adicione várias fotos, sem quantidade fixa. Inclua imagens externas e do interior.',
                ),
                const SizedBox(height: AppAppearance.layoutSize12),
                _assetTile(_assets[3]),
                const SizedBox(height: AppAppearance.layoutSize18),
                const _SectionHeader(
                  icon: Icons.videocam_outlined,
                  title: '4. Vídeo do veículo',
                  subtitle:
                      'Envie um único vídeo contínuo que mostre claramente o exterior e o interior.',
                ),
                const SizedBox(height: AppAppearance.layoutSize12),
                _assetTile(_assets[4]),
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

  Widget _vehicleReplacementDocuments() {
    final vehicleStatus = _status?.vehicleVerificationStatus;
    final isApproved = vehicleStatus == 'APPROVED';
    final isInReview = vehicleStatus == 'IN_REVIEW';
    final hasRejectedAsset =
        _status?.assets.any(
          (asset) =>
              asset.type.startsWith('VEHICLE_') &&
              asset.reviewStatus == 'REJECTED',
        ) ??
        false;
    return SafeArea(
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
            SoftCard(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    isApproved
                        ? 'Veículo aprovado ✓'
                        : isInReview
                        ? 'Veículo em análise'
                        : vehicleStatus == 'REJECTED'
                        ? 'Corrija os documentos do veículo'
                        : 'Confirme os dados do novo veículo',
                    style: const TextStyle(
                      fontSize: AppAppearance.fontSizeLarge,
                      fontWeight: AppAppearance.fontWeightExtraBold,
                      color: DriverColors.ink,
                    ),
                  ),
                  const SizedBox(height: AppAppearance.spacing8),
                  Text(
                    isApproved
                        ? 'Este veículo foi aprovado para receber chamadas.'
                        : isInReview
                        ? 'Aguarde a análise dos documentos enviados.'
                        : _status?.vehicleVerificationRejectionReason ??
                              'Confira os dados abaixo e envie os documentos deste veículo.',
                    style: const TextStyle(color: DriverColors.muted),
                  ),
                ],
              ),
            ),
            const SizedBox(height: AppAppearance.layoutSize18),
            const _SectionHeader(
              icon: Icons.directions_car_filled_rounded,
              title: 'Novo veículo',
              subtitle: 'Estes dados serão associados aos documentos enviados.',
            ),
            const SizedBox(height: AppAppearance.layoutSize12),
            _VehicleSummary(profile: _providerProfile, showValidation: false),
            const SizedBox(height: AppAppearance.layoutSize18),
            const _SectionHeader(
              icon: Icons.description_outlined,
              title: '1. CRLV',
              subtitle:
                  'Envie o documento do novo veículo. Pode ser uma foto legível ou um PDF.',
            ),
            const SizedBox(height: AppAppearance.layoutSize12),
            _assetTile(_assets[2]),
            const SizedBox(height: AppAppearance.layoutSize18),
            const _SectionHeader(
              icon: Icons.photo_library_outlined,
              title: '2. Fotos do veículo',
              subtitle:
                  'Inclua fotos nítidas do exterior e do interior do veículo.',
            ),
            const SizedBox(height: AppAppearance.layoutSize12),
            _assetTile(_assets[3]),
            const SizedBox(height: AppAppearance.layoutSize18),
            const _SectionHeader(
              icon: Icons.videocam_outlined,
              title: '3. Vídeo do veículo',
              subtitle:
                  'Envie um vídeo contínuo mostrando o exterior e o interior.',
            ),
            const SizedBox(height: AppAppearance.layoutSize12),
            _assetTile(_assets[4]),
            const SizedBox(height: AppAppearance.layoutSize18),
            if (_error != null)
              Padding(
                padding: const EdgeInsets.only(bottom: AppAppearance.spacing12),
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
                        isApproved ||
                            isInReview ||
                            hasRejectedAsset ||
                            _visibleAssets.any(
                              (asset) => !(_status?.assetTypes ?? []).contains(
                                asset.type,
                              ),
                            )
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
                      isApproved
                          ? 'Veículo aprovado ✓'
                          : isInReview
                          ? 'Em análise — aguarde'
                          : hasRejectedAsset
                          ? 'Reenvie os itens recusados'
                          : 'Enviar documentos do veículo',
                    ),
                  ),
          ],
        ),
      ),
    );
  }

  Widget _assetTile(_VerificationAsset asset) {
    final uploadedAssets =
        _status?.assets
            .where((uploaded) => uploaded.type == asset.type)
            .toList(growable: false) ??
        const <VerificationAssetStatus>[];
    final latestAsset = uploadedAssets.isEmpty ? null : uploadedAssets.last;
    return _AssetTile(
      type: asset.type,
      label: asset.label,
      helper: asset.helper,
      icon: asset.isVideo ? Icons.videocam_rounded : Icons.image_outlined,
      assets: uploadedAssets,
      allowsMultiple: asset.allowsMultiple,
      groupStatus: asset.type.startsWith('ID_')
          ? _status?.status
          : _status?.vehicleVerificationStatus,
      latestPreviewBytes: latestAsset == null
          ? null
          : _assetPreviewImages[latestAsset.id],
      busyAssetId: _assetBusy,
      previewingAssetId: _assetPreviewing,
      errorMessage: _assetErrors[asset.type],
      onUpload: (replaceAssetId) =>
          _chooseUpload(asset.type, replaceAssetId: replaceAssetId),
      onPreview: _previewAsset,
    );
  }
}

enum _DocumentUploadSource { camera, gallery, imageFile, pdf }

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
  const _VehicleSummary({required this.profile, this.showValidation = true});

  final Map<String, dynamic>? profile;
  final bool showValidation;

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
          if (showValidation)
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
    required this.type,
    required this.label,
    required this.helper,
    required this.icon,
    required this.assets,
    required this.allowsMultiple,
    required this.groupStatus,
    required this.latestPreviewBytes,
    required this.busyAssetId,
    required this.previewingAssetId,
    required this.errorMessage,
    required this.onUpload,
    required this.onPreview,
  });

  final String type;
  final String label;
  final String helper;
  final IconData icon;
  final List<VerificationAssetStatus> assets;
  final bool allowsMultiple;
  final String? groupStatus;
  final Future<Uint8List>? latestPreviewBytes;
  final String? busyAssetId;
  final String? previewingAssetId;
  final String? errorMessage;
  final ValueChanged<String?> onUpload;
  final ValueChanged<VerificationAssetStatus> onPreview;

  @override
  Widget build(BuildContext context) {
    final uploaded = assets.isNotEmpty;
    final latestAsset = uploaded ? assets.last : null;
    final showAddPhoto =
        allowsMultiple &&
        (groupStatus == null || groupStatus == 'PENDING') &&
        assets.every((asset) => asset.reviewStatus == 'PENDING');
    return SoftCard(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              InkWell(
                onTap: latestAsset == null
                    ? null
                    : () => onPreview(latestAsset),
                borderRadius: BorderRadius.circular(AppAppearance.spacing10),
                child: Semantics(
                  button: uploaded,
                  label: uploaded ? 'Abrir $label enviado' : null,
                  child: _buildAssetArtwork(
                    context,
                    uploaded: uploaded,
                    previewBytes: latestPreviewBytes,
                  ),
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
                            ? 'OK · ${assets.length} ${assets.length == 1 ? 'foto adicionada' : 'fotos adicionadas'}'
                            : 'Arquivo enviado',
                        style: const TextStyle(
                          fontSize: AppAppearance.fontSizeBodyHalf,
                          color: DriverColors.success,
                          fontWeight: AppAppearance.fontWeightBold,
                        ),
                      ),
                  ],
                ),
              ),
              if (!uploaded || showAddPhoto)
                SizedBox(
                  width: AppAppearance.layoutSize110,
                  height: AppAppearance.layoutSize40,
                  child: busyAssetId == type
                      ? Row(
                          mainAxisAlignment: MainAxisAlignment.center,
                          children: [
                            const SizedBox(
                              width: AppAppearance.layoutSize16,
                              height: AppAppearance.layoutSize16,
                              child: CircularProgressIndicator(
                                strokeWidth: AppAppearance.layoutSize2_5,
                              ),
                            ),
                            const SizedBox(width: AppAppearance.spacing4),
                            const Flexible(
                              child: Text(
                                'Enviando...',
                                overflow: TextOverflow.ellipsis,
                                style: TextStyle(
                                  fontSize: AppAppearance.fontSizeBodyHalf,
                                ),
                              ),
                            ),
                          ],
                        )
                      : OutlinedButton(
                          onPressed: busyAssetId == null
                              ? () => onUpload(null)
                              : null,
                          child: Text(showAddPhoto ? 'Adicionar' : 'Enviar'),
                        ),
                ),
            ],
          ),
          if (errorMessage != null)
            Padding(
              padding: const EdgeInsets.only(top: AppAppearance.spacing8),
              child: Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  const Icon(
                    Icons.error_outline_rounded,
                    color: AppAppearance.appRed,
                    size: AppAppearance.layoutSize16,
                  ),
                  const SizedBox(width: AppAppearance.spacing4),
                  Expanded(
                    child: Semantics(
                      liveRegion: true,
                      child: Text(
                        errorMessage!,
                        style: TextStyle(
                          color: AppAppearance.appRed,
                          fontSize: AppAppearance.fontSizeSmall,
                        ),
                      ),
                    ),
                  ),
                ],
              ),
            ),
          if (assets.isNotEmpty) ...[
            const SizedBox(height: AppAppearance.spacing8),
            for (final asset in assets)
              Padding(
                padding: const EdgeInsets.only(top: AppAppearance.spacing6),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Row(
                      children: [
                        Icon(
                          asset.reviewStatus == 'APPROVED'
                              ? Icons.check_circle_rounded
                              : asset.reviewStatus == 'REJECTED'
                              ? Icons.error_rounded
                              : Icons.hourglass_top_rounded,
                          size: AppAppearance.layoutSize16,
                          color: asset.reviewStatus == 'APPROVED'
                              ? DriverColors.success
                              : asset.reviewStatus == 'REJECTED'
                              ? AppAppearance.appRed
                              : DriverColors.muted,
                        ),
                        const SizedBox(width: AppAppearance.spacing4),
                        Expanded(
                          child: Text(
                            switch (asset.reviewStatus) {
                              'APPROVED' => 'Aprovado',
                              'REJECTED' => 'Recusado',
                              'IN_REVIEW' => 'Em análise',
                              _ => 'Enviado',
                            },
                            style: TextStyle(
                              fontSize: AppAppearance.fontSizeBodyHalf,
                              color: asset.reviewStatus == 'REJECTED'
                                  ? AppAppearance.appRed
                                  : DriverColors.ink,
                            ),
                          ),
                        ),
                        IconButton(
                          tooltip: 'Visualizar arquivo enviado',
                          onPressed:
                              previewingAssetId == asset.id ||
                                  busyAssetId == asset.id
                              ? null
                              : () => onPreview(asset),
                          icon: previewingAssetId == asset.id
                              ? const SizedBox(
                                  width: AppAppearance.layoutSize18,
                                  height: AppAppearance.layoutSize18,
                                  child: CircularProgressIndicator(
                                    strokeWidth: AppAppearance.layoutSize2,
                                  ),
                                )
                              : const Icon(Icons.visibility_outlined),
                        ),
                        if (asset.reviewStatus == 'REJECTED')
                          OutlinedButton(
                            onPressed: busyAssetId == asset.id
                                ? null
                                : () => onUpload(asset.id),
                            child: busyAssetId == asset.id
                                ? const SizedBox(
                                    width: AppAppearance.layoutSize16,
                                    height: AppAppearance.layoutSize16,
                                    child: CircularProgressIndicator(
                                      strokeWidth: AppAppearance.layoutSize2,
                                    ),
                                  )
                                : const Text('Enviar novamente'),
                          ),
                      ],
                    ),
                    if (asset.reviewStatus == 'REJECTED' &&
                        asset.reviewReason != null)
                      Padding(
                        padding: const EdgeInsets.only(
                          left: AppAppearance.layoutSize21,
                        ),
                        child: Text(
                          'Motivo: ${asset.reviewReason}',
                          style: const TextStyle(
                            fontSize: AppAppearance.fontSizeBodyHalf,
                            color: AppAppearance.appRed,
                          ),
                        ),
                      ),
                  ],
                ),
              ),
          ],
        ],
      ),
    );
  }

  Widget _buildAssetArtwork(
    BuildContext context, {
    required bool uploaded,
    required Future<Uint8List>? previewBytes,
  }) {
    if (!uploaded || previewBytes == null) {
      return _assetPlaceholder(
        uploaded ? Icons.description_outlined : icon,
        uploaded: uploaded,
      );
    }

    return FutureBuilder<Uint8List>(
      future: previewBytes,
      builder: (context, snapshot) {
        if (snapshot.hasError) {
          return Tooltip(
            message: 'Prévia indisponível. Toque no ícone de visualização.',
            child: _assetPlaceholder(
              Icons.broken_image_outlined,
              uploaded: true,
            ),
          );
        }
        if (!snapshot.hasData) {
          return SizedBox(
            width: AppAppearance.layoutSize72,
            height: AppAppearance.layoutSize72,
            child: Center(
              child: CircularProgressIndicator(
                strokeWidth: AppAppearance.layoutSize2,
                color: DriverColors.primary,
              ),
            ),
          );
        }

        return Stack(
          clipBehavior: Clip.none,
          children: [
            ClipRRect(
              borderRadius: BorderRadius.circular(AppAppearance.spacing10),
              child: Image.memory(
                snapshot.data!,
                width: AppAppearance.layoutSize72,
                height: AppAppearance.layoutSize72,
                fit: BoxFit.cover,
                cacheWidth:
                    (AppAppearance.layoutSize72 *
                            MediaQuery.devicePixelRatioOf(context))
                        .round(),
                errorBuilder: (context, error, stackTrace) => Tooltip(
                  message:
                      'Prévia indisponível. Toque no ícone de visualização.',
                  child: _assetPlaceholder(
                    Icons.description_outlined,
                    uploaded: true,
                  ),
                ),
              ),
            ),
            const Positioned(
              right: -AppAppearance.spacing4,
              bottom: -AppAppearance.spacing4,
              child: Icon(
                Icons.check_circle,
                color: DriverColors.success,
                size: AppAppearance.layoutSize22,
              ),
            ),
          ],
        );
      },
    );
  }

  Widget _assetPlaceholder(IconData placeholderIcon, {required bool uploaded}) {
    return Container(
      width: AppAppearance.layoutSize72,
      height: AppAppearance.layoutSize72,
      decoration: BoxDecoration(
        color: uploaded
            ? DriverColors.successContainer
            : DriverColors.surfaceHigh,
        borderRadius: BorderRadius.circular(AppAppearance.spacing10),
      ),
      child: Icon(
        placeholderIcon,
        size: AppAppearance.layoutSize26,
        color: uploaded ? DriverColors.success : DriverColors.muted,
      ),
    );
  }
}
