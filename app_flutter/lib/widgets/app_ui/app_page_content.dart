import 'package:flutter/material.dart';

import '../../theme/app_appearance.dart';

class AppPageContent extends StatelessWidget {
  const AppPageContent({super.key, required this.child});

  final Widget child;

  @override
  Widget build(BuildContext context) {
    final gutter = AppAppearance.pageGutter(context);
    return Padding(
      padding: EdgeInsets.symmetric(horizontal: gutter),
      child: child,
    );
  }
}
