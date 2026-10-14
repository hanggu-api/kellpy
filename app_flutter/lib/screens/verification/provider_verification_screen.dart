import 'dart:async';

import 'package:flutter/material.dart';
import 'package:go_router/go_router.dart';
import 'package:image_picker/image_picker.dart';
import 'package:provider/provider.dart';

import '../../providers/auth_provider.dart';
import '../../services/verification_service.dart';
import '../../theme/brand_theme.dart';
import '../../widgets/screen_layout_body.dart';
import '../../widgets/vehicle_form_fields.dart';

/// Verificação do prestador: documento frente/verso, foto e vídeo do carro
/// (prova de condições) + dados do veículo. Upload direto ao S3 privado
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
  final ImagePicker _picker = ImagePicker();
  VerificationStatusInfo? _status;
  bool _loading = true;
  bool _working = false;
  String? _error;
  String? _assetBusy; // tipo sendo enviado agora
  String _screenTitle = 'Verificação do prestador';

  final _vehicle = VehicleFormValues();
  final _vehiclePlateCtrl = TextEditingController();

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
    _vehiclePlateCtrl.dispose();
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
      setState(() {
        _status = status;
        if (status.vehicle != null) {
          String? nonEmpty(String? s) =>
              (s == null || s.isEmpty) ? null : s;
          _vehicle.type ??= nonEmpty(status.vehicle!['vehicleType']);
          _vehicle.brand ??= nonEmpty(status.vehicle!['vehicleBrand']);
          _vehicle.model ??= nonEmpty(status.vehicle!['vehicleModel']);
          _vehicle.color ??= nonEmpty(status.vehicle!['vehicleColor']);
          _vehicle.year ??= nonEmpty(status.vehicle!['vehicleYear']);
          final plate = nonEmpty(status.vehicle!['vehiclePlate']);
          if (plate != null && _vehiclePlateCtrl.text.isEmpty) {
            _vehiclePlateCtrl.text = plate;
            _vehicle.plate = plate;
          }
        }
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
      await _service.uploadToS3(
        uploadUrl: upload.uploadUrl,
        contentType: contentType,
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

  void _applyVehicleValues(Map<String, dynamic> values) {
    String? asString(Object? v) =>
        v is String && v.isNotEmpty ? v : null;
    _vehicle.type = asString(values['vehicleType']) ?? _vehicle.type;
    _vehicle.brand = asString(values['vehicleBrand']) ?? _vehicle.brand;
    _vehicle.model = asString(values['vehicleModel']) ?? _vehicle.model;
    _vehicle.color = asString(values['vehicleColor']) ?? _vehicle.color;
    _vehicle.year = asString(values['vehicleYear']) ?? _vehicle.year;
    final plate = asString(values['vehiclePlate']);
    if (plate != null) {
      _vehicle.plate = plate;
      _vehiclePlateCtrl.text = plate;
    } else {
      _vehicle.plate = _vehiclePlateCtrl.text.trim().isEmpty
          ? _vehicle.plate
          : _vehiclePlateCtrl.text.trim();
    }
  }

  String? _plate() {
    final typed = _vehiclePlateCtrl.text.trim();
    if (typed.isNotEmpty) return typed;
    final stored = _vehicle.plate?.trim() ?? '';
    return stored.isEmpty ? null : stored;
  }

  Future<void> _saveVehicle() async {
    setState(() {
      _working = true;
      _error = null;
    });
    try {
      await _service.updateProviderVehicle(
        vehicleType: _vehicle.type,
        vehicleBrand: _vehicle.brand,
        vehicleModel: _vehicle.model,
        vehicleColor: _vehicle.color,
        vehicleYear: _vehicle.year,
        vehiclePlate: _plate(),
      );
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Dados do veículo salvos ✓')),
      );
    } catch (e) {
      if (!mounted) return;
      setState(() => _error = e.toString().replaceFirst('Exception: ', ''));
    } finally {
      if (mounted) setState(() => _working = false);
    }
  }

  Future<void> _submit() async {
    setState(() {
      _working = true;
      _error = null;
    });
    try {
      await _service.updateProviderVehicle(
        vehicleType: _vehicle.type,
        vehicleBrand: _vehicle.brand,
        vehicleModel: _vehicle.model,
        vehicleColor: _vehicle.color,
        vehicleYear: _vehicle.year,
        vehiclePlate: _plate(),
      );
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

  Future<void> _syncStripeIdentityDocuments() async {
    if (_working) return;
    setState(() {
      _working = true;
      _error = null;
    });
    try {
      final submitted = await _service.syncStripeIdentityDocuments();
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(submitted
              ? 'Cópia enviada à Stripe; os originais continuam no S3 privado.'
              : 'A Stripe não solicitou documentos de identidade neste momento.'),
        ),
      );
    } catch (error) {
      if (!mounted) return;
      setState(() => _error = error.toString().replaceFirst('Exception: ', ''));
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
        controllers: {
          'vehicleType': _vehiclePlateCtrl,
          'vehiclePlate': _vehiclePlateCtrl,
        },
        actions: {
          'verification.provider.upload': (values) async {
            final type = values['assetType']?.toString();
            if (type == null || !_assets.any((asset) => asset.type == type)) {
              throw Exception('Escolha um tipo de documento válido.');
            }
            await _uploadAsset(type);
          },
          'verification.provider.save_vehicle': (values) async {
            _applyVehicleValues(values);
            await _saveVehicle();
          },
          'verification.provider.submit': (values) async {
            _applyVehicleValues(values);
            await _submit();
          },
          'navigation.provider.home': (_) async => context.go('/provider/home'),
        },
        child: SafeArea(
          child: SingleChildScrollView(
            padding: const EdgeInsets.fromLTRB(20, 8, 20, 32),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                _StatusHero(status: _status, loading: _loading),
                const SizedBox(height: 18),
                const _SectionHeader(
                  icon: Icons.directions_car_filled_rounded,
                  title: 'Dados do veículo',
                  subtitle:
                      'Tipo, modelo, cor e placa para conferência nos arquivos.',
                ),
                const SizedBox(height: 12),
                SoftCard(
                  child: Column(
                    children: [
                      VehicleFormFields(
                        values: _vehicle,
                        enabled: !_working,
                        showPlate: false,
                        onChanged: (_) => setState(() {}),
                      ),
                      const SizedBox(height: 12),
                      TextField(
                        controller: _vehiclePlateCtrl,
                        enabled: !_working,
                        textCapitalization: TextCapitalization.characters,
                        maxLength: 10,
                        decoration: const InputDecoration(
                          labelText: 'Placa',
                          prefixIcon: Icon(Icons.pin_rounded),
                        ),
                      ),
                      const SizedBox(height: 14),
                      OutlinedButton.icon(
                        onPressed: _working ? null : _saveVehicle,
                        icon: const Icon(Icons.save_outlined),
                        label: const Text('Salvar dados do veículo'),
                      ),
                    ],
                  ),
                ),
                const SizedBox(height: 18),
                const _SectionHeader(
                  icon: Icons.badge_outlined,
                  title: 'Documentos e veículo',
                  subtitle:
                      'Os originais ficam no armazenamento privado do VeloDireto '
                      '(AWS S3). Uma cópia da identidade só vai à Stripe se ela '
                      'solicitar e você tiver aceitado no cadastro. Vídeo: '
                      'circule o carro mostrando lataria, pneus e interior.',
                ),
                const SizedBox(height: 12),
                for (var i = 0; i < _assets.length; i++) ...[
                  _AssetTile(
                    label: _assets[i].label,
                    helper: _assets[i].helper,
                    icon: _assets[i].isVideo
                        ? Icons.videocam_rounded
                        : Icons.image_outlined,
                    uploaded: uploadedTypes.contains(_assets[i].type),
                    busy: _assetBusy == _assets[i].type,
                    onUpload: () => _uploadAsset(_assets[i].type),
                  ),
                  if (i < _assets.length - 1) const SizedBox(height: 10),
                ],
                if (uploadedTypes.contains('ID_FRONT') &&
                    uploadedTypes.contains('ID_BACK')) ...[
                  const SizedBox(height: 12),
                  OutlinedButton.icon(
                    onPressed: _working ? null : _syncStripeIdentityDocuments,
                    icon: const Icon(Icons.verified_user_outlined),
                    label: const Text('Verificar se a Stripe exige os documentos'),
                  ),
                ],
                const SizedBox(height: 18),
                if (_error != null)
                  Padding(
                    padding: const EdgeInsets.only(bottom: 12),
                    child: Text(
                      _error!,
                      style: TextStyle(
                        color: Colors.red.shade700,
                        fontSize: 13,
                      ),
                    ),
                  ),
                _working
                    ? const Center(
                        child: Padding(
                          padding: EdgeInsets.all(16),
                          child: CircularProgressIndicator(),
                        ),
                      )
                    : FilledButton.icon(
                        onPressed:
                            _status?.isApproved == true || allUploaded == false
                            ? null
                            : _submit,
                        style: FilledButton.styleFrom(
                          backgroundColor: BrandColors.primary,
                          minimumSize: const Size.fromHeight(54),
                        ),
                        icon: const Icon(Icons.send_rounded),
                        label: Text(
                          _status?.isApproved == true
                              ? 'Verificação aprovada ✓'
                              : _status?.isPending == true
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

/// Legado removido: campos de veículo agora usam [VehicleFormFields]
/// (marca → modelo, cor com amostra, ano). Mantido o símbolo para
/// referências antigas de bundle/docs não quebrarem imports.

class _StatusHero extends StatelessWidget {
  const _StatusHero({this.status, this.loading = false});

  final VerificationStatusInfo? status;
  final bool loading;

  @override
  Widget build(BuildContext context) {
    if (loading) {
      return const Center(
        child: Padding(
          padding: EdgeInsets.all(14),
          child: CircularProgressIndicator(strokeWidth: 3),
        ),
      );
    }
    final (IconData, Color, String, String) hero = switch (status?.status) {
      'APPROVED' => (
        Icons.verified_rounded,
        BrandColors.success,
        'Verificado ✓',
        'Seu perfil de prestador está aprovado.',
      ),
      'IN_REVIEW' => (
        Icons.manage_search_rounded,
        BrandColors.primary,
        'Em revisão manual',
        'Estamos revisando seus documentos e o vídeo do carro.',
      ),
      'REJECTED' => (
        Icons.error_rounded,
        Colors.red.shade700,
        'Não aprovado',
        status?.rejectionReason ??
            'Reenvie os arquivos com as correções indicadas.',
      ),
      _ => (
        Icons.verified_user_rounded,
        BrandColors.secondary,
        'Verifique sua identidade',
        'Documentos + vídeo do carro. Obrigatório para publicar serviços.',
      ),
    };
    return SoftCard(
      child: Row(
        children: [
          Icon(hero.$1, size: 40, color: hero.$2),
          const SizedBox(width: 14),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  hero.$3,
                  style: const TextStyle(
                    fontSize: 17,
                    fontWeight: FontWeight.w800,
                    color: BrandColors.ink,
                  ),
                ),
                const SizedBox(height: 3),
                Text(
                  hero.$4,
                  style: const TextStyle(
                    fontSize: 13,
                    color: BrandColors.muted,
                  ),
                ),
              ],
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
          width: 40,
          height: 40,
          decoration: const BoxDecoration(
            color: BrandColors.primaryContainer,
            shape: BoxShape.circle,
          ),
          child: Icon(icon, size: 21, color: BrandColors.primary),
        ),
        const SizedBox(width: 12),
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                title,
                style: const TextStyle(
                  fontSize: 15.5,
                  fontWeight: FontWeight.w800,
                  color: BrandColors.ink,
                ),
              ),
              const SizedBox(height: 2),
              Text(
                subtitle,
                style: const TextStyle(
                  fontSize: 12.5,
                  color: BrandColors.muted,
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
    this.onUpload,
  });

  final String label;
  final String helper;
  final IconData icon;
  final bool uploaded;
  final bool busy;
  final VoidCallback? onUpload;

  @override
  Widget build(BuildContext context) {
    return SoftCard(
      child: Row(
        children: [
          Container(
            width: 42,
            height: 42,
            decoration: BoxDecoration(
              color: uploaded
                  ? BrandColors.successContainer
                  : BrandColors.surfaceHigh,
              shape: BoxShape.circle,
            ),
            child: Icon(
              uploaded ? Icons.check_circle_rounded : icon,
              size: 22,
              color: uploaded
                  ? BrandColors.ink
                  : BrandColors.muted,
            ),
          ),
          const SizedBox(width: 12),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  label,
                  style: const TextStyle(
                    fontSize: 14.5,
                    fontWeight: FontWeight.w700,
                    color: BrandColors.ink,
                  ),
                ),
                const SizedBox(height: 2),
                Text(
                  uploaded ? 'Enviado ✓' : helper,
                  style: const TextStyle(
                    fontSize: 12.5,
                    color: BrandColors.muted,
                  ),
                ),
              ],
            ),
          ),
          SizedBox(
            width: 96,
            height: 40,
            child: busy
                ? Center(child: CircularProgressIndicator(strokeWidth: 2.5))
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
