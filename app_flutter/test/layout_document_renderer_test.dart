import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:flowai/models/home_layout.dart';
import 'package:flowai/widgets/layout_document_renderer.dart';

void main() {
  testWidgets('renders JSON containers, spacing, text and native slots', (
    tester,
  ) async {
    final document = LayoutDocumentNode.fromJson({
      'type': 'stack',
      'props': {'fit': 'expand'},
      'children': [
        {
          'type': 'positioned',
          'props': {'fill': true},
          'children': [
            {
              'type': 'scroll_view',
              'children': [
                {
                  'type': 'column',
                  'props': {'spacing': 8},
                  'children': [
                    {
                      'type': 'container',
                      'props': {'padding': 12, 'backgroundColor': '#FFFFFF'},
                      'children': [
                        {
                          'type': 'text',
                          'props': {
                            'text': 'Home definida no D1',
                            'fontWeight': 700,
                          },
                        },
                      ],
                    },
                    {
                      'type': 'native_slot',
                      'props': {'name': 'map'},
                    },
                  ],
                },
              ],
            },
          ],
        },
        {
          'type': 'positioned',
          'props': {'top': 12, 'right': 16},
          'children': [
            {
              'type': 'native_slot',
              'props': {'name': 'notifications'},
            },
          ],
        },
      ],
    });

    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: LayoutDocumentRenderer(
            document: document,
            nativeSlots: {
              'map': (_, _) => const Text('Mapa nativo'),
              'notifications': (_, _) => const Text('Notificações'),
            },
          ),
        ),
      ),
    );

    expect(find.text('Home definida no D1'), findsOneWidget);
    expect(find.text('Mapa nativo'), findsOneWidget);
    expect(find.text('Notificações'), findsOneWidget);
    expect(find.byType(Container), findsWidgets);
    expect(tester.takeException(), isNull);
  });

  testWidgets('omits nodes hidden by the current Home state', (tester) async {
    final document = LayoutDocumentNode.fromJson({
      'type': 'column',
      'children': [
        {
          'type': 'native_slot',
          'props': {'name': 'destination_search'},
          'visibleWhen': {'destinationSearchOpen': true},
        },
        {
          'type': 'text',
          'props': {'text': 'Painel de viagem'},
          'visibleWhen': {'destinationSearchOpen': false},
        },
      ],
    });

    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: LayoutDocumentRenderer(
            document: document,
            states: const {'destinationSearchOpen': true},
            nativeSlots: {
              'destination_search': (_, _) => const Text('Buscar destino'),
            },
          ),
        ),
      ),
    );

    expect(find.text('Buscar destino'), findsOneWidget);
    expect(find.text('Painel de viagem'), findsNothing);
  });

  test('rejects unknown node types and unregistered native slots', () {
    expect(
      () => LayoutDocumentNode.fromJson({'type': 'remote_script'}),
      throwsFormatException,
    );
    expect(
      () => LayoutDocumentNode.fromJson({
        'type': 'native_slot',
        'props': {'name': 'unregistered'},
      }),
      throwsFormatException,
    );
  });

  testWidgets('uses the supplied controller for vertical document scrolling', (
    tester,
  ) async {
    final controller = ScrollController();
    addTearDown(controller.dispose);
    final document = LayoutDocumentNode.fromJson({
      'type': 'scroll_view',
      'children': [
        {
          'type': 'column',
          'children': [
            {
              'type': 'container',
              'props': {'height': 1200},
            },
          ],
        },
      ],
    });

    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: LayoutDocumentRenderer(
            document: document,
            nativeSlots: const {},
            scrollController: controller,
          ),
        ),
      ),
    );

    expect(
      tester
          .widget<SingleChildScrollView>(find.byType(SingleChildScrollView))
          .controller,
      same(controller),
    );
    expect(controller.hasClients, isTrue);
    expect(tester.takeException(), isNull);
  });
}
