import 'package:flutter/material.dart';

Future<bool> showStripeIntentElementDialog(
  BuildContext context, {
  required String publishableKey,
  required String clientSecret,
  required bool setupIntent,
}) async {
  throw UnsupportedError(
    'O formulário seguro da Stripe só está disponível na Web.',
  );
}

Widget buildStripeIntentElement({
  required String publishableKey,
  required String clientSecret,
  required bool setupIntent,
  required VoidCallback onSuccess,
}) {
  return const Text('O formulário seguro da Stripe só está disponível na Web.');
}
