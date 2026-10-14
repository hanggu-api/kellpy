import 'package:flutter/foundation.dart' show kIsWeb;
import 'package:flutter/material.dart';

import 'stripe_intent_element_stub.dart'
    if (dart.library.js_interop) 'stripe_intent_element_web.dart'
    as platform;

Widget buildStripeIntentElement({
  required String publishableKey,
  required String clientSecret,
  required bool setupIntent,
  required VoidCallback onSuccess,
}) {
  return platform.buildStripeIntentElement(
    publishableKey: publishableKey,
    clientSecret: clientSecret,
    setupIntent: setupIntent,
    onSuccess: onSuccess,
  );
}

Future<bool> showStripeIntentElementDialog(
  BuildContext context, {
  required String publishableKey,
  required String clientSecret,
  required bool setupIntent,
}) async {
  if (!kIsWeb) {
    throw UnsupportedError('O formulário Stripe web só pode ser usado na Web.');
  }
  if (!publishableKey.startsWith('pk_test_')) {
    throw StateError(
      'O cartão de demonstração exige a API Stripe sandbox (chave pk_test_).',
    );
  }
  return platform.showStripeIntentElementDialog(
    context,
    publishableKey: publishableKey,
    clientSecret: clientSecret,
    setupIntent: setupIntent,
  );
}
