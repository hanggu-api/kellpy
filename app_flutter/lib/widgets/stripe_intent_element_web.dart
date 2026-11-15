import 'package:flutter/material.dart';
import 'package:flutter_stripe/flutter_stripe.dart';
import 'package:flutter_stripe_web/flutter_stripe_web.dart';

import '../theme/app_appearance.dart';

Future<bool> showStripeIntentElementDialog(
  BuildContext context, {
  required String publishableKey,
  required String clientSecret,
  required bool setupIntent,
}) async {
  final formKey = GlobalKey<_StripeIntentElementState>();
  return await showDialog<bool>(
        context: context,
        builder: (dialogContext) => Dialog(
          child: ConstrainedBox(
            constraints: BoxConstraints(
              maxWidth: 480,
              maxHeight: MediaQuery.sizeOf(dialogContext).height * 0.92,
            ),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                Padding(
                  padding: const EdgeInsets.fromLTRB(
                    AppAppearance.spacing24,
                    AppAppearance.spacing20,
                    AppAppearance.spacing24,
                    AppAppearance.spacing8,
                  ),
                  child: Align(
                    alignment: Alignment.centerLeft,
                    child: Text(
                      setupIntent
                          ? 'Adicionar cartão de teste'
                          : 'Confirmar cartão',
                      style: Theme.of(dialogContext).textTheme.headlineSmall,
                    ),
                  ),
                ),
                Padding(
                  padding: const EdgeInsets.fromLTRB(
                    AppAppearance.spacing16,
                    AppAppearance.spacing0,
                    AppAppearance.spacing16,
                    AppAppearance.spacing8,
                  ),
                  child: Row(
                    mainAxisAlignment: MainAxisAlignment.end,
                    children: [
                      TextButton(
                        onPressed: () => Navigator.of(dialogContext).pop(false),
                        child: const CancelActionLabel('Cancelar'),
                      ),
                      const SizedBox(width: AppAppearance.layoutSize8),
                      FilledButton(
                        style: AppAppearance.filledButtonStyle(
                          minimumSize: const Size(
                            AppAppearance.layoutSize132,
                            AppAppearance.layoutSize48,
                          ),
                        ),
                        onPressed: () => formKey.currentState?.confirm(),
                        child: Text(
                          setupIntent ? 'Salvar cartão' : 'Confirmar cartão',
                        ),
                      ),
                    ],
                  ),
                ),
                Flexible(
                  child: SingleChildScrollView(
                    padding: const EdgeInsets.fromLTRB(
                      AppAppearance.spacing24,
                      AppAppearance.spacing0,
                      AppAppearance.spacing24,
                      AppAppearance.spacing20,
                    ),
                    child: _StripeIntentElement(
                      key: formKey,
                      publishableKey: publishableKey,
                      clientSecret: clientSecret,
                      setupIntent: setupIntent,
                      onSuccess: () => Navigator.of(dialogContext).pop(true),
                    ),
                  ),
                ),
              ],
            ),
          ),
        ),
      ) ??
      false;
}

Widget buildStripeIntentElement({
  required String publishableKey,
  required String clientSecret,
  required bool setupIntent,
  required VoidCallback onSuccess,
}) {
  return _StripeIntentElement(
    publishableKey: publishableKey,
    clientSecret: clientSecret,
    setupIntent: setupIntent,
    onSuccess: onSuccess,
  );
}

class _StripeIntentElement extends StatefulWidget {
  final String publishableKey;
  final String clientSecret;
  final bool setupIntent;
  final VoidCallback onSuccess;

  const _StripeIntentElement({
    super.key,
    required this.publishableKey,
    required this.clientSecret,
    required this.setupIntent,
    required this.onSuccess,
  });

  @override
  State<_StripeIntentElement> createState() => _StripeIntentElementState();
}

class _StripeIntentElementState extends State<_StripeIntentElement> {
  bool _initializing = true;
  bool _stripeReady = false;
  bool _submitting = false;
  String? _error;

  @override
  void initState() {
    super.initState();
    _initializeStripe();
  }

  Future<void> _initializeStripe() async {
    try {
      Stripe.publishableKey = widget.publishableKey;
      await Stripe.instance.applySettings();
    } catch (error) {
      if (mounted) {
        setState(() {
          _initializing = false;
          _error = error.toString().replaceFirst('Exception: ', '');
        });
      }
      return;
    }
    if (mounted) {
      setState(() {
        _initializing = false;
        _stripeReady = true;
      });
    }
  }

  Future<void> confirm() async {
    if (_initializing || !_stripeReady || _submitting) return;
    setState(() {
      _submitting = true;
      _error = null;
    });
    try {
      if (widget.setupIntent) {
        await WebStripe.instance.confirmSetupElement(
          ConfirmSetupElementOptions(
            confirmParams: ConfirmSetupParams(return_url: Uri.base.toString()),
            redirect: SetupConfirmationRedirect.ifRequired,
          ),
        );
      } else {
        final paymentIntent = await WebStripe.instance.confirmPaymentElement(
          ConfirmPaymentElementOptions(
            confirmParams: ConfirmPaymentParams(
              return_url: Uri.base.toString(),
            ),
            redirect: PaymentConfirmationRedirect.ifRequired,
          ),
        );
        if (!const {
          PaymentIntentsStatus.RequiresCapture,
          PaymentIntentsStatus.Succeeded,
          PaymentIntentsStatus.Processing,
        }.contains(paymentIntent.status)) {
          throw Exception(
            'A Stripe não confirmou a autorização do cartão. Status: ${paymentIntent.status.name}.',
          );
        }
      }
      widget.onSuccess();
    } catch (error) {
      if (mounted) {
        setState(() {
          _submitting = false;
          _error = error.toString().replaceFirst('Exception: ', '');
        });
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    return Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        if (widget.publishableKey.startsWith('pk_test_')) ...[
          const Text(
            'Modo de teste: use 4242 4242 4242 4242, uma validade futura e qualquer CVC de 3 dígitos. Nenhuma cobrança real será feita.',
          ),
          const SizedBox(height: AppAppearance.layoutSize16),
        ],
        if (_initializing)
          const Center(child: CircularProgressIndicator())
        else if (_stripeReady)
          PaymentElement(
            clientSecret: widget.clientSecret,
            height: AppAppearance.layoutSize440,
            onCardChanged: (_) {},
          ),
        if (_error != null && _error!.isNotEmpty) ...[
          const SizedBox(height: AppAppearance.layoutSize12),
          Text(
            _error!,
            style: const TextStyle(color: AppAppearance.paletteRed),
          ),
        ],
        if (_submitting) ...[
          const SizedBox(height: AppAppearance.layoutSize12),
          const LinearProgressIndicator(),
          const SizedBox(height: AppAppearance.layoutSize6),
          const Text('Confirmando com a Stripe...'),
        ],
        const SizedBox(height: AppAppearance.layoutSize16),
      ],
    );
  }
}
