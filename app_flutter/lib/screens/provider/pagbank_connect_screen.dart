import 'package:flutter/material.dart';
import 'package:provider/provider.dart';
import 'package:url_launcher/url_launcher.dart';

import '../../providers/auth_provider.dart';
import '../../services/provider_api.dart';

class PagBankConnectScreen extends StatefulWidget {
  const PagBankConnectScreen({super.key, this.api});

  final ProviderApi? api;

  @override
  State<PagBankConnectScreen> createState() => _PagBankConnectScreenState();
}

class _PagBankConnectScreenState extends State<PagBankConnectScreen>
    with WidgetsBindingObserver {
  late final ProviderApi _api;
  final _emailController = TextEditingController();
  final _smsCodeController = TextEditingController();
  bool _loading = true;
  bool _busy = false;
  bool _connected = false;
  bool _sandboxSmsEnabled = false;
  String? _smsAuthorizationId;
  String? _smsPhoneNumber;
  String? _error;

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
      });
    }
    try {
      final result = await _api.request('GET', '/payments/pagbank/connection');
      if (result is! Map || result['connected'] is! bool) {
        throw const FormatException('Resposta inválida da conexão PagBank.');
      }
      if (mounted) {
        setState(() {
          _connected = result['connected'] as bool;
          _sandboxSmsEnabled = result['smsTestEnabled'] == true;
          _loading = false;
        });
      }
    } catch (error) {
      if (mounted) {
        setState(() {
          _error = error.toString().replaceFirst('Exception: ', '');
          _loading = false;
        });
      }
    }
  }

  Future<void> _connect() async {
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      final result = await _api.request('POST', '/payments/pagbank/connect');
      if (result is! Map || result['authorizationUrl'] is! String) {
        throw const FormatException(
          'O servidor não retornou o endereço OAuth.',
        );
      }
      final uri = Uri.tryParse(result['authorizationUrl'] as String);
      if (uri == null ||
          uri.scheme != 'https' ||
          !{
            'connect.pagbank.com.br',
            'connect.sandbox.pagbank.com.br',
          }.contains(uri.host) ||
          !await launchUrl(uri, mode: LaunchMode.externalApplication)) {
        throw const FormatException(
          'Não foi possível abrir a autorização PagBank.',
        );
      }
    } catch (error) {
      if (mounted) {
        setState(() {
          _error = error.toString().replaceFirst('Exception: ', '');
        });
      }
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _requestSandboxSms() async {
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      final result = await _api.request(
        'POST',
        '/payments/pagbank/connect/sms/authorize',
        {'email': _emailController.text.trim()},
      );
      if (result is! Map || result['authorizationId'] is! String) {
        throw const FormatException(
          'O servidor não retornou a autorização SMS do Sandbox.',
        );
      }
      if (!mounted) return;
      setState(() {
        _smsAuthorizationId = result['authorizationId'] as String;
        _smsPhoneNumber = result['phoneNumber'] as String?;
      });
    } catch (error) {
      if (mounted) {
        setState(() {
          _error = error.toString().replaceFirst('Exception: ', '');
        });
      }
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _confirmSandboxSms() async {
    final authorizationId = _smsAuthorizationId;
    if (authorizationId == null) return;
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      await _api.request('POST', '/payments/pagbank/connect/sms/token', {
        'email': _emailController.text.trim(),
        'authorizationId': authorizationId,
        'smsCode': _smsCodeController.text.trim(),
      });
      if (!mounted) return;
      _smsCodeController.clear();
      setState(() {
        _smsAuthorizationId = null;
        _smsPhoneNumber = null;
      });
      await _load();
    } catch (error) {
      if (mounted) {
        setState(() {
          _error = error.toString().replaceFirst('Exception: ', '');
        });
      }
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _disconnect() async {
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        title: const Text('Desconectar conta PagBank?'),
        content: const Text(
          'Você deixará de receber novas corridas que usam o PagBank até conectar novamente.',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(dialogContext).pop(false),
            child: const Text('Cancelar'),
          ),
          FilledButton(
            onPressed: () => Navigator.of(dialogContext).pop(true),
            child: const Text('Desconectar'),
          ),
        ],
      ),
    );
    if (confirmed != true || !mounted) return;
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      await _api.request('DELETE', '/payments/pagbank/connection');
      await _load();
    } catch (error) {
      if (mounted) {
        setState(() {
          _error = error.toString().replaceFirst('Exception: ', '');
        });
      }
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    _emailController.dispose();
    _smsCodeController.dispose();
    if (widget.api == null) _api.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        title: const Text('Recebimentos PagBank'),
        actions: [
          IconButton(
            onPressed: _loading || _busy ? null : _load,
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
                Card(
                  child: Padding(
                    padding: const EdgeInsets.all(18),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Row(
                          children: [
                            Icon(
                              _connected
                                  ? Icons.check_circle
                                  : Icons.account_balance_wallet_outlined,
                              color: _connected ? Colors.green : null,
                            ),
                            const SizedBox(width: 10),
                            Expanded(
                              child: Text(
                                _connected
                                    ? 'Conta PagBank conectada'
                                    : 'Conecte sua conta PagBank',
                                style: Theme.of(context).textTheme.titleMedium,
                              ),
                            ),
                          ],
                        ),
                        const SizedBox(height: 12),
                        Text(
                          _connected
                              ? 'Sua conta está vinculada para receber sua parte das corridas PagBank concluídas.'
                              : 'A autorização é feita no PagBank. O aplicativo não solicita nem armazena sua senha.',
                        ),
                        const SizedBox(height: 16),
                        if (_connected)
                          OutlinedButton.icon(
                            onPressed: _busy ? null : _disconnect,
                            icon: const Icon(Icons.link_off_rounded),
                            label: const Text('Desconectar PagBank'),
                          )
                        else
                          Column(
                            crossAxisAlignment: CrossAxisAlignment.stretch,
                            children: [
                              FilledButton.icon(
                                onPressed: _busy ? null : _connect,
                                icon: const Icon(Icons.open_in_new_rounded),
                                label: const Text('Conectar conta PagBank'),
                              ),
                              if (_sandboxSmsEnabled) ...[
                                const SizedBox(height: 20),
                                const Divider(),
                                const SizedBox(height: 8),
                                Text(
                                  'Teste de integração Sandbox',
                                  style: Theme.of(context).textTheme.titleSmall,
                                ),
                                const SizedBox(height: 8),
                                const Text(
                                  'Use o e-mail da conta de vendedor de teste. '
                                  'Não informe CPF nem senha aqui. O PagBank '
                                  'simula a autorização via SMS usando os dados '
                                  'de teste oficiais.',
                                ),
                                const SizedBox(height: 8),
                                TextField(
                                  controller: _emailController,
                                  keyboardType: TextInputType.emailAddress,
                                  autocorrect: false,
                                  decoration: const InputDecoration(
                                    labelText: 'E-mail do vendedor Sandbox',
                                  ),
                                ),
                                if (_smsAuthorizationId == null) ...[
                                  const SizedBox(height: 8),
                                  OutlinedButton.icon(
                                    onPressed: _busy
                                        ? null
                                        : _requestSandboxSms,
                                    icon: const Icon(Icons.sms_outlined),
                                    label: const Text(
                                      'Solicitar autorização de teste',
                                    ),
                                  ),
                                ] else ...[
                                  const SizedBox(height: 8),
                                  Text(
                                    _smsPhoneNumber == null
                                        ? 'Autorização solicitada. Código simulado: 123456.'
                                        : 'Autorização para $_smsPhoneNumber. '
                                              'Código simulado: 123456.',
                                  ),
                                  TextField(
                                    controller: _smsCodeController,
                                    keyboardType: TextInputType.number,
                                    decoration: const InputDecoration(
                                      labelText: 'Código SMS',
                                    ),
                                  ),
                                  const SizedBox(height: 8),
                                  FilledButton(
                                    onPressed: _busy
                                        ? null
                                        : _confirmSandboxSms,
                                    child: const Text(
                                      'Confirmar e conectar Sandbox',
                                    ),
                                  ),
                                ],
                              ],
                            ],
                          ),
                        if (_busy) ...[
                          const SizedBox(height: 12),
                          const LinearProgressIndicator(),
                        ],
                      ],
                    ),
                  ),
                ),
                if (_error != null) ...[
                  const SizedBox(height: 12),
                  Text(
                    _error!,
                    style: TextStyle(
                      color: Theme.of(context).colorScheme.error,
                    ),
                  ),
                ],
              ],
            ),
    );
  }
}
