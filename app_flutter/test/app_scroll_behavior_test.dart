import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:flowai/theme/app_scroll_behavior.dart';

void main() {
  testWidgets('keeps native physics for Android and iOS', (tester) async {
    Future<ScrollPhysics?> physicsFor(TargetPlatform platform) async {
      ScrollPhysics? physics;
      await tester.pumpWidget(
        MaterialApp(
          scrollBehavior: const AppScrollBehavior(),
          home: Theme(
            data: ThemeData(platform: platform),
            child: Builder(
              builder: (context) {
                final behavior = ScrollConfiguration.of(context);
                physics = behavior.getScrollPhysics(context);
                return const SizedBox.shrink();
              },
            ),
          ),
        ),
      );
      return physics;
    }

    expect(
      await physicsFor(TargetPlatform.android),
      isA<ClampingScrollPhysics>(),
    );
    expect(await physicsFor(TargetPlatform.iOS), isA<BouncingScrollPhysics>());
  });
}
