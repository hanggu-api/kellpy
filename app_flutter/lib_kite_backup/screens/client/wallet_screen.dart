import 'package:flutter/material.dart';
import 'package:flutter/foundation.dart' show kIsWeb;
import 'package:flutter_stripe/flutter_stripe.dart' hide Card;
import 'package:go_router/go_router.dart';
import 'package:provider/provider.dart';
import '../../providers/auth_provider.dart';
import '../../providers/service_provider.dart';
import '../../theme/brand_theme.dart';
import '../../theme/app_appearance.dart';
import '../../widgets/app_ui/app_dialog.dart';
import '../../widgets/screen_layout_body.dart';
import '../../widgets/skeleton.dart';
import '../../widgets/stripe_intent_element.dart';

class WalletScreen extends StatefulWidget {
  const WalletScreen({super.key});

  @override
  State<WalletScreen> createState() => _WalletScreenState();
}

class _WalletScreenState extends State<WalletScreen> {
  String _screenTitle = 'Carteira';
  List<Map<String, dynamic>> _cards = const [];
  bool _loading = true;
  bool _busy = false;
  bool _testMode = false;
  String? _error;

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
      final provider = context.read<ServiceProvider>();
      final cards = await provider.getSavedCards();
      if (mounted) {
        setState(() => _cards = cards);
      }
      try {
        final config = await provider.getStripePaymentConfig();
        if (mounted) setState(() => _testMode = config['mode'] == 'test');
      } catch (error) {
        if (mounted) setState(() => _error = _message(error));
      }
    } catch (error) {
      if (mounted) setState(() => _error = _message(error));
    } finally {
      if (mounted) setState(() => _loading = false);
    }
  }

  Future<void> _setDefault(String cardId) async {
    await _runCardAction(
      () => context.read<ServiceProvider>().setDefaultStripeCard(cardId),
    );
  }

  Future<void> _removeCard(String cardId) async {
    final confirmed = await showAppFullscreenModal<bool>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        title: const Text('Remover cartão?'),
        content: const Text(
          'O cartão será removido da sua carteira. Essa ação não pode ser desfeita.',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(dialogContext, false),
            child: const CancelActionLabel('Cancelar'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(dialogContext, true),
            child: const Text('Remover'),
          ),
        ],
      ),
    );
    if (confirmed != true || !mounted) return;
    await _runCardAction(
      () => context.read<ServiceProvider>().removeStripeCard(cardId),
    );
  }

  Future<void> _addCard() async {
    if (_busy) return;
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      final provider = context.read<ServiceProvider>();
      final clientSecret = await provider.createStripeSetupIntent();
      if (!mounted) return;
      var saved = true;
      if (kIsWeb) {
        final publishableKey = await provider.getStripePublishableKey();
        if (!mounted) return;
        saved = await showStripeIntentElementDialog(
          context,
          publishableKey: publishableKey,
          clientSecret: clientSecret,
          setupIntent: true,
        );
      } else {
        await provider.presentStripeSetupSheet(clientSecret);
      }
      if (!saved || !mounted) return;
      await _reloadCards();
      if (mounted && _error == null) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(content: Text('Cartão salvo com segurança.')),
        );
      }
    } on StripeException catch (error) {
      if (error.error.code != FailureCode.Canceled && mounted) {
        setState(
          () => _error =
              error.error.localizedMessage ??
              error.error.message ??
              'Não foi possível salvar o cartão',
        );
      }
    } catch (error) {
      if (mounted) setState(() => _error = _message(error));
    } finally {
      if (mounted) setState(() => _busy = false);
    }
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

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: BrandColors.background,
      appBar: AppBar(title: Text(_screenTitle), centerTitle: false),
      body: ScreenLayoutBody(
        screenKey: 'client_wallet',
        tokenProvider: () => context.read<AuthProvider>().token,
        loadingWidget: const ClientScreenSkeleton(itemCount: 2),
        bindings: {
          'wallet.cards.count': _cards.length,
          'wallet.cards.hasSavedCard': _cards.isNotEmpty,
        },
        renderScreenTitle: false,
        onLayoutLoaded: (layout) {
          final title = layout.screenTitle;
          if (mounted && title != null && title != _screenTitle) {
            setState(() => _screenTitle = title);
          }
        },
        actions: {
          'wallet.card.add': (_) => _addCard(),
          'navigation.client.home': (_) async => context.go('/client/home'),
        },
        child: ListView(
          padding: EdgeInsets.fromLTRB(
            AppAppearance.pageGutter(context),
            AppAppearance.spacing16,
            AppAppearance.pageGutter(context),
            AppAppearance.spacing32,
          ),
          children: [
            const SizedBox(height: AppAppearance.layoutSize24),
            const Text(
              'Formas de pagamento',
              style: TextStyle(
                fontSize: AppAppearance.fontSizeBody,
                fontWeight: AppAppearance.fontWeightBlack,
              ),
            ),
            const SizedBox(height: AppAppearance.layoutSize12),
            if (_testMode) ...[
              const Card(
                child: Padding(
                  padding: EdgeInsets.all(AppAppearance.spacing14),
                  child: Text(
                    'Ambiente de teste Stripe: use 4242 4242 4242 4242, uma validade futura e qualquer CVC de 3 dígitos. Nenhuma cobrança real será feita.',
                  ),
                ),
              ),
              const SizedBox(height: AppAppearance.layoutSize12),
            ],
            SizedBox(
              height: AppAppearance.layoutSize52,
              child: FilledButton.icon(
                onPressed: _busy ? null : _addCard,
                icon: _busy
                    ? const SizedBox(
                        width: AppAppearance.layoutSize20,
                        height: AppAppearance.layoutSize20,
                        child: CircularProgressIndicator(
                          strokeWidth: AppAppearance.layoutSize2,
                        ),
                      )
                    : const Icon(Icons.add_card_rounded),
                label: Text(_busy ? 'Processando cartão' : 'Adicionar cartão'),
              ),
            ),
            const SizedBox(height: AppAppearance.layoutSize16),
            if (_loading)
              const ClientListCardSkeletonList(itemCount: 2)
            else if (_cards.isEmpty)
              const _PaymentMethodCard(
                icon: Icons.credit_card_rounded,
                title: 'Nenhum cartão Stripe salvo',
                description:
                    'Adicione um cartão para deixá-lo pronto para as próximas etapas de pagamento de corridas.',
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
                  margin: const EdgeInsets.only(
                    bottom: AppAppearance.spacing10,
                  ),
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
            if (_error != null) ...[
              const SizedBox(height: AppAppearance.layoutSize10),
              Text(
                _error!,
                style: const TextStyle(color: AppAppearance.paletteRed),
              ),
            ],
            const SizedBox(height: AppAppearance.layoutSize24),
            const _PaymentMethodCard(
              icon: Icons.lock_outline_rounded,
              title: 'Pagamento seguro',
              description:
                  'Os dados do cartão são enviados diretamente ao Stripe. O app não recebe nem armazena o número ou o código de segurança.',
            ),
            const SizedBox(height: AppAppearance.layoutSize12),
            const Text(
              'A autorização para cobranças automáticas é opcional e pode ser alterada no Perfil. Sem essa autorização, cada pagamento deverá ser confirmado por você.',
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
      padding: const EdgeInsets.all(AppAppearance.spacing16),
      decoration: BoxDecoration(
        color: AppAppearance.surface,
        borderRadius: BorderRadius.circular(AppAppearance.radiusCardSmall),
        border: Border.all(color: AppAppearance.borderSoft),
      ),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          SizedBox(
            width: 36,
            height: 36,
            child: Icon(
              icon,
              color: BrandColors.primary,
              size: AppAppearance.layoutSize22,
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
                    fontWeight: AppAppearance.fontWeightExtraBold,
                  ),
                ),
                const SizedBox(height: AppAppearance.layoutSize4),
                Text(
                  description,
                  style: const TextStyle(height: AppAppearance.layoutSize1_4),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}
