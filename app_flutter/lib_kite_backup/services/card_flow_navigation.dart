import 'package:flutter/widgets.dart';
import 'package:go_router/go_router.dart';

Future<bool> openCardRegistrationForRide(BuildContext context) async =>
    await context.push<bool>('/client/mercadopago-card', extra: true) ?? false;

bool completeCardFlowRoute({
  required BuildContext context,
  required Object? result,
  required String fallbackRoute,
}) {
  final router = GoRouter.of(context);
  if (router.canPop()) {
    router.pop(result);
    return true;
  }

  router.go(fallbackRoute);
  return false;
}
