import 'package:flutter/material.dart';
import 'package:provider/provider.dart';
import 'package:url_launcher/url_launcher.dart';
import '../../providers/auth_provider.dart';
import '../../services/provider_api.dart';
import '../../models/home_layout.dart';
import '../../widgets/block_renderer.dart';
import '../../widgets/account_deletion_button.dart';
import '../../widgets/screen_layout_body.dart';

class ProviderProfileScreen extends StatefulWidget {
  final ProviderApi? api;
  const ProviderProfileScreen({super.key, this.api});
  @override
  State<ProviderProfileScreen> createState() => _ProviderProfileScreenState();
}

class _ProviderProfileScreenState extends State<ProviderProfileScreen>
    with WidgetsBindingObserver {
  final _form = GlobalKey<FormState>();
  final _bio = TextEditingController();
  final _radius = TextEditingController();
  final _model = TextEditingController();
  final _color = TextEditingController();
  final _plate = TextEditingController();
  late final ProviderApi _api;
  String? _vehicle, _error;
  String _serverTitle = 'Perfil e veículo';
  Map<String, dynamic> _mercadoPagoStatus = const {};
  String? _mercadoPagoError;
  bool _loading = true, _saving = false;
  bool _mercadoPagoLoading = false;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    final auth = context.read<AuthProvider>();
    _api = widget.api ?? ProviderApi(token: () => auth.token);
    _load();
    _loadMercadoPagoStatus();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed) _loadMercadoPagoStatus();
  }

  Future<void> _loadMercadoPagoStatus() async {
    try {
      final status = await _api.request('GET', '/payments/mercadopago/status');
      if (mounted && status is Map<String, dynamic>) {
        setState(() {
          _mercadoPagoStatus = status;
          _mercadoPagoError = null;
        });
      }
    } catch (error) {
      if (mounted) {
        setState(
          () => _mercadoPagoError = error.toString().replaceFirst(
            'Exception: ',
            '',
          ),
        );
      }
    }
  }

  Future<void> _connectMercadoPago() async {
    if (_mercadoPagoLoading) return;
    setState(() {
      _mercadoPagoLoading = true;
      _mercadoPagoError = null;
    });
    try {
      final response = await _api.request(
        'POST',
        '/payments/mercadopago/connect',
      );
      final authorizationUrl = response is Map
          ? response['authorizationUrl'] as String?
          : null;
      final uri = authorizationUrl == null
          ? null
          : Uri.tryParse(authorizationUrl);
      if (uri == null ||
          uri.scheme != 'https' ||
          uri.host != 'auth.mercadopago.com.br') {
        throw Exception('O servidor não retornou um endereço OAuth válido.');
      }
      if (!await launchUrl(uri, mode: LaunchMode.externalApplication)) {
        throw Exception(
          'Não foi possível abrir a autorização do Mercado Pago.',
        );
      }
    } catch (error) {
      if (mounted) {
        setState(
          () => _mercadoPagoError = error.toString().replaceFirst(
            'Exception: ',
            '',
          ),
        );
      }
    } finally {
      if (mounted) setState(() => _mercadoPagoLoading = false);
    }
  }

  Future<void> _disconnectMercadoPago() async {
    if (_mercadoPagoLoading) return;
    final shouldDisconnect = await showDialog<bool>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        title: const Text('Desconectar conta Mercado Pago?'),
        content: const Text(
          'O FlowAI removerá o vínculo salvo com este vendedor de teste. '
          'Você poderá conectar outra conta depois. O cadastro da conta e '
          'o histórico de pagamentos não serão apagados.',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(dialogContext).pop(false),
            child: const Text('Cancelar'),
          ),
          TextButton(
            onPressed: () => Navigator.of(dialogContext).pop(true),
            child: Text(
              'Desconectar',
              style: TextStyle(color: Theme.of(context).colorScheme.error),
            ),
          ),
        ],
      ),
    );
    if (shouldDisconnect != true || !mounted) return;

    setState(() {
      _mercadoPagoLoading = true;
      _mercadoPagoError = null;
    });
    try {
      final response = await _api.request(
        'POST',
        '/payments/mercadopago/disconnect',
      );
      if (response is! Map || response['connected'] != false) {
        throw Exception('O servidor não confirmou a desconexão da conta.');
      }
      if (mounted) {
        setState(() {
          _mercadoPagoStatus = {..._mercadoPagoStatus, 'connected': false};
        });
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(
            content: Text(
              'Conta desconectada. Agora conecte o vendedor de teste desejado.',
            ),
          ),
        );
      }
    } catch (error) {
      if (mounted) {
        setState(
          () => _mercadoPagoError = error.toString().replaceFirst(
            'Exception: ',
            '',
          ),
        );
      }
    } finally {
      if (mounted) setState(() => _mercadoPagoLoading = false);
    }
  }

  /// Montadores dos blocos genéricos. Os valores (controladores, validação) são
  /// do app; o que o servidor manda é a apresentação.
  Map<String, BlockBuilder> get _builders => {
    'banner': (context, block) => LayoutBlocks.banner(context, block),
    'list_row': (context, block) => LayoutBlocks.listRow(context, block),
    'text_block': (context, block) => LayoutBlocks.text(context, block),
    'spacer': (context, block) => LayoutBlocks.spacer(block),
    'divider': (context, block) => LayoutBlocks.divider(context, block),
    'screen_title': (context, block) => const SizedBox.shrink(),
    'field': (context, block) => _field(block),
    'select': (context, block) => _select(block),
  };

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
      initialValue: _vehicle,
      decoration: InputDecoration(labelText: block.textOr('', 'label')),
      items: [
        for (final option in options)
          DropdownMenuItem(value: option.key, child: Text(option.label)),
      ],
      onChanged: _saving ? null : (value) => setState(() => _vehicle = value),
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
      case 'vehicleModel':
        return _model;
      case 'vehicleColor':
        return _color;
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
      _model.text = profile['vehicleModel'] as String? ?? '';
      _color.text = profile['vehicleColor'] as String? ?? '';
      _plate.text = profile['vehiclePlate'] as String? ?? '';
      _vehicle = ['carro', 'moto'].contains(profile['vehicleType'])
          ? profile['vehicleType'] as String
          : null;
    } catch (e) {
      if (mounted) _error = e.toString().replaceFirst('Exception: ', '');
    } finally {
      if (mounted) setState(() => _loading = false);
    }
  }

  Future<void> _save({bool validate = true}) async {
    if (_saving || (validate && !_form.currentState!.validate())) return;
    setState(() => _saving = true);
    try {
      await _api.request('PUT', '/providers/me', {
        'bio': _bio.text.trim(),
        'serviceAreaRadiusKm': double.parse(_radius.text.replaceAll(',', '.')),
        'vehicleType': _vehicle,
        'vehicleModel': _model.text.trim(),
        'vehicleColor': _color.text.trim(),
        'vehiclePlate': _plate.text.trim().toUpperCase(),
      });
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(content: Text('Perfil e veículo salvos.')),
        );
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
    WidgetsBinding.instance.removeObserver(this);
    for (final controller in [_bio, _radius, _model, _color, _plate]) {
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
                    useChildWhenUnconfigured: true,
                    onLayoutLoaded: (layout) {
                      final title = LayoutBlocks.appBarTitle(layout);
                      if (mounted && title != null && title != _serverTitle) {
                        setState(() => _serverTitle = title);
                      }
                    },
                    builders: _builders,
                    actions: {
                      'provider.profile.save': (_) => _save(validate: false),
                      'save_profile': (_) => _save(validate: false),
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
                _mercadoPagoConnectCard(),
                const SizedBox(height: 12),
                const AccountDeletionButton(),
              ],
            ),
    );
  }

  Widget _mercadoPagoConnectCard() {
    final configured = _mercadoPagoStatus['configured'] == true;
    final connected = _mercadoPagoStatus['connected'] == true;
    final sandbox = _mercadoPagoStatus['sandboxMode'] == true;
    final webhookConfigured = _mercadoPagoStatus['webhookConfigured'] == true;
    return Padding(
      padding: const EdgeInsets.fromLTRB(20, 0, 20, 12),
      child: Card(
        child: Padding(
          padding: const EdgeInsets.all(16),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              const Text(
                'Mercado Pago (sandbox)',
                style: TextStyle(fontWeight: FontWeight.w700),
              ),
              const SizedBox(height: 6),
              Text(
                !configured || !sandbox
                    ? 'A conexão de teste ainda não está configurada no servidor.'
                    : connected
                    ? 'Conta vendedora de teste conectada para receber pagamentos de corridas.'
                    : 'Conecte uma conta vendedora de teste para habilitar pagamentos de corridas.',
              ),
              if (configured && sandbox && !webhookConfigured) ...[
                const SizedBox(height: 8),
                Text(
                  'Configure o webhook de pagamentos no servidor antes de testar uma corrida.',
                  style: TextStyle(color: Theme.of(context).colorScheme.error),
                ),
              ],
              if (_mercadoPagoError != null) ...[
                const SizedBox(height: 8),
                Text(
                  _mercadoPagoError!,
                  style: TextStyle(color: Theme.of(context).colorScheme.error),
                ),
              ],
              const SizedBox(height: 10),
              Wrap(
                spacing: 8,
                runSpacing: 8,
                children: [
                  FilledButton.icon(
                    onPressed:
                        _mercadoPagoLoading ||
                            !configured ||
                            !sandbox ||
                            connected
                        ? null
                        : _connectMercadoPago,
                    icon: _mercadoPagoLoading
                        ? const SizedBox.square(
                            dimension: 18,
                            child: CircularProgressIndicator(strokeWidth: 2),
                          )
                        : const Icon(Icons.link_rounded),
                    label: Text(
                      connected
                          ? 'Conta conectada'
                          : 'Conectar vendedor de teste',
                    ),
                  ),
                  if (connected)
                    OutlinedButton.icon(
                      onPressed: _mercadoPagoLoading
                          ? null
                          : _disconnectMercadoPago,
                      icon: const Icon(Icons.link_off_rounded),
                      label: const Text('Desconectar conta'),
                    ),
                  IconButton(
                    tooltip: 'Atualizar status Mercado Pago',
                    onPressed: _mercadoPagoLoading
                        ? null
                        : _loadMercadoPagoStatus,
                    icon: const Icon(Icons.refresh_rounded),
                  ),
                ],
              ),
            ],
          ),
        ),
      ),
    );
  }

  /// Tela em código: usada enquanto o layout não existir no banco.
  List<Widget> _fixedBody(dynamic auth) => [
    Text(
      auth.user?.name ?? 'Motorista',
      style: Theme.of(context).textTheme.headlineSmall,
    ),
    const SizedBox(height: 8),
    Text(auth.user?.phone ?? auth.user?.email ?? ''),
    const SizedBox(height: 24),
    const Text('Seu veículo determina quais viagens você recebe.'),
    const SizedBox(height: 16),
    DropdownButtonFormField<String>(
      initialValue: _vehicle,
      decoration: const InputDecoration(labelText: 'Tipo de veículo'),
      items: const [
        DropdownMenuItem(value: 'carro', child: Text('Carro')),
        DropdownMenuItem(value: 'moto', child: Text('Moto')),
      ],
      onChanged: _saving ? null : (value) => setState(() => _vehicle = value),
      validator: (v) => v == null ? 'Selecione carro ou moto' : null,
    ),
    const SizedBox(height: 16),
    TextFormField(
      controller: _model,
      maxLength: 80,
      decoration: const InputDecoration(labelText: 'Modelo do veículo'),
      validator: (v) => (v?.trim().length ?? 0) < 2 ? 'Informe o modelo' : null,
    ),
    const SizedBox(height: 8),
    TextFormField(
      controller: _color,
      maxLength: 40,
      decoration: const InputDecoration(labelText: 'Cor'),
      validator: (v) => (v?.trim().length ?? 0) < 2 ? 'Informe a cor' : null,
    ),
    const SizedBox(height: 8),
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
