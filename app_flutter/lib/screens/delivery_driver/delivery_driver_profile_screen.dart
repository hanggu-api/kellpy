import 'dart:async';
import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:go_router/go_router.dart';
import 'package:provider/provider.dart';

import 'package:flowai/theme/app_appearance.dart';
import '../../providers/auth_provider.dart';
import '../../modules/media/media_selection_service.dart';
import '../../modules/media/in_app_camera_page.dart';
import '../../services/store_service.dart';
import '../../services/verification_service.dart';
import '../../theme/provider_theme.dart';
import '../../utils/avatar_image.dart';
import '../../widgets/app_ui/app_dialog.dart';
import '../../widgets/driver_profile_header.dart';
import '../../widgets/logout_confirmation_dialog.dart';
import '../../widgets/vehicle_form_fields.dart';

class DeliveryDriverProfileScreen extends StatefulWidget {
  const DeliveryDriverProfileScreen({super.key});

  @override
  State<DeliveryDriverProfileScreen> createState() =>
      _DeliveryDriverProfileScreenState();
}

class _DeliveryDriverProfileScreenState
    extends State<DeliveryDriverProfileScreen> {
  static const _documents = <({String type, String label, bool video})>[
    (type: 'ID_FRONT', label: 'Documento de identidade — frente', video: false),
    (type: 'ID_BACK', label: 'Documento de identidade — verso', video: false),
    (type: 'VEHICLE_PHOTO', label: 'Foto do veículo', video: false),
    (type: 'VEHICLE_VIDEO', label: 'Vídeo do veículo', video: true),
  ];

  final _formKey = GlobalKey<FormState>();
  final _personalFormKey = GlobalKey<FormState>();
  final _brand = TextEditingController();
  final _model = TextEditingController();
  final _plate = TextEditingController();
  final _name = TextEditingController();
  final _email = TextEditingController();
  final _phone = TextEditingController();
  final _picker = MediaSelectionService();
  late final StoreService _storeService;
  late final VerificationService _verificationService;

  Map<String, dynamic>? _profile;
  VerificationStatusInfo? _verification;
  String? _vehicleType;
  String? _vehicleColor;
  String? _vehicleYear;
  String? _error;
  String? _busyAsset;
  bool _loading = true;
  bool _saving = false;
  bool _savingPersonal = false;
  bool _editingVehicle = false;
  bool _editingPersonal = false;
  bool _uploadingAvatar = false;
  bool _submitting = false;
  bool _loggingOut = false;

  @override
  void initState() {
    super.initState();
    String? tokenProvider() => context.read<AuthProvider>().token;

    _storeService = StoreService(tokenProvider: tokenProvider);
    _verificationService = VerificationService(
      tokenProvider: tokenProvider,
      documentRole: 'delivery-driver',
    );
    unawaited(_load());
  }

  @override
  void dispose() {
    _brand.dispose();
    _model.dispose();
    _plate.dispose();
    _name.dispose();
    _email.dispose();
    _phone.dispose();
    _storeService.dispose();
    _verificationService.dispose();
    super.dispose();
  }

  Future<void> _load() async {
    setState(() {
      _loading = true;
      _error = null;
    });
    try {
      final values = await Future.wait([
        _storeService.getDeliveryDriverProfile(),
        _verificationService.getStatus(),
      ]);
      if (!mounted) return;
      final profile = Map<String, dynamic>.from(values[0] as Map);
      final hasVehicle =
          profile['vehicleType'] != null &&
          profile['vehicleBrand']?.toString().isNotEmpty == true &&
          profile['vehicleModel']?.toString().isNotEmpty == true &&
          profile['vehicleColor']?.toString().isNotEmpty == true &&
          profile['vehicleYear']?.toString().isNotEmpty == true &&
          (profile['vehicleType'] == 'bicicleta' ||
              profile['vehiclePlate']?.toString().isNotEmpty == true);
      setState(() {
        _profile = profile;
        _verification = values[1] as VerificationStatusInfo;
        _vehicleType = profile['vehicleType'] as String?;
        _vehicleColor = profile['vehicleColor']?.toString();
        _vehicleYear = profile['vehicleYear']?.toString();
        _brand.text = profile['vehicleBrand']?.toString() ?? '';
        _model.text = profile['vehicleModel']?.toString() ?? '';
        _plate.text = profile['vehiclePlate']?.toString() ?? '';
        _name.text = profile['name']?.toString() ?? '';
        _email.text = profile['email']?.toString() ?? '';
        _phone.text = profile['phone']?.toString() ?? '';
        _editingVehicle =
            !hasVehicle && profile['vehicleVerificationStatus'] != 'IN_REVIEW';
      });
    } catch (error) {
      if (mounted) setState(() => _error = _message(error));
    } finally {
      if (mounted) setState(() => _loading = false);
    }
  }

  Future<void> _logout() async {
    final confirmed = await showLogoutConfirmationDialog(context);
    if (confirmed != true || !mounted) return;
    setState(() => _loggingOut = true);
    await context.read<AuthProvider>().logout();
    if (mounted) context.go('/login');
  }

  Future<void> _saveVehicle() async {
    if (!_formKey.currentState!.validate()) return;
    final vehicleType = _vehicleType;
    if (vehicleType == null) {
      setState(() => _error = 'Selecione o tipo de veículo.');
      return;
    }
    setState(() {
      _saving = true;
      _error = null;
    });
    try {
      await _storeService.updateDeliveryDriverProfile({
        'vehicleType': vehicleType,
        'vehicleBrand': _brand.text.trim(),
        'vehicleModel': _model.text.trim(),
        'vehicleColor': _vehicleColor,
        'vehicleYear': _vehicleYear,
        'vehiclePlate': vehicleType == 'bicicleta' ? null : _plate.text.trim(),
      });
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text(
            'Veículo salvo. Envie os documentos para nova análise.',
          ),
        ),
      );
      await _load();
    } catch (error) {
      if (mounted) setState(() => _error = _message(error));
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  Future<void> _savePersonalInfo() async {
    if (!_personalFormKey.currentState!.validate()) return;
    final profile = _profile;
    if (profile == null) return;

    final name = _name.text.trim();
    final email = _email.text.trim();
    final phone = _phone.text.trim();
    final changed =
        name != (profile['name']?.toString() ?? '') ||
        email != (profile['email']?.toString() ?? '') ||
        phone != (profile['phone']?.toString() ?? '');
    if (!changed) {
      setState(() => _editingPersonal = false);
      return;
    }

    setState(() {
      _savingPersonal = true;
      _error = null;
    });
    try {
      await context.read<AuthProvider>().updateProfile(
        name: name,
        email: email,
        phone: phone,
      );
      if (!mounted) return;
      setState(() => _editingPersonal = false);
      final message = _verification?.status == null
          ? 'Dados pessoais salvos.'
          : 'Dados salvos. Envie novamente para análise da identidade.';
      ScaffoldMessenger.of(
        context,
      ).showSnackBar(SnackBar(content: Text(message)));
      await _load();
    } catch (error) {
      if (mounted) setState(() => _error = _message(error));
    } finally {
      if (mounted) setState(() => _savingPersonal = false);
    }
  }

  void _cancelPersonalEdit() {
    final profile = _profile;
    if (profile == null) return;
    setState(() {
      _name.text = profile['name']?.toString() ?? '';
      _email.text = profile['email']?.toString() ?? '';
      _phone.text = profile['phone']?.toString() ?? '';
      _editingPersonal = false;
    });
  }

  void _cancelVehicleEdit() {
    final profile = _profile;
    if (profile == null) return;
    setState(() {
      _vehicleType = profile['vehicleType'] as String?;
      _vehicleColor = profile['vehicleColor']?.toString();
      _vehicleYear = profile['vehicleYear']?.toString();
      _brand.text = profile['vehicleBrand']?.toString() ?? '';
      _model.text = profile['vehicleModel']?.toString() ?? '';
      _plate.text = profile['vehiclePlate']?.toString() ?? '';
      _editingVehicle = false;
    });
  }

  Future<void> _changeAvatar() async {
    final auth = context.read<AuthProvider>();
    final hasPhoto = avatarImageProvider(auth.user?.avatarUrl) != null;
    try {
      final action = await showAppFullScreenBottomSheet<String>(
        context: context,
        builder: (sheetContext) => SafeArea(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              ListTile(
                leading: const Icon(Icons.photo_camera_outlined),
                title: const Text('Tirar foto'),
                onTap: () => Navigator.of(sheetContext).pop('camera'),
              ),
              ListTile(
                leading: const Icon(Icons.photo_library_outlined),
                title: const Text('Escolher da galeria'),
                onTap: () => Navigator.of(sheetContext).pop('gallery'),
              ),
              if (hasPhoto)
                ListTile(
                  leading: const Icon(Icons.delete_outline),
                  title: const Text('Remover foto'),
                  onTap: () => Navigator.of(sheetContext).pop('remove'),
                ),
            ],
          ),
        ),
      );
      if (action == null || !mounted) return;
      if (action == 'remove') {
        await _saveAvatar('');
        return;
      }
      final file = action == 'camera'
          ? await InAppCameraPage.capture(
              context,
              allowedModes: const {CameraCaptureMode.photo},
              imageQuality: 60,
              maxWidth: 512,
              maxHeight: 512,
            )
          : await _picker.pickImage(
              imageQuality: 60,
              maxWidth: 512,
              maxHeight: 512,
            );
      if (file == null || !mounted) return;
      final bytes = await file.readAsBytes();
      if (bytes.isEmpty) throw StateError('A imagem selecionada está vazia.');
      if (bytes.length > 512 * 1024) {
        throw StateError('A foto deve ter no máximo 512KB.');
      }
      final mime = file.mimeType?.isNotEmpty == true
          ? file.mimeType!
          : 'image/jpeg';
      if (!const {'image/jpeg', 'image/png', 'image/webp'}.contains(mime)) {
        throw StateError('Use uma foto JPEG, PNG ou WebP.');
      }
      await _saveAvatar('data:$mime;base64,${base64Encode(bytes)}');
    } catch (error) {
      if (mounted) {
        ScaffoldMessenger.of(
          context,
        ).showSnackBar(SnackBar(content: Text(_message(error))));
      }
    }
  }

  Future<void> _saveAvatar(String dataUrl) async {
    setState(() => _uploadingAvatar = true);
    try {
      await context.read<AuthProvider>().saveUserAvatar(dataUrl);
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Foto do perfil atualizada.')),
      );
    } catch (error) {
      if (mounted) {
        ScaffoldMessenger.of(
          context,
        ).showSnackBar(SnackBar(content: Text(_message(error))));
      }
    } finally {
      if (mounted) setState(() => _uploadingAvatar = false);
    }
  }

  Future<void> _upload(String type, bool video) async {
    setState(() {
      _busyAsset = type;
      _error = null;
    });
    try {
      final file = video
          ? await _picker.pickVideo()
          : await _picker.pickImage(imageQuality: 85);
      if (file == null) return;
      final contentType = file.mimeType?.isNotEmpty == true
          ? file.mimeType!
          : (video ? 'video/mp4' : 'image/jpeg');
      final sizeBytes = await file.length();
      if (sizeBytes <= 0) throw StateError('O arquivo selecionado está vazio.');
      final upload = await _verificationService.presignAsset(
        type: type,
        contentType: contentType,
        sizeBytes: sizeBytes,
      );
      await _verificationService.uploadToPrivateStorage(
        uploadUrl: upload.uploadUrl,
        contentType: contentType,
        sizeBytes: sizeBytes,
        bytes: file.openRead(),
      );
      await _load();
    } catch (error) {
      if (mounted) setState(() => _error = _message(error));
    } finally {
      if (mounted) setState(() => _busyAsset = null);
    }
  }

  Future<void> _submit() async {
    final verification = _verification;
    if (verification == null ||
        !verification.requiredAssets.every(verification.hasAsset)) {
      setState(() => _error = 'Envie todos os documentos obrigatórios.');
      return;
    }
    setState(() {
      _submitting = true;
      _error = null;
    });
    try {
      await _verificationService.submitDocuments();
      await _load();
    } catch (error) {
      if (mounted) setState(() => _error = _message(error));
    } finally {
      if (mounted) setState(() => _submitting = false);
    }
  }

  String _message(Object error) =>
      error.toString().replaceFirst(RegExp(r'^Exception:\s*'), '');

  String _statusLabel(String? status) => switch (status) {
    'APPROVED' => 'Aprovado',
    'IN_REVIEW' => 'Em análise',
    'REJECTED' => 'Precisa de ajuste',
    'PENDING' => 'Pendente',
    _ => 'Não iniciado',
  };

  Color _statusColor(String? status) => switch (status) {
    'APPROVED' => DriverColors.positive,
    'IN_REVIEW' || 'PENDING' => DriverColors.warning,
    'REJECTED' => DriverColors.error,
    _ => DriverColors.muted,
  };

  Widget _statusRow(String label, String? status, String? reason) => Padding(
    padding: const EdgeInsets.symmetric(vertical: AppAppearance.spacing6),
    child: Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Expanded(child: Text(label)),
        const SizedBox(width: AppAppearance.layoutSize8),
        Column(
          crossAxisAlignment: CrossAxisAlignment.end,
          children: [
            Text(
              _statusLabel(status),
              style: TextStyle(
                color: _statusColor(status),
                fontWeight: AppAppearance.fontWeightBold,
              ),
            ),
            if (reason != null && reason.isNotEmpty)
              SizedBox(
                width: AppAppearance.layoutSize190,
                child: Text(
                  reason,
                  textAlign: TextAlign.end,
                  style: TextStyle(
                    color: DriverColors.error,
                    fontSize: AppAppearance.fontSizeCaption,
                  ),
                ),
              ),
          ],
        ),
      ],
    ),
  );

  Widget _documentTile(
    ({String type, String label, bool video}) document,
    VerificationStatusInfo? verification,
  ) {
    final uploaded = verification?.hasAsset(document.type) ?? false;
    final busy = _busyAsset == document.type;
    return SoftCard(
      padding: EdgeInsets.zero,
      child: ListTile(
        leading: Icon(
          uploaded ? Icons.check_circle : Icons.upload_file,
          color: uploaded ? DriverColors.positive : DriverColors.primary,
        ),
        title: Text(document.label),
        subtitle: Text(
          uploaded ? 'Arquivo enviado' : 'Obrigatório para análise',
        ),
        trailing: busy
            ? const SizedBox(
                width: AppAppearance.layoutSize24,
                height: AppAppearance.layoutSize24,
                child: CircularProgressIndicator(
                  strokeWidth: AppAppearance.layoutSize2,
                ),
              )
            : const Icon(Icons.add_a_photo_outlined),
        onTap: busy ? null : () => _upload(document.type, document.video),
      ),
    );
  }

  Widget _personalInfoCard(
    Map<String, dynamic>? profile,
    String? identityStatus,
  ) {
    final name = profile?['name']?.toString() ?? '';
    final email = profile?['email']?.toString() ?? '';
    final phone = profile?['phone']?.toString() ?? '';
    return SoftCard(
      padding: EdgeInsets.zero,
      child: Padding(
        padding: const EdgeInsets.all(AppAppearance.spacing16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                Expanded(
                  child: Text(
                    'Dados pessoais',
                    style: Theme.of(context).textTheme.titleMedium,
                  ),
                ),
                if (!_editingPersonal)
                  TextButton.icon(
                    onPressed: () => setState(() {
                      _error = null;
                      _editingPersonal = true;
                    }),
                    icon: const Icon(Icons.edit_outlined),
                    label: const Text('Editar'),
                  ),
              ],
            ),
            if (_editingPersonal) ...[
              Form(
                key: _personalFormKey,
                child: Column(
                  children: [
                    TextFormField(
                      controller: _name,
                      textCapitalization: TextCapitalization.words,
                      maxLength: 120,
                      decoration: const InputDecoration(labelText: 'Nome'),
                      validator: (value) {
                        final length = value?.trim().length ?? 0;
                        return length < 2 || length > 120
                            ? 'Informe um nome válido.'
                            : null;
                      },
                    ),
                    TextFormField(
                      controller: _email,
                      keyboardType: TextInputType.emailAddress,
                      maxLength: 254,
                      decoration: const InputDecoration(labelText: 'E-mail'),
                      validator: (value) {
                        final email = value?.trim() ?? '';
                        return email.isEmpty ||
                                !RegExp(
                                  r'^[^\s@]+@[^\s@]+\.[^\s@]+$',
                                ).hasMatch(email)
                            ? 'Informe um e-mail válido.'
                            : null;
                      },
                    ),
                    TextFormField(
                      controller: _phone,
                      keyboardType: TextInputType.phone,
                      maxLength: 20,
                      decoration: const InputDecoration(labelText: 'Telefone'),
                      validator: (value) {
                        final length = value?.trim().length ?? 0;
                        return length < 8 || length > 20
                            ? 'Informe um telefone válido.'
                            : null;
                      },
                    ),
                  ],
                ),
              ),
              if (identityStatus == 'IN_REVIEW' ||
                  identityStatus == 'APPROVED') ...[
                const SizedBox(height: AppAppearance.layoutSize8),
                Text(
                  'Salvar alterações interromperá a análise de identidade e exigirá um novo envio para revisão.',
                  style: TextStyle(color: DriverColors.warning),
                ),
              ],
              const SizedBox(height: AppAppearance.layoutSize8),
              Row(
                children: [
                  Expanded(
                    child: OutlinedButton(
                      onPressed: _savingPersonal ? null : _cancelPersonalEdit,
                      child: const Text('Cancelar'),
                    ),
                  ),
                  const SizedBox(width: AppAppearance.layoutSize12),
                  Expanded(
                    child: FilledButton(
                      onPressed: _savingPersonal ? null : _savePersonalInfo,
                      child: _savingPersonal
                          ? const SizedBox(
                              height: AppAppearance.layoutSize20,
                              width: AppAppearance.layoutSize20,
                              child: CircularProgressIndicator(
                                strokeWidth: AppAppearance.layoutSize2,
                              ),
                            )
                          : const Text('Salvar dados'),
                    ),
                  ),
                ],
              ),
            ] else ...[
              _profileValue('Nome', name),
              _profileValue('E-mail', email),
              _profileValue('Telefone', phone),
            ],
          ],
        ),
      ),
    );
  }

  Widget _vehicleInfoCard(
    Map<String, dynamic>? profile,
    String? vehicleStatus,
  ) {
    final vehicleType = _vehicleType;
    final typeLabel = switch (vehicleType) {
      'moto' => 'Moto',
      'bicicleta' => 'Bicicleta',
      'carro' => 'Carro',
      _ => '',
    };
    final vehicleSummary = [
      typeLabel,
      profile?['vehicleBrand']?.toString(),
      profile?['vehicleModel']?.toString(),
    ].where((part) => part != null && part.isNotEmpty).join(' • ');
    return SoftCard(
      padding: EdgeInsets.zero,
      child: Padding(
        padding: const EdgeInsets.all(AppAppearance.spacing16),
        child: Column(
          children: [
            if (!_editingVehicle) ...[
              Row(
                children: [
                  Expanded(
                    child: Text(
                      'Meu veículo',
                      style: Theme.of(context).textTheme.titleMedium,
                    ),
                  ),
                  TextButton.icon(
                    onPressed: () => setState(() {
                      _error = null;
                      _editingVehicle = true;
                    }),
                    icon: const Icon(Icons.edit_outlined),
                    label: const Text('Editar'),
                  ),
                ],
              ),
              if (vehicleSummary.isNotEmpty)
                _profileValue('Veículo', vehicleSummary),
              _profileValue('Cor', profile?['vehicleColor']?.toString() ?? ''),
              _profileValue('Ano', profile?['vehicleYear']?.toString() ?? ''),
              if (vehicleType != 'bicicleta')
                _profileValue(
                  'Placa',
                  profile?['vehiclePlate']?.toString() ?? '',
                ),
            ] else ...[
              Form(
                key: _formKey,
                child: Column(
                  children: [
                    DropdownButtonFormField<String>(
                      initialValue: _vehicleType,
                      decoration: const InputDecoration(
                        labelText: 'Tipo de veículo',
                      ),
                      items: const [
                        DropdownMenuItem(value: 'moto', child: Text('Moto')),
                        DropdownMenuItem(
                          value: 'bicicleta',
                          child: Text('Bicicleta'),
                        ),
                        DropdownMenuItem(value: 'carro', child: Text('Carro')),
                      ],
                      onChanged: (value) => setState(() {
                        _vehicleType = value;
                        _brand.clear();
                        _model.clear();
                        if (value == 'bicicleta') _plate.clear();
                      }),
                      validator: (value) =>
                          value == null ? 'Selecione o veículo' : null,
                    ),
                    const SizedBox(height: AppAppearance.layoutSize8),
                    VehicleBrandModelFields(
                      type: _vehicleType,
                      brandController: _brand,
                      modelController: _model,
                      onChanged: () => setState(() {}),
                    ),
                    VehicleColorField(
                      selectedColor: _vehicleColor,
                      onChanged: (value) =>
                          setState(() => _vehicleColor = value),
                    ),
                    VehicleYearField(
                      selectedYear: _vehicleYear,
                      motorcycle: _vehicleType == 'moto',
                      onChanged: (value) =>
                          setState(() => _vehicleYear = value),
                    ),
                    if (_vehicleType != 'bicicleta')
                      _textField(
                        _plate,
                        'Placa',
                        textCapitalization: TextCapitalization.characters,
                      ),
                  ],
                ),
              ),
              if (vehicleStatus == 'IN_REVIEW' ||
                  vehicleStatus == 'APPROVED') ...[
                const SizedBox(height: AppAppearance.layoutSize8),
                Text(
                  'Salvar alterações interromperá a análise do veículo e exigirá novo envio para revisão.',
                  style: TextStyle(color: DriverColors.warning),
                ),
              ],
              const SizedBox(height: AppAppearance.layoutSize12),
              Row(
                children: [
                  Expanded(
                    child: OutlinedButton(
                      onPressed: _saving ? null : _cancelVehicleEdit,
                      child: const Text('Cancelar'),
                    ),
                  ),
                  const SizedBox(width: AppAppearance.layoutSize12),
                  Expanded(
                    child: FilledButton(
                      onPressed: _saving ? null : _saveVehicle,
                      child: _saving
                          ? const SizedBox(
                              height: AppAppearance.layoutSize20,
                              width: AppAppearance.layoutSize20,
                              child: CircularProgressIndicator(
                                strokeWidth: AppAppearance.layoutSize2,
                              ),
                            )
                          : const Text('Salvar veículo'),
                    ),
                  ),
                ],
              ),
            ],
          ],
        ),
      ),
    );
  }

  Widget _profileValue(String label, String value) => Padding(
    padding: const EdgeInsets.symmetric(vertical: AppAppearance.spacing4),
    child: Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        SizedBox(width: AppAppearance.layoutSize72, child: Text(label)),
        const SizedBox(width: AppAppearance.layoutSize8),
        Expanded(child: Text(value.isEmpty ? 'Não informado' : value)),
      ],
    ),
  );

  @override
  Widget build(BuildContext context) {
    final profile = _profile;
    final verification = _verification;
    final authUser = context.watch<AuthProvider>().user;
    final vehicleStatus = profile?['vehicleVerificationStatus'] as String?;
    final identityStatus = verification?.status;
    final avatar = avatarImageProvider(authUser?.avatarUrl);
    final allApproved =
        identityStatus == 'APPROVED' && vehicleStatus == 'APPROVED';
    final allUploaded =
        verification != null &&
        verification.requiredAssets.every(verification.hasAsset);
    final waitingForReview =
        identityStatus == 'IN_REVIEW' || vehicleStatus == 'IN_REVIEW';

    return Scaffold(
      appBar: AppBar(
        title: const Text('Meu perfil'),
        leading: IconButton(
          tooltip: 'Voltar',
          onPressed: () => context.pop(),
          icon: const Icon(Icons.arrow_back),
        ),
        actions: [
          IconButton(
            tooltip: 'Atualizar',
            onPressed: _loading ? null : _load,
            icon: const Icon(Icons.refresh),
          ),
        ],
      ),
      body: _loading
          ? const Center(child: CircularProgressIndicator())
          : RefreshIndicator(
              onRefresh: _load,
              child: ListView(
                padding: EdgeInsets.fromLTRB(
                  AppAppearance.pageGutter(context),
                  AppAppearance.spacing8,
                  AppAppearance.pageGutter(context),
                  AppAppearance.spacing32,
                ),
                children: [
                  SoftCard(
                    padding: EdgeInsets.zero,
                    child: Padding(
                      padding: const EdgeInsets.all(AppAppearance.spacing16),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          DriverProfileHeader(
                            name:
                                authUser?.name ??
                                profile?['name']?.toString() ??
                                'Entregador',
                            subtitle: avatar == null
                                ? 'Envie foto'
                                : 'Foto recebida',
                            subtitleIcon: avatar == null
                                ? Icons.error_outline
                                : Icons.check_circle,
                            subtitleColor: avatar == null
                                ? DriverColors.error
                                : DriverColors.positive,
                            avatar: avatar,
                            uploading: _uploadingAvatar,
                            onChangePhoto: _changeAvatar,
                          ),
                          const Divider(height: AppAppearance.layoutSize24),
                          _statusRow(
                            'Identidade',
                            identityStatus,
                            verification?.rejectionReason,
                          ),
                          _statusRow(
                            'Veículo',
                            vehicleStatus,
                            profile?['vehicleVerificationRejectionReason']
                                as String?,
                          ),
                          if (allApproved)
                            const Text(
                              'Perfil verificado. Você pode ficar disponível para entregas.',
                              style: TextStyle(color: DriverColors.positive),
                            ),
                        ],
                      ),
                    ),
                  ),
                  const SizedBox(height: AppAppearance.layoutSize12),
                  _personalInfoCard(profile, identityStatus),
                  const SizedBox(height: AppAppearance.layoutSize12),
                  _vehicleInfoCard(profile, vehicleStatus),
                  const SizedBox(height: AppAppearance.layoutSize16),
                  Text(
                    'Verificação de identidade e veículo',
                    style: Theme.of(context).textTheme.titleLarge,
                  ),
                  const SizedBox(height: AppAppearance.layoutSize4),
                  const Text(
                    'Envie documento frente e verso e uma foto e um vídeo do veículo. '
                    'A placa é obrigatória para moto e carro.',
                  ),
                  const SizedBox(height: AppAppearance.layoutSize8),
                  for (final document in _documents)
                    _documentTile(document, verification),
                  if (_error != null) ...[
                    const SizedBox(height: AppAppearance.layoutSize8),
                    Text(
                      _error!,
                      style: TextStyle(
                        color: Theme.of(context).colorScheme.error,
                      ),
                    ),
                  ],
                  const SizedBox(height: AppAppearance.layoutSize12),
                  SizedBox(
                    width: double.infinity,
                    child: FilledButton.icon(
                      onPressed:
                          _submitting ||
                              !allUploaded ||
                              waitingForReview ||
                              allApproved
                          ? null
                          : _submit,
                      icon: _submitting
                          ? const SizedBox(
                              height: AppAppearance.layoutSize18,
                              width: AppAppearance.layoutSize18,
                              child: CircularProgressIndicator(
                                strokeWidth: AppAppearance.layoutSize2,
                              ),
                            )
                          : const Icon(Icons.send),
                      label: Text(
                        allApproved
                            ? 'Verificação aprovada'
                            : waitingForReview
                            ? 'Documentos em análise'
                            : 'Enviar para análise',
                      ),
                    ),
                  ),
                  const SizedBox(height: AppAppearance.layoutSize12),
                  ListTile(
                    leading: Icon(
                      Icons.logout_rounded,
                      color: Theme.of(context).colorScheme.error,
                    ),
                    title: Text(
                      'Sair da conta',
                      style: TextStyle(
                        color: Theme.of(context).colorScheme.error,
                      ),
                    ),
                    subtitle: const Text('Encerrar esta sessão'),
                    trailing: _loggingOut
                        ? const SizedBox(
                            width: AppAppearance.layoutSize20,
                            height: AppAppearance.layoutSize20,
                            child: CircularProgressIndicator(
                              strokeWidth: AppAppearance.layoutSize2,
                            ),
                          )
                        : null,
                    onTap: _loggingOut ? null : _logout,
                  ),
                ],
              ),
            ),
    );
  }

  Widget _textField(
    TextEditingController controller,
    String label, {
    TextInputType? keyboardType,
    TextCapitalization textCapitalization = TextCapitalization.none,
    int? maxLength,
  }) => Padding(
    padding: const EdgeInsets.only(top: AppAppearance.spacing8),
    child: TextFormField(
      controller: controller,
      keyboardType: keyboardType,
      textCapitalization: textCapitalization,
      maxLength: maxLength,
      decoration: InputDecoration(labelText: label),
      validator: (value) =>
          (value?.trim().length ?? 0) < 2 ? 'Informe $label' : null,
    ),
  );
}
