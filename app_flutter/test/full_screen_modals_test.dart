import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:flowai/theme/app_appearance.dart';
import 'package:flowai/widgets/app_ui/app_dialog.dart';

void main() {
  const screenSize = Size(405, 868);

  testWidgets('alert dialogs are centered and fit their content', (
    tester,
  ) async {
    tester.view.physicalSize = screenSize;
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);

    await tester.pumpWidget(
      MaterialApp(
        theme: AppAppearance.buildTheme(),
        home: Scaffold(
          body: Builder(
            builder: (context) => Center(
              child: ElevatedButton(
                onPressed: () => showDialog<void>(
                  context: context,
                  builder: (_) => const AlertDialog(
                    title: Text('Confirmação'),
                    content: Text('Deseja continuar?'),
                  ),
                ),
                child: const Text('Abrir'),
              ),
            ),
          ),
        ),
      ),
    );
    await tester.tap(find.text('Abrir'));
    await tester.pumpAndSettle();

    final dialogSurface = find.descendant(
      of: find.byType(Dialog),
      matching: find.byType(Material),
    );
    expect(
      tester.getCenter(dialogSurface).dy,
      closeTo(screenSize.height / 2, 1),
    );
    expect(tester.getSize(dialogSurface).height, lessThan(screenSize.height));
  });

  testWidgets('short app dialog content is vertically centered', (
    tester,
  ) async {
    tester.view.physicalSize = screenSize;
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);

    await tester.pumpWidget(
      MaterialApp(
        theme: AppAppearance.buildTheme(),
        home: Scaffold(
          body: Builder(
            builder: (context) => Center(
              child: ElevatedButton(
                onPressed: () => showAppDialog<void>(
                  context: context,
                  title: const Text('Confirmação'),
                  content: const Text('Deseja continuar?'),
                ),
                child: const Text('Abrir'),
              ),
            ),
          ),
        ),
      ),
    );
    await tester.tap(find.text('Abrir'));
    await tester.pumpAndSettle();

    expect(
      tester.getCenter(find.byKey(const ValueKey('app-dialog-content'))).dy,
      closeTo(screenSize.height / 2, 1),
    );
  });

  testWidgets('long app dialog content is constrained and can scroll', (
    tester,
  ) async {
    tester.view.physicalSize = screenSize;
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);

    await tester.pumpWidget(
      MaterialApp(
        theme: AppAppearance.buildTheme(),
        home: Scaffold(
          body: Builder(
            builder: (context) => Center(
              child: ElevatedButton(
                onPressed: () => showAppDialog<void>(
                  context: context,
                  title: const Text('Formulário'),
                  content: const SizedBox(height: 1000),
                ),
                child: const Text('Abrir'),
              ),
            ),
          ),
        ),
      ),
    );
    await tester.tap(find.text('Abrir'));
    await tester.pumpAndSettle();

    expect(
      tester
          .getCenter(
            find.descendant(
              of: find.byType(Dialog),
              matching: find.byType(Material),
            ),
          )
          .dy,
      closeTo(screenSize.height / 2, 1),
    );
    expect(
      tester
          .getSize(
            find.descendant(
              of: find.byType(Dialog),
              matching: find.byType(Material),
            ),
          )
          .height,
      lessThan(screenSize.height),
    );
    expect(find.byType(SingleChildScrollView), findsOneWidget);
  });

  testWidgets(
    'modal bottom sheets fill the app content area and close on back',
    (tester) async {
      tester.view.physicalSize = screenSize;
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);

      late Future<String?> result;
      await tester.pumpWidget(
        MaterialApp(
          theme: AppAppearance.buildTheme(),
          home: Scaffold(
            body: Builder(
              builder: (context) => Center(
                child: ElevatedButton(
                  onPressed: () {
                    result = showAppBottomSheet<String>(
                      context: context,
                      title: 'Modal de teste',
                      child: const ColoredBox(
                        key: ValueKey('full-screen-modal-surface'),
                        color: Colors.white,
                      ),
                    );
                  },
                  child: const Text('Abrir'),
                ),
              ),
            ),
          ),
        ),
      );
      await tester.tap(find.text('Abrir'));
      await tester.pumpAndSettle();

      expect(tester.getSize(find.byType(AppBottomSheet)), screenSize);

      await tester.binding.handlePopRoute();
      await tester.pumpAndSettle();

      expect(
        find.byKey(const ValueKey('full-screen-modal-surface')),
        findsNothing,
      );
      expect(await result, isNull);
    },
  );
}
