import 'dart:convert';

import 'package:flutter/foundation.dart' show kIsWeb;
import 'package:flutter/material.dart';
import 'package:go_router/go_router.dart';
import 'package:provider/provider.dart';
import 'package:uuid/uuid.dart';
import '../../providers/auth_provider.dart';
import '../../providers/service_provider.dart';
import 'mercado_pago_card_entry.dart';
import 'pagbank_card_entry.dart';
import '../../theme/brand_theme.dart';
import '../../widgets/screen_layout_body.dart';
import '../../utils/app_logger.dart';

class WalletScreen extends StatefulWidget {
  const WalletScreen({super.key});

  @override
  State<WalletScreen> createState() => _WalletScreenState();
}

class _WalletScreenState extends State<WalletScreen> {
  String _screenTitle = 'Carteira';
  List<Map<String, dynamic>> _cards = const [];
  List<Map<String, dynamic>> _mercadoPagoCards = const [];
  List<Map<String, dynamic>> _pagBankCards = const [];
  String? _mercadoPagoPublicKey;
  String? _mercadoPagoCardSavingReason;
  bool _loading = true;
  bool _busy = false;
  bool _mercadoPagoCardSavingEnabled = false;
  bool _mercadoPagoSandboxMode = false;
  bool _mercadoPagoConsent = false;
  bool _pagBankConsent = false;
  String? _error;
  String? _mercadoPagoDiagnosticId;
  final List<String> _mercadoPagoDiagnosticLines = [];

  @override
  void initState() {
    super.initState();
    _reloadCards();
  }

  Future<void> _reloadCards() async {
    if (mounted) {
      setState(() {
        _loading = true;
        _error = null;
      });
    }
    try {
      final service = context.read<ServiceProvider>();
      Future<({List<Map<String, dynamic>> cards, String? error})> load(
        Future<List<Map<String, dynamic>>> request,
      ) async {
        try {
          return (cards: await request, error: null);
        } catch (error) {
          return (
            cards: const <Map<String, dynamic>>[],
            error: _message(error),
          );
        }
      }

      final results = await Future.wait([
        load(service.getSavedCards()),
        load(service.getMercadoPagoSavedCards()),
        load(service.getPagBankSavedCards()),
      ]);
      final cards = results[0].cards;
      final mercadoPagoCards = results[1].cards;
      final pagBankCards = results[2].cards;
      Map<String, dynamic> cardConfig = const {};
      String? configError;
      try {
        cardConfig = await service.getMercadoPagoSavedCardConfig();
      } catch (error) {
        configError = _message(error);
      }
      final errors = results
          .map((result) => result.error)
          .whereType<String>()
          .toList();
      if (configError != null) errors.add(configError);
      if (mounted) {
        setState(() {
          _cards = cards;
          _mercadoPagoCards = mercadoPagoCards;
          _pagBankCards = pagBankCards;
          _mercadoPagoCardSavingEnabled = cardConfig['enabled'] == true;
          _mercadoPagoPublicKey = cardConfig['publicKey'] as String?;
          _mercadoPagoCardSavingReason = cardConfig['reason'] as String?;
          _mercadoPagoSandboxMode = cardConfig['sandboxMode'] == true;
          _error = errors.isEmpty ? null : errors.join('\n');
        });
      }
    } catch (error) {
      if (mounted) setState(() => _error = _message(error));
    } finally {
      if (mounted) setState(() => _loading = false);
    }
  }

  Future<void> _addMercadoPagoCard() async {
    if (_busy ||
        !_mercadoPagoConsent ||
        !_mercadoPagoCardSavingEnabled ||
        _mercadoPagoPublicKey == null ||
        kIsWeb) {
      return;
    }
    setState(() {
      _busy = true;
      _error = null;
    });
    final requestId = const Uuid().v4();
    _mercadoPagoDiagnosticId = requestId;
    _mercadoPagoDiagnosticLines.clear();
    _recordMercadoPagoDiagnostic('fluxo_iniciado');
    try {
      final tokenizedCard = await showDialog<Map<String, dynamic>>(
        context: context,
        barrierDismissible: false,
        builder: (_) => MercadoPagoCardEntryDialog(
          publicKey: _mercadoPagoPublicKey!,
          diagnosticRequestId: requestId,
          onDiagnostic: (stage, {status, code}) =>
              _recordMercadoPagoDiagnostic(stage, status: status, code: code),
        ),
      );
      if (tokenizedCard == null || !mounted) {
        _recordMercadoPagoDiagnostic('formulario_cancelado');
        return;
      }
      _recordMercadoPagoDiagnostic('enviando_token_ao_backend');
      await context.read<ServiceProvider>().saveMercadoPagoCard(
        tokenizedCard: tokenizedCard['token'] as String,
        consent: true,
        diagnosticRequestId: requestId,
      );
      _recordMercadoPagoDiagnostic('cartao_salvo_no_backend', status: 201);
      await _reloadCards();
      if (!mounted) return;
      setState(() => _mercadoPagoConsent = false);
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text('Cartão salvo com segurança pelo Mercado Pago.'),
        ),
      );
    } catch (error) {
      if (mounted) {
        if (error is MercadoPagoCardRequestException) {
          if (error.sandboxCustomerEmail != null) {
            _recordMercadoPagoDiagnostic(
              'cliente_sandbox_gerado',
              email: error.sandboxCustomerEmail,
            );
          }
          if (error.upstreamRequest != null) {
            _recordMercadoPagoDiagnostic(
              'requisicao_mercado_pago',
              message: jsonEncode(error.upstreamRequest),
            );
          }
          _recordMercadoPagoDiagnostic(
            'backend_recusou_operacao',
            status: error.statusCode,
            code: error.upstreamCode,
            message: error.upstreamMessage,
          );
          if (error.upstreamResponse != null) {
            _recordMercadoPagoDiagnostic(
              'resposta_mercado_pago',
              message: error.upstreamResponse,
            );
          }
          if (error.upstreamRequestId != null) {
            _recordMercadoPagoDiagnostic(
              'referencia_mercado_pago',
              reference: error.upstreamRequestId,
            );
          }
        } else {
          _recordMercadoPagoDiagnostic(
            'fluxo_falhou',
            code: error.runtimeType.toString(),
          );
        }
        final message = _message(error);
        setState(() => _error = message);
        ScaffoldMessenger.of(
          context,
        ).showSnackBar(SnackBar(content: Text(message)));
      }
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  String _safeDiagnosticText(String value) => value
      .replaceAll(
        RegExp(
          r'\b[A-Z0-9._%+-]+@[A-Z0-9.-]+\.[A-Z]{2,}\b',
          caseSensitive: false,
        ),
        '[email redigido]',
      )
      .replaceAll(RegExp(r'\b(?:\d[\s.-]?){8,}\b'), '[número redigido]')
      .replaceAll(
        RegExp(r'\b(?:APP_USR|TEST)-[A-Za-z0-9_-]+\b'),
        '[credencial redigida]',
      )
      .replaceAll(
        RegExp(r'\bBearer\s+\S+', caseSensitive: false),
        'Bearer [redigido]',
      )
      .replaceAll(RegExp(r'[\r\n\t]'), ' ')
      .trim();

  String? _safeSandboxEmail(String? value) {
    if (value == null) return null;
    final normalized = value.trim().toLowerCase();
    return RegExp(r'^testuser\d{1,10}@testuser\.com$').hasMatch(normalized)
        ? normalized
        : null;
  }

  void _recordMercadoPagoDiagnostic(
    String stage, {
    int? status,
    String? code,
    String? message,
    String? reference,
    String? email,
  }) {
    final requestId = _mercadoPagoDiagnosticId;
    final line = [
      'etapa=$stage',
      if (status != null) 'HTTP=$status',
      if (code != null && code.isNotEmpty)
        'codigo=${_safeDiagnosticText(code)}',
      if (message != null && message.isNotEmpty)
        'detalhe=${_safeDiagnosticText(message)}',
      if (reference != null && reference.isNotEmpty)
        'referência Mercado Pago=${_safeDiagnosticText(reference)}',
      if (_safeSandboxEmail(email) case final safeEmail?)
        'email sandbox=$safeEmail',
      if (requestId != null) 'referencia=$requestId',
    ].join(' | ');
    AppLogger.info('MercadoPagoCard', line);
    if (!mounted) return;
    setState(() {
      _mercadoPagoDiagnosticLines.add(line);
      if (_mercadoPagoDiagnosticLines.length > 12) {
        _mercadoPagoDiagnosticLines.removeAt(0);
      }
    });
  }

  Future<void> _addPagBankCard() async {
    if (_busy || !_pagBankConsent || kIsWeb) return;
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      final service = context.read<ServiceProvider>();
      final config = await service.getPagBankCardPublicKey();
      if (!mounted) return;
      final publicKey = config['publicKey'] as String;
      final encryptedCard = await showDialog<Map<String, dynamic>>(
        context: context,
        barrierDismissible: false,
        builder: (_) => PagBankCardEntryDialog(publicKey: publicKey),
      );
      if (encryptedCard == null || !mounted) return;
      await service.savePagBankCard(
        encryptedCard: encryptedCard['encryptedCard'] as String,
        holderName: encryptedCard['holderName'] as String,
        taxId: encryptedCard['taxId'] as String,
      );
      await _reloadCards();
      if (!mounted) return;
      setState(() => _pagBankConsent = false);
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text('Cartão salvo com segurança pelo PagBank.'),
        ),
      );
    } catch (error) {
      if (mounted) setState(() => _error = _message(error));
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _setDefault(String cardId) async {
    await _runCardAction(
      () => context.read<ServiceProvider>().setDefaultStripeCard(cardId),
    );
  }

  Future<void> _removeCard(String cardId) async {
    await _runCardAction(
      () => context.read<ServiceProvider>().removeStripeCard(cardId),
    );
  }

  Future<void> _runCardAction(Future<void> Function() action) async {
    if (_busy) return;
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      await action();
      await _reloadCards();
    } catch (error) {
      if (mounted) setState(() => _error = _message(error));
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  String _message(Object error) =>
      error.toString().replaceFirst('Exception: ', '');

  String _mercadoPagoCardSavingMessage() {
    switch (_mercadoPagoCardSavingReason) {
      case 'credentials_missing':
        return 'O servidor ainda não tem a chave pública e o access token da plataforma Mercado Pago configurados para este ambiente.';
      case 'production_gate_disabled':
        return 'O cadastro de cartões em produção permanece desativado até a aprovação dos requisitos de segurança e PCI DSS.';
      default:
        if (_mercadoPagoSandboxMode) {
          return 'No sandbox, configure no servidor o par de credenciais de teste do painel Mercado Pago. Você pode usar sua conta normal do app; informe um cartão de teste do Mercado Pago.';
        }
        return 'O servidor precisa concluir a configuração segura da carteira antes de aceitar cartões.';
    }
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: BrandColors.background,
      appBar: AppBar(title: Text(_screenTitle), centerTitle: false),
      body: ScreenLayoutBody(
        screenKey: 'client_wallet',
        tokenProvider: () => context.read<AuthProvider>().token,
        renderScreenTitle: false,
        onLayoutLoaded: (layout) {
          final title = layout.screenTitle;
          if (mounted && title != null && title != _screenTitle) {
            setState(() => _screenTitle = title);
          }
        },
        actions: {
          'navigation.client.home': (_) async => context.go('/client/home'),
        },
        child: ListView(
          padding: const EdgeInsets.fromLTRB(20, 16, 20, 32),
          children: [
            const Text(
              'Cartões salvos pelo Mercado Pago',
              style: TextStyle(fontSize: 14, fontWeight: FontWeight.w900),
            ),
            const SizedBox(height: 12),
            if (_loading)
              const Center(child: CircularProgressIndicator())
            else if (_mercadoPagoCards.isEmpty)
              _PaymentMethodCard(
                icon: Icons.credit_card_rounded,
                title: 'Nenhum cartão Mercado Pago salvo',
                description: _mercadoPagoCardSavingEnabled
                    ? 'Cadastre um cartão para mantê-lo salvo na sua carteira Mercado Pago.'
                    : 'Nenhum cartão está disponível neste ambiente.',
              )
            else
              ..._mercadoPagoCards.map((card) {
                final cardId = card['id'] as String? ?? '';
                final brand = card['brand'] as String? ?? 'Cartão';
                final last4 = card['last4'] as String? ?? '••••';
                final expMonth = card['expMonth'];
                final expYear = card['expYear'];
                return Card(
                  margin: const EdgeInsets.only(bottom: 10),
                  child: ListTile(
                    leading: Icon(
                      Icons.credit_card_rounded,
                      color: BrandColors.primary,
                    ),
                    title: Text('$brand •••• $last4'),
                    subtitle: Text('Validade $expMonth/$expYear'),
                    trailing: IconButton(
                      tooltip: 'Remover cartão Mercado Pago',
                      onPressed: _busy
                          ? null
                          : () => _runCardAction(
                              () => context
                                  .read<ServiceProvider>()
                                  .removeMercadoPagoCard(cardId),
                            ),
                      icon: const Icon(Icons.delete_outline_rounded),
                    ),
                  ),
                );
              }),
            if (!kIsWeb && _mercadoPagoCardSavingEnabled) ...[
              CheckboxListTile(
                contentPadding: EdgeInsets.zero,
                value: _mercadoPagoConsent,
                onChanged: _busy
                    ? null
                    : (value) =>
                          setState(() => _mercadoPagoConsent = value ?? false),
                title: const Text('Salvar cartão para futuras corridas'),
                subtitle: const Text(
                  'Autorizo o salvamento do cartão tokenizado na carteira Mercado Pago. O número completo e o código de segurança não são armazenados pelo app.',
                ),
                controlAffinity: ListTileControlAffinity.leading,
              ),
              FilledButton.icon(
                onPressed: _busy || !_mercadoPagoConsent
                    ? null
                    : _addMercadoPagoCard,
                icon: const Icon(Icons.add_card_rounded),
                label: Text(
                  _busy ? 'Processando…' : 'Adicionar cartão Mercado Pago',
                ),
              ),
              const Padding(
                padding: EdgeInsets.only(top: 10),
                child: Text(
                  'O cartão ficará salvo na carteira Mercado Pago. Em sandbox, use um cartão de teste; o passageiro pode usar sua conta normal do app. A cobrança automática em corridas ainda não está habilitada.',
                  style: TextStyle(color: BrandColors.muted),
                ),
              ),
            ] else if (kIsWeb)
              const _PaymentMethodCard(
                icon: Icons.info_outline_rounded,
                title: 'Cadastro disponível no app móvel',
                description:
                    'Use o app Android ou iOS para tokenizar o cartão com o SDK do Mercado Pago.',
              )
            else ...[
              _PaymentMethodCard(
                icon: Icons.info_outline_rounded,
                title: 'Cadastro Mercado Pago ainda não habilitado',
                description: _mercadoPagoCardSavingMessage(),
              ),
              const SizedBox(height: 8),
              FilledButton.icon(
                onPressed: null,
                icon: const Icon(Icons.add_card_rounded),
                label: const Text('Adicionar cartão Mercado Pago'),
              ),
              const SizedBox(height: 8),
              OutlinedButton.icon(
                onPressed: _busy || _loading ? null : _reloadCards,
                icon: const Icon(Icons.refresh_rounded),
                label: Text(
                  _loading ? 'Atualizando…' : 'Atualizar configuração',
                ),
              ),
            ],
            if (_mercadoPagoDiagnosticLines.isNotEmpty) ...[
              const SizedBox(height: 12),
              Card(
                child: Padding(
                  padding: const EdgeInsets.all(12),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      const Text(
                        'Diagnóstico da última tentativa',
                        style: TextStyle(fontWeight: FontWeight.w800),
                      ),
                      const SizedBox(height: 8),
                      SelectableText(
                        _mercadoPagoDiagnosticLines.join('\n'),
                        style: const TextStyle(
                          fontFamily: 'monospace',
                          fontSize: 12,
                          height: 1.5,
                        ),
                      ),
                      const SizedBox(height: 6),
                      const Text(
                        'O diagnóstico não inclui os dados do cartão. A referência ajuda a localizar a tentativa nos logs do servidor.',
                        style: TextStyle(
                          color: BrandColors.muted,
                          fontSize: 12,
                        ),
                      ),
                    ],
                  ),
                ),
              ),
            ],
            const SizedBox(height: 24),
            const Text(
              'Cartões salvos pelo PagBank',
              style: TextStyle(fontSize: 14, fontWeight: FontWeight.w900),
            ),
            const SizedBox(height: 12),
            if (kIsWeb)
              const _PaymentMethodCard(
                icon: Icons.info_outline_rounded,
                title: 'Cadastro PagBank disponível no app móvel',
                description:
                    'Use Android ou iOS para criptografar o cartão pelo SDK oficial PagBank.',
              )
            else if (_pagBankCards.isEmpty)
              const _PaymentMethodCard(
                icon: Icons.credit_card_rounded,
                title: 'Nenhum cartão PagBank salvo',
                description:
                    'Os dados completos do cartão são criptografados no dispositivo; o app armazena somente o token seguro.',
              )
            else
              ..._pagBankCards.map((card) {
                final cardId = card['id'] as String? ?? '';
                final brand = card['brand'] as String? ?? 'Cartão';
                final last4 = card['last4'] as String? ?? '••••';
                final expMonth = card['expMonth'];
                final expYear = card['expYear'];
                return Card(
                  margin: const EdgeInsets.only(bottom: 10),
                  child: ListTile(
                    leading: Icon(
                      Icons.credit_card_rounded,
                      color: BrandColors.primary,
                    ),
                    title: Text('$brand •••• $last4'),
                    subtitle: Text('Validade $expMonth/$expYear'),
                    trailing: IconButton(
                      tooltip: 'Remover cartão PagBank',
                      onPressed: _busy
                          ? null
                          : () => _runCardAction(
                              () => context
                                  .read<ServiceProvider>()
                                  .removePagBankCard(cardId),
                            ),
                      icon: const Icon(Icons.delete_outline_rounded),
                    ),
                  ),
                );
              }),
            if (!kIsWeb) ...[
              CheckboxListTile(
                contentPadding: EdgeInsets.zero,
                value: _pagBankConsent,
                onChanged: _busy
                    ? null
                    : (value) =>
                          setState(() => _pagBankConsent = value ?? false),
                title: const Text(
                  'Salvar cartão para futuras corridas PagBank',
                ),
                subtitle: const Text(
                  'Autorizo a tokenização do cartão pelo PagBank. O número completo e o código de segurança não são armazenados pelo app.',
                ),
                controlAffinity: ListTileControlAffinity.leading,
              ),
              FilledButton.icon(
                onPressed: _busy || !_pagBankConsent ? null : _addPagBankCard,
                icon: const Icon(Icons.add_card_rounded),
                label: Text(
                  _busy ? 'Processando…' : 'Adicionar cartão PagBank',
                ),
              ),
            ],
            const SizedBox(height: 24),
            const Text(
              'Cartões Stripe (pagamentos legados)',
              style: TextStyle(fontSize: 14, fontWeight: FontWeight.w900),
            ),
            const SizedBox(height: 12),
            if (_loading)
              const Center(child: CircularProgressIndicator())
            else if (_cards.isEmpty)
              const _PaymentMethodCard(
                icon: Icons.credit_card_rounded,
                title: 'Nenhum cartão Stripe salvo',
                description:
                    'Cartões Stripe não são usados em novas corridas. O cartão salvo pode ser mantido para pagamentos legados.',
              )
            else
              ..._cards.map((card) {
                final cardId = card['id'] as String? ?? '';
                final brand = card['brand'] as String? ?? 'Cartão';
                final last4 = card['last4'] as String? ?? '••••';
                final expMonth = card['expMonth'];
                final expYear = card['expYear'];
                final isDefault = card['isDefault'] == true;
                return Card(
                  margin: const EdgeInsets.only(bottom: 10),
                  child: ListTile(
                    leading: Icon(
                      Icons.credit_card_rounded,
                      color: BrandColors.primary,
                    ),
                    title: Text('$brand •••• $last4'),
                    subtitle: Text(
                      isDefault
                          ? 'Padrão · validade $expMonth/$expYear'
                          : 'Validade $expMonth/$expYear',
                    ),
                    trailing: PopupMenuButton<String>(
                      enabled: !_busy,
                      onSelected: (action) => action == 'default'
                          ? _setDefault(cardId)
                          : _removeCard(cardId),
                      itemBuilder: (_) => [
                        if (!isDefault)
                          const PopupMenuItem(
                            value: 'default',
                            child: Text('Usar por padrão'),
                          ),
                        const PopupMenuItem(
                          value: 'remove',
                          child: Text('Remover'),
                        ),
                      ],
                    ),
                  ),
                );
              }),
            if (_cards.isNotEmpty)
              const Padding(
                padding: EdgeInsets.only(top: 8),
                child: Text(
                  'Não é possível cadastrar novos cartões Stripe aqui. Estes cartões ficam disponíveis somente para consultar ou remover meios usados em pagamentos legados.',
                  style: TextStyle(color: BrandColors.muted),
                ),
              ),
            if (_error != null) ...[
              const SizedBox(height: 10),
              Text(_error!, style: const TextStyle(color: Colors.red)),
            ],
            const SizedBox(height: 24),
            const Text(
              'Novas corridas usam o gateway de pagamento selecionado. Cartões Mercado Pago salvos ainda não são cobrados automaticamente.',
              style: TextStyle(color: BrandColors.muted),
            ),
          ],
        ),
      ),
    );
  }
}

class _PaymentMethodCard extends StatelessWidget {
  final IconData icon;
  final String title;
  final String description;

  const _PaymentMethodCard({
    required this.icon,
    required this.title,
    required this.description,
  });

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(16),
        border: Border.all(color: const Color(0xFFE8ECF4)),
      ),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          CircleAvatar(
            radius: 18,
            backgroundColor: BrandColors.primary.withValues(alpha: 0.12),
            child: Icon(icon, color: BrandColors.primary, size: 22),
          ),
          const SizedBox(width: 12),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  title,
                  style: const TextStyle(fontWeight: FontWeight.w800),
                ),
                const SizedBox(height: 4),
                Text(description, style: const TextStyle(height: 1.4)),
              ],
            ),
          ),
        ],
      ),
    );
  }
}
