import 'package:flutter/material.dart';
import 'package:go_router/go_router.dart';
import 'package:provider/provider.dart';

import '../../providers/auth_provider.dart';
import '../../providers/service_provider.dart';
import '../../theme/brand_theme.dart';
import '../../widgets/screen_layout_body.dart';

class WalletScreen extends StatefulWidget {
  const WalletScreen({super.key});

  @override
  State<WalletScreen> createState() => _WalletScreenState();
}

class _WalletScreenState extends State<WalletScreen> {
  late Future<List<Map<String, dynamic>>> _cards;
  String _screenTitle = 'Carteira';
  bool _cardActionBusy = false;

  @override
  void initState() {
    super.initState();
    _cards = context.read<ServiceProvider>().getSavedPaymentCards();
  }

  Future<void> _manageSavedCard() async {
    if (_cardActionBusy) return;
    setState(() => _cardActionBusy = true);
    final services = context.read<ServiceProvider>();
    try {
      final cards = await services.getSavedPaymentCards();
      if (!mounted) return;

      if (cards.isNotEmpty) {
        final summary = cards.length == 1
            ? '${cards.first['brand'] ?? 'Cartão'} •••• ${cards.first['last4'] ?? ''}'
            : '${cards.length} cartões salvos';
        final confirmed = await showDialog<bool>(
          context: context,
          builder: (context) => AlertDialog(
            title: const Text('Trocar cartão salvo?'),
            content: Text(
              'O cartão $summary será removido antes de cadastrar o novo. Se você cancelar o novo cadastro, poderá adicionar um cartão depois.',
            ),
            actions: [
              TextButton(
                onPressed: () => Navigator.of(context).pop(false),
                child: const Text('Cancelar'),
              ),
              FilledButton(
                onPressed: () => Navigator.of(context).pop(true),
                child: const Text('Remover e continuar'),
              ),
            ],
          ),
        );
        if (confirmed != true || !mounted) return;

        for (final card in cards) {
          final cardId = card['id'];
          if (cardId == null || cardId.toString().isEmpty) {
            throw Exception('Não foi possível identificar o cartão salvo');
          }
          await services.deleteSavedPaymentCard(cardId.toString());
        }
      }

      if (!mounted) return;
      await context.push<Map<String, dynamic>>('/client/card-registration');
      if (!mounted) return;
      setState(() => _cards = services.getSavedPaymentCards());
    } catch (error) {
      if (!mounted) return;
      setState(() => _cards = services.getSavedPaymentCards());
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(error.toString().replaceFirst('Exception: ', '')),
        ),
      );
    } finally {
      if (mounted) setState(() => _cardActionBusy = false);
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
          'wallet.card.add': (_) => _manageSavedCard(),
          'navigation.client.home': (_) async => context.go('/client/home'),
        },
        child: ListView(
          padding: const EdgeInsets.fromLTRB(20, 16, 20, 32),
          children: [
            _SectionTitle('Meios de pagamento'),
            const SizedBox(height: 10),
            FutureBuilder<List<Map<String, dynamic>>>(
              future: _cards,
              builder: (context, snapshot) {
                if (snapshot.connectionState == ConnectionState.waiting) {
                  return const Padding(
                    padding: EdgeInsets.symmetric(vertical: 18),
                    child: Center(child: CircularProgressIndicator()),
                  );
                }
                if (snapshot.hasError) {
                  return TextButton.icon(
                    onPressed: () => setState(() {
                      _cards = context
                          .read<ServiceProvider>()
                          .getSavedPaymentCards();
                    }),
                    icon: const Icon(Icons.refresh),
                    label: const Text(
                      'Não foi possível carregar cartões. Tentar novamente',
                    ),
                  );
                }
                final cards = snapshot.data ?? const [];
                if (cards.isEmpty) {
                  return const Padding(
                    padding: EdgeInsets.symmetric(vertical: 12),
                    child: Text('Nenhum cartão cadastrado.'),
                  );
                }
                return Column(
                  children: [
                    for (var index = 0; index < cards.length; index++) ...[
                      if (index > 0) const SizedBox(height: 10),
                      _PaymentMethodCard(
                        icon: Icons.credit_card_rounded,
                        brand: cards[index]['brand'] as String? ?? 'Cartão',
                        last4: cards[index]['last4'] as String? ?? '',
                      ),
                    ],
                  ],
                );
              },
            ),
            const SizedBox(height: 10),
            FutureBuilder<List<Map<String, dynamic>>>(
              future: _cards,
              builder: (context, snapshot) {
                final hasSavedCard = snapshot.data?.isNotEmpty ?? false;
                final isReady =
                    snapshot.connectionState == ConnectionState.done &&
                    !snapshot.hasError;
                return OutlinedButton.icon(
                  onPressed: isReady && !_cardActionBusy
                      ? _manageSavedCard
                      : null,
                  icon: _cardActionBusy
                      ? const SizedBox.square(
                          dimension: 18,
                          child: CircularProgressIndicator(strokeWidth: 2),
                        )
                      : Icon(
                          hasSavedCard
                              ? Icons.swap_horiz_rounded
                              : Icons.add_rounded,
                        ),
                  label: Text(
                    _cardActionBusy
                        ? 'Aguarde...'
                        : hasSavedCard
                        ? 'Trocar cartão'
                        : 'Cadastrar cartão',
                  ),
                  style: OutlinedButton.styleFrom(
                    minimumSize: const Size.fromHeight(50),
                    shape: RoundedRectangleBorder(
                      borderRadius: BorderRadius.circular(
                        BrandColors.radiusButton,
                      ),
                    ),
                  ),
                );
              },
            ),
            const SizedBox(height: 24),
            const Text(
              'Saldo digital e histórico de transações não estão disponíveis.',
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
  final String brand;
  final String last4;

  const _PaymentMethodCard({
    required this.icon,
    required this.brand,
    required this.last4,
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
        children: [
          CircleAvatar(
            radius: 18,
            backgroundColor: BrandColors.primary.withValues(alpha: 0.12),
            child: Icon(icon, color: BrandColors.primary, size: 24),
          ),
          const SizedBox(width: 12),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  '$brand •••• $last4',
                  style: const TextStyle(
                    fontSize: 14,
                    fontWeight: FontWeight.w800,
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

class _SectionTitle extends StatelessWidget {
  final String title;
  const _SectionTitle(this.title);

  @override
  Widget build(BuildContext context) {
    return Text(
      title,
      style: const TextStyle(
        fontSize: 14,
        fontWeight: FontWeight.w900,
        color: BrandColors.ink,
      ),
    );
  }
}
