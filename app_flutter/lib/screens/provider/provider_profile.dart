import 'dart:async';
import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter_svg/flutter_svg.dart';
import 'package:image_picker/image_picker.dart';
import 'package:go_router/go_router.dart';
import 'package:http/http.dart' as http;
import 'package:provider/provider.dart';
import '../../providers/auth_provider.dart';
import '../../services/provider_api.dart';
import '../../models/home_layout.dart';
import '../../widgets/block_renderer.dart';
import '../../widgets/account_deletion_button.dart';
import '../../widgets/screen_layout_body.dart';
import '../../widgets/vehicle_form_fields.dart';
import '../../data/vehicle_catalog.dart';
import '../../utils/avatar_image.dart';

class ProviderProfileScreen extends StatefulWidget {
  final ProviderApi? api;
  final http.Client? layoutClient;
  const ProviderProfileScreen({super.key, this.api, this.layoutClient});
  @override
  State<ProviderProfileScreen> createState() => _ProviderProfileScreenState();
}

class _ProviderProfileScreenState extends State<ProviderProfileScreen> {
  final _form = GlobalKey<FormState>();
  final _bio = TextEditingController();
  final _radius = TextEditingController();
  final _plate = TextEditingController();
  final _vehicleForm = VehicleFormValues();
  late final ProviderApi _api;
  String? _error;
  String? _paymentGateway;
  String? _paymentGatewayError;
  String _serverTitle = 'Perfil e veículo';
  bool _loading = true, _saving = false;
  bool _paymentGatewayLoading = true;
  bool _uploadingAvatar = false;
  final ImagePicker _avatarPicker = ImagePicker();
  bool _editingVehicle = true;
  double _ratingAvg = 0;
  int _ratingCount = 0;
  int _completedTrips = 0;

  @override
  void initState() {
    super.initState();
    final auth = context.read<AuthProvider>();
    _api = widget.api ?? ProviderApi(token: () => auth.token);
    _load();
    _loadPaymentGateway();
  }

  Future<void> _loadPaymentGateway() async {
    if (mounted) {
      setState(() {
        _paymentGatewayLoading = true;
        _paymentGatewayError = null;
      });
    }
    try {
      final gateway = await _api.getOnlinePaymentGateway();
      if (mounted) {
        setState(() {
          _paymentGateway = gateway;
          _paymentGatewayLoading = false;
        });
      }
    } catch (error) {
      if (mounted) {
        setState(() {
          _paymentGatewayError = error.toString().replaceFirst(
            'Exception: ',
            '',
          );
          _paymentGatewayLoading = false;
        });
      }
    }
  }

  void _openPaymentSetup() {
    final path = _paymentGateway == 'PAGBANK'
        ? '/provider/pagbank-connect'
        : '/provider/connect-onboarding';
    context.push(path);
  }

  Widget _paymentSetupAction() {
    if (_paymentGatewayLoading) {
      return const Center(
        child: Padding(
          padding: EdgeInsets.all(12),
          child: CircularProgressIndicator(),
        ),
      );
    }
    if (_paymentGatewayError != null || _paymentGateway == null) {
      return Column(
        children: [
          Text(
            _paymentGatewayError ?? 'Gateway de pagamento indisponível.',
            textAlign: TextAlign.center,
          ),
          const SizedBox(height: 8),
          OutlinedButton.icon(
            onPressed: _loadPaymentGateway,
            icon: const Icon(Icons.refresh_rounded),
            label: const Text('Tentar novamente'),
          ),
        ],
      );
    }
    final providerName = _paymentGateway == 'PAGBANK'
        ? 'PagBank'
        : 'Mercado Pago';
    return SizedBox(
      width: double.infinity,
      height: 52,
      child: FilledButton.icon(
        onPressed: _openPaymentSetup,
        icon: const Icon(Icons.account_balance_outlined),
        label: Text('Configurar recebimentos $providerName'),
      ),
    );
  }

  /// Montadores dos blocos genéricos. Os valores (controladores, validação) são
  /// do app; o que o servidor manda é a apresentação.
  /// Quando o veículo já está salvo, os blocos do veículo viram o card Uber.
  static const _vehicleBlockNames = {
    'vehicle',
    'vehicleBrand',
    'vehicleModel',
    'vehicleColor',
    'vehicleYear',
    'vehiclePlate',
  };

  Map<String, BlockBuilder> get _builders {
    final builders = <String, BlockBuilder>{
      'banner': (context, block) => LayoutBlocks.banner(context, block),
      'list_row': (context, block) => LayoutBlocks.listRow(context, block),
      'text_block': (context, block) => LayoutBlocks.text(context, block),
      'spacer': (context, block) => LayoutBlocks.spacer(block),
      'divider': (context, block) => LayoutBlocks.divider(context, block),
      'screen_title': (context, block) => const SizedBox.shrink(),
      'field': (context, block) {
        final name = block.props['name'] as String?;
        if (name != null && _vehicleBlockNames.contains(name)) {
          return _vehicleServerBlock(context, block);
        }
        return _field(block);
      },
      'select': (context, block) {
        if ((block.props['name'] as String?) == 'vehicle') {
          return _vehicleServerBlock(context, block);
        }
        return _select(block);
      },
    };
    if (_showVehicleCard) {
      // Card já salvo: troca o salvar pelo botão de editar o veículo.
      builders['action_button'] = (context, block) {
        final action = block.props['action'] ?? block.props['actionId'];
        if (action != 'save_profile' && action != 'provider.profile.save') {
          return const SizedBox.shrink();
        }
        return Align(
          alignment: Alignment.centerRight,
          child: TextButton.icon(
            onPressed: _saving
                ? null
                : () => setState(() => _editingVehicle = true),
            icon: const Icon(Icons.edit_rounded, size: 18),
            label: const Text('Editar veículo'),
          ),
        );
      };
    }
    return builders;
  }

  /// Bloco do veículo no layout server-driven: card Uber quando salvo,
  /// formulário nativo completo quando estiver editando. Os blocos de
  /// modelo/cor/ano são escondidos (cobertos pelo formulário); a placa
  /// continua como campo separado para não duplicar.
  Widget _vehicleServerBlock(BuildContext context, LayoutBlock block) {
    final name = block.props['name'] as String?;
    if (_showVehicleCard) {
      final isAnchor = name == 'vehicle' || name == 'vehicleModel';
      if (!isAnchor) return const SizedBox.shrink();
      final auth = context.read<AuthProvider>();
      return _vehicleCard(auth);
    }
    if (name == 'vehicle') {
      // Edição: um único formulário nativo (tipo→marca→modelo, cor, ano).
      return VehicleFormFields(
        values: _vehicleForm,
        enabled: !_saving,
        showPlate: false,
        onChanged: (_) => setState(() {
          _plate.text = _vehicleForm.plate ?? _plate.text;
        }),
      );
    }
    if (name == 'vehiclePlate') return _field(block);
    return const SizedBox.shrink();
  }

  Widget _field(LayoutBlock block) {
    final name = block.props['name'] as String?;
    if (name == null) return const SizedBox.shrink();
    final controller = _controllerFor(name);
    if (controller == null) return const SizedBox.shrink();
    return TextFormField(
      controller: controller,
      maxLength: _intProp(block, 'maxLength', 120),
      maxLines: _intProp(block, 'maxLines', 1),
      keyboardType: LayoutBlocks.keyboardOf(block),
      textCapitalization: LayoutBlocks.capitalizationOf(block),
      decoration: InputDecoration(
        labelText: block.textOr('', 'label'),
        helperText: block.props['helper'] as String?,
      ),
      validator: _validatorFor(name),
    );
  }

  Widget _select(LayoutBlock block) {
    final name = block.props['name'] as String?;
    final options = RideOption.listFrom(block.props, 'options');
    if (name == null || name != 'vehicle' || options.isEmpty) {
      return const SizedBox.shrink();
    }
    return DropdownButtonFormField<String>(
      initialValue: _vehicleForm.type,
      decoration: InputDecoration(labelText: block.textOr('', 'label')),
      items: [
        for (final option in options)
          DropdownMenuItem(value: option.key, child: Text(option.label)),
      ],
      onChanged: _saving
          ? null
          : (value) => setState(() {
              _vehicleForm.type = value;
              _vehicleForm.brand = null;
              _vehicleForm.model = null;
            }),
      validator: (v) =>
          v == null ? block.textOr('Selecione uma opção', 'error') : null,
    );
  }

  int _intProp(LayoutBlock block, String key, int fallback) {
    final value = block.props[key];
    return value is num ? value.toInt().clamp(1, 500) : fallback;
  }

  TextEditingController? _controllerFor(String name) {
    switch (name) {
      case 'bio':
        return _bio;
      case 'radius':
        return _radius;
      case 'vehiclePlate':
        return _plate;
      default:
        return null;
    }
  }

  /// Validações ficam no código: são regra de negócio, não apresentação.
  /// O painel controla o rótulo e a dica (`helper`).
  String? Function(String?) _validatorFor(String name) => (value) {
    final text = value?.trim() ?? '';
    switch (name) {
      case 'vehicleModel':
      case 'vehicleColor':
        return text.length < 2 ? 'Campo obrigatório' : null;
      case 'vehiclePlate':
        return RegExp(r'^[A-Za-z0-9-]{4,10}$').hasMatch(text)
            ? null
            : 'Placa inválida';
      case 'radius':
        final n = double.tryParse(text.replaceAll(',', '.'));
        return n == null || !n.isFinite || n < 1 || n > 500
            ? 'Informe um raio entre 1 e 500 km'
            : null;
      default:
        return null;
    }
  };

  Future<void> _load() async {
    setState(() {
      _loading = true;
      _error = null;
    });
    try {
      final profile = await _api.request('GET', '/providers/me') as Map;
      if (!mounted) return;
      _bio.text = profile['bio'] as String? ?? '';
      _radius.text = '${profile['serviceAreaRadiusKm'] ?? 20}';
      String? asString(Object? v) => v is String && v.isNotEmpty ? v : null;
      final type = asString(profile['vehicleType']);
      _vehicleForm
        ..type = ['carro', 'moto'].contains(type) ? type : null
        ..brand = asString(profile['vehicleBrand'])
        ..model = asString(profile['vehicleModel'])
        ..color = asString(profile['vehicleColor'])
        ..year = asString(profile['vehicleYear'])
        ..plate = asString(profile['vehiclePlate']);
      _plate.text = _vehicleForm.plate ?? '';
      _ratingAvg = _asDouble(profile['ratingAvg']);
      _ratingCount = _asInt(profile['ratingCount']);
      _completedTrips = _asInt(profile['completedTrips']);
      // Se já existe veículo salvo, mostra o card estilo Uber em vez do form.
      _editingVehicle = !_hasSavedVehicle;
      unawaited(_loadEarnings());
    } catch (e) {
      if (mounted) _error = e.toString().replaceFirst('Exception: ', '');
    } finally {
      if (mounted) setState(() => _loading = false);
    }
  }

  double _asDouble(Object? value) {
    if (value is num) return value.toDouble();
    return double.tryParse('${value ?? ''}') ?? 0;
  }

  int _asInt(Object? value) {
    if (value is num) return value.toInt();
    return int.tryParse('${value ?? ''}') ?? 0;
  }

  bool get _hasSavedVehicle =>
      (_vehicleForm.model?.trim().isNotEmpty == true) &&
      (_vehicleForm.plate?.trim().isNotEmpty == true ||
          _plate.text.trim().isNotEmpty);

  bool get _showVehicleCard => _hasSavedVehicle && !_editingVehicle;

  Color get _vehicleColor =>
      VehicleCatalog.colorOf(_vehicleForm.color)?.sample ??
      const Color(0xFF9AA3B2);

  Future<void> _loadEarnings() async {
    try {
      final earnings = await _api.request('GET', '/providers/earnings');
      if (!mounted || earnings is! Map) return;
      final trips = _asInt(earnings['completedTrips']);
      if (trips > 0 && trips != _completedTrips) {
        setState(() => _completedTrips = trips);
      }
    } catch (_) {
      // Earnings é só complemento do card (nº de viagens); ignora falha.
    }
  }

  /// Abre o seletor da foto do motorista (câmera/galeria) e envia para
  /// `PUT /providers/me/avatar`. A foto aparece no cabeçalho e no card do
  /// veículo (também é exibida ao cliente durante a viagem).
  Future<void> _changeAvatar() async {
    final auth = context.read<AuthProvider>();
    final hasPhoto = avatarImageProvider(auth.user?.avatarUrl) != null;
    final action = await showModalBottomSheet<String>(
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
    final XFile? file = await _avatarPicker.pickImage(
      source: action == 'camera' ? ImageSource.camera : ImageSource.gallery,
      imageQuality: 60,
      maxWidth: 512,
      maxHeight: 512,
    );
    if (file == null || !mounted) return;
    final bytes = await file.readAsBytes();
    if (bytes.isEmpty) return;
    final mime = file.mimeType?.isNotEmpty == true
        ? file.mimeType!
        : 'image/jpeg';
    final dataUrl = 'data:$mime;base64,${base64Encode(bytes)}';
    await _saveAvatar(dataUrl);
  }

  Future<void> _saveAvatar(String dataUrl) async {
    setState(() => _uploadingAvatar = true);
    try {
      final response = await _api.request('PUT', '/providers/me/avatar', {
        'avatarUrl': dataUrl,
      });
      if (!mounted) return;
      final saved = response is Map ? response['avatarUrl'] as String? : null;
      context.read<AuthProvider>().updateUserAvatar(saved);
      setState(() {});
    } catch (e) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text(e.toString().replaceFirst('Exception: ', ''))),
      );
    } finally {
      if (mounted) setState(() => _uploadingAvatar = false);
    }
  }

  Future<void> _save({
    bool validate = true,
    Map<String, dynamic>? values,
  }) async {
    if (_saving || (validate && !_form.currentState!.validate())) return;
    setState(() => _saving = true);
    try {
      // Layout server-driven manda `vehicle`/`radius`; o nativo usa controllers.
      final vehicleType =
          (values?['vehicle'] ?? values?['vehicleType']) as String?;
      if (vehicleType == 'carro' || vehicleType == 'moto') {
        _vehicleForm.type = vehicleType;
      }
      final radiusText =
          (values?['radius'] ?? values?['serviceAreaRadiusKm'])?.toString() ??
          _radius.text;
      final bioText = (values?['bio'])?.toString() ?? _bio.text.trim();
      final plateText = (values?['vehiclePlate'])?.toString() ?? _plate.text;
      _vehicleForm
        ..brand = (values?['vehicleBrand'])?.toString() ?? _vehicleForm.brand
        ..model = (values?['vehicleModel'])?.toString() ?? _vehicleForm.model
        ..color = (values?['vehicleColor'])?.toString() ?? _vehicleForm.color
        ..year = (values?['vehicleYear'])?.toString() ?? _vehicleForm.year
        ..plate = plateText.trim().isEmpty
            ? null
            : plateText.trim().toUpperCase();
      await _api.request('PUT', '/providers/me', {
        'bio': bioText,
        'serviceAreaRadiusKm': double.parse(radiusText.replaceAll(',', '.')),
        'vehicleType': _vehicleForm.type,
        'vehicleBrand': _vehicleForm.brand,
        'vehicleModel': _vehicleForm.model,
        'vehicleColor': _vehicleForm.color,
        'vehicleYear': _vehicleForm.year,
        'vehiclePlate': _vehicleForm.plate,
      });
      _plate.text = _vehicleForm.plate ?? '';
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(content: Text('Perfil e veículo salvos.')),
        );
        // Após salvar, esconde o formulário e mostra o card estilo Uber.
        setState(() => _editingVehicle = false);
      }
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text(e.toString().replaceFirst('Exception: ', ''))),
        );
      }
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  @override
  void dispose() {
    for (final controller in [_bio, _radius, _plate]) {
      controller.dispose();
    }
    _api.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final auth = context.watch<AuthProvider>();
    final fallbackWidgets = _fixedBody(auth)..removeLast();
    return Scaffold(
      appBar: AppBar(title: Text(_serverTitle)),
      body: _loading
          ? const Center(child: CircularProgressIndicator())
          : _error != null
          ? Center(
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Text(_error!),
                  TextButton(
                    onPressed: _load,
                    child: const Text('Tentar novamente'),
                  ),
                ],
              ),
            )
          : Column(
              children: [
                Expanded(
                  child: ScreenLayoutBody(
                    screenKey: 'provider_profile',
                    tokenProvider: () => context.read<AuthProvider>().token,
                    client: widget.layoutClient,
                    useChildWhenUnconfigured: true,
                    onLayoutLoaded: (layout) {
                      final title = LayoutBlocks.appBarTitle(layout);
                      if (mounted && title != null && title != _serverTitle) {
                        setState(() => _serverTitle = title);
                      }
                    },
                    builders: _builders,
                    actions: {
                      'provider.profile.save': (values) =>
                          _save(validate: false, values: values),
                      'save_profile': (values) =>
                          _save(validate: false, values: values),
                    },
                    child: Form(
                      key: _form,
                      child: ListView(
                        padding: const EdgeInsets.all(20),
                        children: fallbackWidgets,
                      ),
                    ),
                  ),
                ),
                Padding(
                  padding: const EdgeInsets.fromLTRB(20, 10, 20, 8),
                  child: _paymentSetupAction(),
                ),
                const AccountDeletionButton(),
              ],
            ),
    );
  }

  Widget _vehicleCard(AuthProvider auth) {
    final user = auth.user;
    final name = auth.user?.name.trim();
    final firstName = (name == null || name.isEmpty)
        ? 'Motorista'
        : name.split(RegExp(r'\s+')).first;
    final isMoto = _vehicleForm.type == 'moto';
    final model = (_vehicleForm.model?.trim().isNotEmpty == true)
        ? _vehicleForm.model!.trim()
        : (isMoto ? 'Moto' : 'Carro');
    final colorName = (_vehicleForm.color?.trim().isNotEmpty == true)
        ? _vehicleForm.color!.trim()
        : null;
    final vehicleLabel = colorName == null ? model : '$model - $colorName';
    final plate =
        (_vehicleForm.plate?.trim().isNotEmpty == true
                ? _vehicleForm.plate!.trim()
                : _plate.text.trim())
            .toUpperCase();
    final ratingLabel = _ratingCount > 0
        ? _ratingAvg.toStringAsFixed(1)
        : 'Novo';
    // Ícones claros (branco/prata/bege) ganham fundo escuro para contraste.
    final vehicleColor = _vehicleColor;
    final luminance = vehicleColor.computeLuminance();
    final onVehicle = luminance > 0.6 ? const Color(0xFF1F2937) : Colors.white;
    final avatar = avatarImageProvider(user?.avatarUrl);
    final showAvatar = avatar != null;
    return Container(
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(20),
        border: Border.all(color: const Color(0xFFE5E7EB)),
        boxShadow: const [
          BoxShadow(
            color: Color(0x140B1C30),
            blurRadius: 18,
            offset: Offset(0, 8),
          ),
        ],
      ),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.center,
        children: [
          Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              if (showAvatar)
                Container(
                  width: 72,
                  height: 72,
                  decoration: BoxDecoration(
                    shape: BoxShape.circle,
                    color: vehicleColor.withValues(alpha: 0.14),
                    border: Border.all(
                      color: Colors.black.withValues(alpha: 0.12),
                      width: 2,
                    ),
                  ),
                  child: ClipOval(
                    child: Image(
                      image: avatar,
                      fit: BoxFit.cover,
                      width: 72,
                      height: 72,
                      errorBuilder: (context, error, stackTrace) =>
                          const FlutterLogo(size: 40),
                    ),
                  ),
                )
              else
                Container(
                  width: 72,
                  height: 72,
                  decoration: BoxDecoration(
                    shape: BoxShape.circle,
                    color: vehicleColor,
                    border: Border.all(
                      color: Colors.black.withValues(alpha: 0.12),
                      width: 2,
                    ),
                  ),
                  child: SvgPicture.asset(
                    'assets/icon/vehicle_car_front.svg',
                    colorFilter: ColorFilter.mode(onVehicle, BlendMode.srcIn),
                    semanticsLabel: 'Veículo',
                  ),
                ),
              const SizedBox(height: 6),
              Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Text(
                    ratingLabel,
                    style: const TextStyle(
                      fontWeight: FontWeight.w800,
                      fontSize: 13,
                    ),
                  ),
                  const SizedBox(width: 2),
                  const Icon(
                    Icons.star_rounded,
                    size: 15,
                    color: Color(0xFFF2A900),
                  ),
                ],
              ),
            ],
          ),
          const SizedBox(width: 16),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.end,
              children: [
                Text(
                  plate,
                  textAlign: TextAlign.right,
                  style: const TextStyle(
                    fontSize: 20,
                    fontWeight: FontWeight.w900,
                    letterSpacing: 1.5,
                  ),
                ),
                const SizedBox(height: 4),
                Text(
                  vehicleLabel,
                  textAlign: TextAlign.right,
                  style: const TextStyle(
                    fontSize: 14,
                    color: Color(0xFF4B5563),
                    fontWeight: FontWeight.w600,
                  ),
                ),
                const SizedBox(height: 10),
                Row(
                  mainAxisAlignment: MainAxisAlignment.end,
                  children: [
                    Text(
                      firstName,
                      style: TextStyle(
                        fontSize: 14,
                        color: onVehicle,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                    const Text(
                      ' · ',
                      style: TextStyle(color: Color(0xFF6B7280)),
                    ),
                    Text(
                      '$_completedTrips trips',
                      style: const TextStyle(
                        fontSize: 14,
                        color: Color(0xFF111827),
                        fontWeight: FontWeight.w500,
                      ),
                    ),
                  ],
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }

  /// Cabeçalho do perfil: foto do motorista (toque para trocar), nome e
  /// contato. A foto é opcional — sem foto mostra um ícone de placeholder.
  Widget _profileHeader(dynamic auth) {
    final avatar = avatarImageProvider(auth.user?.avatarUrl);
    return Row(
      crossAxisAlignment: CrossAxisAlignment.center,
      children: [
        Stack(
          children: [
            Container(
              width: 64,
              height: 64,
              decoration: BoxDecoration(
                shape: BoxShape.circle,
                color: const Color(0xFFEEF2F7),
                border: Border.all(color: Colors.black.withValues(alpha: 0.08)),
                image: avatar == null
                    ? null
                    : DecorationImage(image: avatar, fit: BoxFit.cover),
              ),
              child: avatar == null
                  ? const Icon(
                      Icons.person_rounded,
                      size: 34,
                      color: Color(0xFF9AA3B2),
                    )
                  : null,
            ),
            if (_uploadingAvatar)
              Positioned.fill(
                child: Container(
                  decoration: BoxDecoration(
                    shape: BoxShape.circle,
                    color: Colors.black.withValues(alpha: 0.35),
                  ),
                  child: const Center(
                    child: SizedBox(
                      width: 20,
                      height: 20,
                      child: CircularProgressIndicator(
                        strokeWidth: 2,
                        color: Colors.white,
                      ),
                    ),
                  ),
                ),
              ),
          ],
        ),
        const SizedBox(width: 16),
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                auth.user?.name ?? 'Motorista',
                style: Theme.of(context).textTheme.headlineSmall,
              ),
              const SizedBox(height: 4),
              Text(auth.user?.phone ?? auth.user?.email ?? ''),
            ],
          ),
        ),
        IconButton(
          tooltip: 'Foto do motorista',
          onPressed: _uploadingAvatar ? null : _changeAvatar,
          icon: const Icon(Icons.photo_camera_outlined),
        ),
      ],
    );
  }

  /// Tela em código: usada enquanto o layout não existir no banco.
  /// Após salvar, o bloco do veículo vira um card estilo Uber (placa em
  /// destaque + modelo/cor), com botão para editar.
  List<Widget> _fixedBody(dynamic auth) => [
    _profileHeader(auth),
    const SizedBox(height: 24),
    const Text('Seu veículo determina quais viagens você recebe.'),
    const SizedBox(height: 16),
    if (_showVehicleCard) ...[
      _vehicleCard(auth),
      const SizedBox(height: 12),
      Align(
        alignment: Alignment.centerRight,
        child: TextButton.icon(
          onPressed: () => setState(() => _editingVehicle = true),
          icon: const Icon(Icons.edit_rounded, size: 18),
          label: const Text('Editar veículo'),
        ),
      ),
    ] else ...[
      VehicleFormFields(
        values: _vehicleForm,
        enabled: !_saving,
        showPlate: false,
        onChanged: (_) => setState(() {
          _plate.text = _vehicleForm.plate ?? _plate.text;
        }),
      ),
      // Placa espelha o formulário ligado (mantém controller p/ server-driven).
      TextFormField(
        controller: _plate,
        maxLength: 10,
        textCapitalization: TextCapitalization.characters,
        decoration: const InputDecoration(labelText: 'Placa'),
        validator: (v) =>
            RegExp(r'^[A-Za-z0-9-]{4,10}$').hasMatch(v?.trim() ?? '')
            ? null
            : 'Informe uma placa válida',
      ),
    ],
    const SizedBox(height: 8),
    TextFormField(
      controller: _radius,
      keyboardType: const TextInputType.numberWithOptions(decimal: true),
      decoration: const InputDecoration(labelText: 'Raio de atendimento (km)'),
      validator: (v) {
        final n = double.tryParse((v ?? '').replaceAll(',', '.'));
        return n == null || !n.isFinite || n < 1 || n > 500
            ? 'Informe um raio entre 1 e 500 km'
            : null;
      },
    ),
    const SizedBox(height: 16),
    TextFormField(
      controller: _bio,
      maxLength: 500,
      maxLines: 3,
      decoration: const InputDecoration(labelText: 'Sobre você'),
    ),
    const SizedBox(height: 16),
    FilledButton(
      onPressed: _saving ? null : _save,
      child: Text(_saving ? 'Salvando…' : 'Salvar perfil e veículo'),
    ),
    const SizedBox(height: 24),
    const AccountDeletionButton(),
  ];
}
