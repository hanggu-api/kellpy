import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:flowai/widgets/app_ui/app_page_content.dart';

void main() {
  testWidgets('keeps the page gutter at two physical pixels', (tester) async {
    for (final devicePixelRatio in [1.0, 2.0, 3.0]) {
      tester.view.devicePixelRatio = devicePixelRatio;
      await tester.pumpWidget(
        const MaterialApp(home: AppPageContent(child: Text('Page content'))),
      );

      final padding = tester.widget<Padding>(
        find
            .ancestor(
              of: find.text('Page content'),
              matching: find.byType(Padding),
            )
            .first,
      );
      final resolvedPadding = padding.padding.resolve(TextDirection.ltr);
      expect(resolvedPadding.left * devicePixelRatio, 2);
      expect(resolvedPadding.right * devicePixelRatio, 2);
    }
    tester.view.resetDevicePixelRatio();
  });
}
