import 'package:flutter/material.dart';
import 'package:http/http.dart' as http;
import 'package:provider/provider.dart';

import '../providers/auth_provider.dart';
import 'screen_layout_body.dart';
import 'screen_route_registry.dart';

class ScreenLayoutRouteShell extends StatelessWidget {
  const ScreenLayoutRouteShell({
    super.key,
    required this.path,
    required this.child,
    this.client,
  });

  final String path;
  final Widget child;
  final http.Client? client;

  @override
  Widget build(BuildContext context) {
    final route = screenRouteForPath(path);
    final screenKey = route?.screenKey;
    if (screenKey == null || route!.handledInScreen) return child;

    return ScreenLayoutBody(
      screenKey: screenKey,
      tokenProvider: () => context.read<AuthProvider>().token,
      client: client,
      applyPageGutter: false,
      expandNativeContent: true,
      renderScreenTitle: false,
      loadingWidget: child,
      useChildWhenUnconfigured: true,
      child: child,
    );
  }
}
