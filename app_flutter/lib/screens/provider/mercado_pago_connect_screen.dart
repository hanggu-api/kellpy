import 'package:flutter/material.dart';
import 'package:go_router/go_router.dart';
import 'package:provider/provider.dart';
import 'package:url_launcher/url_launcher.dart';
import '../../providers/auth_provider.dart';
import '../../services/provider_api.dart';

class MercadoPagoConnectScreen extends StatefulWidget {
  const MercadoPagoConnectScreen({super.key, this.api});

  final ProviderApi? api;

  @override
  State<MercadoPagoConnectScreen> createState() =>
      _MercadoPagoConnectScreenState();
}

class _MercadoPagoConnectScreenState extends State<MercadoPagoConnectScreen>
    with WidgetsBindingObserver {
  late final ProviderApi _api;
  Map<String, dynamic> _status = const {};
  List<Map<String, dynamic>> _terminals = const [];
  String? _selectedTerminal;
  String? _error;
  String? _terminalError;
  bool _loading = true;
  bool _saving = false;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    final auth = context.read<AuthProvider>();
    _api = widget.api ?? ProviderApi(token: () => auth.token);
    _load();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed) _load();
  }

  Future<void> _load() async {
    if (mounted) {
      setState(() {
        _loading = true;
        _error = null;
        _terminalError = null;
      });
    }
    try {
      final rawStatus = await _api.request(
        'GET',
        '/payments/mercadopago/status',
      );
      if (rawStatus is! Map) throw Exception('Resposta inválida da conexão');
      final status = Map<String, dynamic>.from(rawStatus);
      if (!mounted) return;
      setState(() {
        _status = status;
        if (status['connected'] != true) {
          _terminals = const [];
          _selectedTerminal = null;
        }
      });

      var terminals = <Map<String, dynamic>>[];
      String? terminalError;
      if (status['connected'] == true) {
        try {
          final rawTerminals = await _api.request(
            'GET',
            '/payments/mercadopago/terminals',
          );
          if (rawTerminals is Map && rawTerminals['terminals'] is List) {
            terminals = (rawTerminals['terminals'] as List)
                .whereType<Map>()
                .map((item) => Map<String, dynamic>.from(item))
                .toList();
          } else {
            terminalError =
                'O servidor retornou uma lista de maquininhas inválida.';
          }
        } catch (error) {
          terminalError = error.toString().replaceFirst('Exception: ', '');
        }
      }
      if (!mounted) return;
      setState(() {
        _terminals = terminals;
        _terminalError = terminalError;
        _selectedTerminal =
            terminals.any((terminal) => terminal['id'] == _statusTerminalId)
            ? _statusTerminalId
            : terminals.isEmpty
            ? null
            : terminals.first['id'] as String?;
        _loading = false;
      });
    } catch (error) {
      if (!mounted) return;
      setState(() {
        _error = error.toString().replaceFirst('Exception: ', '');
        _loading = false;
      });
    }
  }

  String? get _statusTerminalId =>
      _status['terminalId'] is String ? _status['terminalId'] as String : null;

  Map<String, dynamic>? get _configuredTerminal {
    final terminalId = _statusTerminalId;
    if (terminalId == null) return null;
    for (final terminal in _terminals) {
      if (terminal['id'] == terminalId) return terminal;
    }
    return null;
  }

  bool get _terminalReady =>
      _status['terminalConfigured'] == true &&
      _configuredTerminal?['operatingMode'] == 'PDV';

  Future<void> _changeAccount() async {
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        title: const Text('Trocar conta Mercado Pago?'),
        content: const Text(
          'Ao concluir uma nova autorização, a conta atualmente conectada '
          'será substituída. Antes de continuar, confira se o navegador está '
          'usando a conta real vinculada à sua Point Smart 2.',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(dialogContext).pop(false),
            child: const Text('Cancelar'),
          ),
          FilledButton(
            onPressed: () => Navigator.of(dialogContext).pop(true),
            child: const Text('Continuar'),
          ),
        ],
      ),
    );
    if (confirmed == true && mounted) await _connect();
  }

  Future<void> _connect() async {
    setState(() {
      _saving = true;
      _error = null;
    });
    try {
      final response = await _api.request(
        'GET',
        '/payments/mercadopago/oauth/authorize',
      );
      if (response is! Map || response['authorizationUrl'] is! String) {
        throw Exception('O servidor não retornou o endereço de autorização');
      }
      final uri = Uri.parse(response['authorizationUrl'] as String);
      if (!await launchUrl(uri, mode: LaunchMode.externalApplication)) {
        throw Exception('Não foi possível abrir o Mercado Pago');
      }
    } catch (error) {
      if (mounted) {
        setState(() {
          _error = error.toString().replaceFirst('Exception: ', '');
        });
      }
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  Future<void> _configureTerminal() async {
    final terminalId = _selectedTerminal;
    if (terminalId == null) return;
    setState(() {
      _saving = true;
      _error = null;
    });
    try {
      final response = await _api.request(
        'PUT',
        '/payments/mercadopago/terminal',
        {'terminalId': terminalId},
      );
      if (!mounted) return;
      await _load();
      if (response is Map && response['restartRequired'] == true && mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(
            content: Text(
              'Reinicie a Point Smart 2 para concluir a ativação do modo integrado.',
            ),
          ),
        );
      }
    } catch (error) {
      if (mounted) {
        setState(() {
          _error = error.toString().replaceFirst('Exception: ', '');
        });
      }
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    if (widget.api == null) _api.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final connected = _status['connected'] == true;
    final integrationReady = connected && _terminalReady;
    return Scaffold(
      appBar: AppBar(
        title: const Text('Recebimentos Mercado Pago'),
        leading: IconButton(
          tooltip: 'Voltar ao perfil',
          onPressed: () {
            if (context.canPop()) {
              context.pop();
            } else {
              context.go('/provider/profile');
            }
          },
          icon: const Icon(Icons.arrow_back),
        ),
        actions: [
          IconButton(
            onPressed: _loading || _saving ? null : _load,
            tooltip: 'Atualizar',
            icon: const Icon(Icons.refresh_rounded),
          ),
        ],
      ),
      body: _loading
          ? const Center(child: CircularProgressIndicator())
          : ListView(
              padding: const EdgeInsets.all(20),
              children: [
                _integrationStatusCard(
                  accountConnected: connected,
                  terminalReady: _terminalReady,
                  integrationReady: integrationReady,
                ),
                const SizedBox(height: 16),
                Card(
                  child: Padding(
                    padding: const EdgeInsets.all(18),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Row(
                          children: [
                            Icon(
                              connected
                                  ? Icons.check_circle
                                  : Icons.account_balance_wallet_outlined,
                              color: connected ? Colors.green : null,
                            ),
                            const SizedBox(width: 10),
                            Expanded(
                              child: Text(
                                connected
                                    ? 'Conta Mercado Pago conectada'
                                    : 'Conecte sua conta Mercado Pago',
                                style: Theme.of(context).textTheme.titleMedium,
                              ),
                            ),
                          ],
                        ),
                        const SizedBox(height: 10),
                        Text(
                          connected
                              ? 'Os pagamentos da corrida serão recebidos diretamente na sua conta.'
                              : 'A autorização é feita pelo próprio Mercado Pago. O app nunca solicita sua senha.',
                        ),
                        if (!connected) ...[
                          const SizedBox(height: 16),
                          FilledButton.icon(
                            onPressed: _saving ? null : _connect,
                            icon: const Icon(Icons.open_in_new),
                            label: const Text('Conectar conta Mercado Pago'),
                          ),
                        ] else ...[
                          const SizedBox(height: 12),
                          OutlinedButton.icon(
                            onPressed: _saving ? null : _changeAccount,
                            icon: const Icon(Icons.swap_horiz_rounded),
                            label: const Text('Trocar conta Mercado Pago'),
                          ),
                        ],
                      ],
                    ),
                  ),
                ),
                if (connected) ...[
                  const SizedBox(height: 16),
                  Text(
                    'Point Smart 2',
                    style: Theme.of(context).textTheme.titleLarge,
                  ),
                  const SizedBox(height: 8),
                  const Text(
                    'Vincule a maquininha à mesma conta Mercado Pago. Selecione o terminal que corresponde ao número de série da etiqueta do aparelho.',
                  ),
                  const SizedBox(height: 12),
                  if (_terminalError != null)
                    Card(
                      color: Theme.of(context).colorScheme.errorContainer,
                      child: Padding(
                        padding: const EdgeInsets.all(16),
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            const Text(
                              'Conta conectada; não foi possível carregar a Point.',
                              style: TextStyle(fontWeight: FontWeight.w600),
                            ),
                            const SizedBox(height: 8),
                            Text(_terminalError!),
                            const SizedBox(height: 12),
                            OutlinedButton.icon(
                              onPressed: _loading || _saving ? null : _load,
                              icon: const Icon(Icons.refresh_rounded),
                              label: const Text('Tentar novamente'),
                            ),
                          ],
                        ),
                      ),
                    )
                  else if (_terminals.isEmpty)
                    const Card(
                      child: Padding(
                        padding: EdgeInsets.all(16),
                        child: Text(
                          'Nenhum terminal foi encontrado nesta conta. Vincule a Point Smart 2 pelo app do Mercado Pago e atualize esta tela.',
                        ),
                      ),
                    )
                  else ...[
                    DropdownButtonFormField<String>(
                      initialValue: _selectedTerminal,
                      decoration: const InputDecoration(
                        labelText: 'Terminal da Point',
                        border: OutlineInputBorder(),
                      ),
                      items: [
                        for (final terminal in _terminals)
                          DropdownMenuItem(
                            value: terminal['id'] as String,
                            child: Text(
                              '${(terminal['id'] as String).split('__').last} — ${terminal['operatingMode']}',
                            ),
                          ),
                      ],
                      onChanged: _saving
                          ? null
                          : (value) =>
                                setState(() => _selectedTerminal = value),
                    ),
                    const SizedBox(height: 12),
                    FilledButton(
                      onPressed:
                          _saving ||
                              _selectedTerminal == null ||
                              (_status['terminalConfigured'] == true &&
                                  _selectedTerminal == _statusTerminalId)
                          ? null
                          : _configureTerminal,
                      child: _saving
                          ? const SizedBox(
                              width: 20,
                              height: 20,
                              child: CircularProgressIndicator(strokeWidth: 2),
                            )
                          : const Text('Configurar terminal'),
                    ),
                  ],
                  if (_terminalReady) ...[
                    const SizedBox(height: 12),
                    const ListTile(
                      contentPadding: EdgeInsets.zero,
                      leading: Icon(Icons.point_of_sale, color: Colors.green),
                      title: Text(
                        'Cobrança do app configurada na Point Smart 2',
                      ),
                      subtitle: Text(
                        'Modo PDV confirmado. O bloqueio em modo quiosque '
                        'ainda não foi confirmado.',
                      ),
                    ),
                  ],
                ],
                if (_error != null) ...[
                  const SizedBox(height: 12),
                  Text(_error!, style: const TextStyle(color: Colors.red)),
                ],
              ],
            ),
    );
  }

  Widget _integrationStatusCard({
    required bool accountConnected,
    required bool terminalReady,
    required bool integrationReady,
  }) {
    final colorScheme = Theme.of(context).colorScheme;
    final statusColor = integrationReady
        ? Colors.amber.shade900
        : colorScheme.onSurfaceVariant;

    return Card(
      color: integrationReady
          ? Colors.amber.withValues(alpha: 0.10)
          : colorScheme.surfaceContainerLow,
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                Icon(
                  integrationReady
                      ? Icons.warning_amber_rounded
                      : Icons.pending_outlined,
                  color: statusColor,
                ),
                const SizedBox(width: 10),
                Expanded(
                  child: Text(
                    integrationReady
                        ? 'Cobrança integrada configurada; modo quiosque pendente'
                        : 'Integração de cobrança pendente',
                    style: Theme.of(context).textTheme.titleMedium?.copyWith(
                      color: statusColor,
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                ),
              ],
            ),
            const SizedBox(height: 12),
            _statusCheck(
              icon: Icons.account_balance_wallet_outlined,
              label: 'Conta Mercado Pago conectada',
              complete: accountConnected,
            ),
            const SizedBox(height: 8),
            _statusCheck(
              icon: Icons.point_of_sale,
              label: 'Point Smart 2 vinculada à conta',
              complete: terminalReady,
            ),
            const SizedBox(height: 8),
            _statusCheck(
              icon: Icons.sync_alt,
              label: 'Modo integrado (PDV) ativo',
              complete: terminalReady,
            ),
            const SizedBox(height: 8),
            _statusCheck(
              icon: Icons.lock_outline,
              label: 'Modo quiosque: menus bloqueados ao motorista',
              complete: false,
            ),
            if (integrationReady) ...[
              const SizedBox(height: 12),
              const Text(
                'O app consegue enviar uma cobrança à maquininha. '
                'O pagamento só aparece como aprovado depois da confirmação '
                'da transação na Point.',
              ),
              const SizedBox(height: 12),
              Container(
                padding: const EdgeInsets.all(12),
                decoration: BoxDecoration(
                  color: colorScheme.surfaceContainerHighest,
                  borderRadius: BorderRadius.circular(12),
                ),
                child: const Text(
                  'A maquininha ainda não está confirmada como bloqueada em '
                  'modo quiosque. O modo PDV permite enviar cobranças do app, '
                  'mas não bloqueia os menus nem o uso manual da Point. '
                  'Cobranças feitas diretamente nela podem não ficar '
                  'vinculadas à corrida.',
                ),
              ),
            ],
          ],
        ),
      ),
    );
  }

  Widget _statusCheck({
    required IconData icon,
    required String label,
    required bool complete,
  }) {
    final color = complete ? Colors.green.shade700 : Colors.grey.shade600;
    return Row(
      children: [
        Icon(icon, size: 22, color: color),
        const SizedBox(width: 10),
        Expanded(child: Text(label)),
        Icon(
          complete ? Icons.check_circle : Icons.radio_button_unchecked,
          color: color,
          size: 22,
        ),
      ],
    );
  }
}
