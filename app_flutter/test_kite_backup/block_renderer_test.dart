import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:flowai/models/home_layout.dart';
import 'package:flowai/widgets/block_renderer.dart';

HomeLayout layoutOf(List<LayoutBlock> blocks) => HomeLayout(
  key: 'test',
  title: 'teste',
  version: 1,
  source: 'db',
  blocks: blocks,
);

LayoutBlock block(
  String type,
  Map<String, dynamic> props, {
  Map<String, dynamic> visible = const {},
}) => LayoutBlock(
  id: type,
  type: type,
  order: 0,
  props: props,
  visibleWhen: visible,
);

void main() {
  Widget host(HomeLayout layout) => MaterialApp(
    home: Scaffold(
      body: BlockRenderer(
        layout: layout,
        builders: {
          'text_block': (context, b) => LayoutBlocks.text(context, b),
          'spacer': (context, b) => LayoutBlocks.spacer(b),
          'divider': (context, b) => LayoutBlocks.divider(context, b),
          'banner': (context, b) => LayoutBlocks.banner(context, b),
          'list_row': (context, b) => LayoutBlocks.listRow(context, b),
          'section': LayoutBlocks.section,
          'card': LayoutBlocks.card,
          'key_value': LayoutBlocks.keyValue,
          'status_badge': LayoutBlocks.statusBadge,
          'field': (context, b) => TextFormField(
            maxLength: (b.props['maxLength'] as num?)?.toInt(),
            maxLines: (b.props['maxLines'] as num?)?.toInt(),
            keyboardType: LayoutBlocks.keyboardOf(b),
            textCapitalization: LayoutBlocks.capitalizationOf(b),
            decoration: InputDecoration(labelText: b.textOr('', 'label')),
          ),
        },
      ),
    ),
  );

  testWidgets('desenha apenas os blocos com construtor conhecido', (
    tester,
  ) async {
    await tester.pumpWidget(
      host(
        layoutOf([
          block('text_block', {'text': 'ola'}),
          block('tipo_que_o_app_nao_conhece', {'text': 'ignorado'}),
        ]),
      ),
    );

    expect(find.text('ola'), findsOneWidget);
    expect(find.text('ignorado'), findsNothing);
  });

  testWidgets('respeita visibleWhen.requiresDestination', (tester) async {
    await tester.pumpWidget(
      host(
        layoutOf([
          block(
            'text_block',
            {'text': 'so com destino'},
            visible: {'requiresDestination': true},
          ),
        ]),
      ),
    );
    expect(find.text('so com destino'), findsNothing);
  });

  test('oculta a descoberta quando há um destino escolhido', () {
    final discovery = block(
      'client_discovery',
      const {},
      visible: const {'requiresNoDestination': true},
    );

    expect(
      discovery.isVisible(hasDestination: true, isAvailable: true),
      isFalse,
    );
    expect(
      discovery.isVisible(hasDestination: false, isAvailable: true),
      isTrue,
    );
  });

  testWidgets('aplica texto e estilo vindos do servidor', (tester) async {
    await tester.pumpWidget(
      host(
        layoutOf([
          block('text_block', {'text': 'Configuravel', 'style': 'headline'}),
        ]),
      ),
    );
    expect(find.text('Configuravel'), findsOneWidget);
  });

  testWidgets('renderiza o banner configurado pelo servidor', (tester) async {
    await tester.pumpWidget(
      host(
        layoutOf([
          LayoutBlock(
            id: 'notice',
            type: 'banner',
            order: 0,
            title: 'Aviso',
            props: {'text': 'Atualização de serviço'},
            visibleWhen: const {},
          ),
        ]),
      ),
    );

    expect(find.text('Aviso'), findsOneWidget);
    expect(find.text('Atualização de serviço'), findsOneWidget);
  });

  testWidgets('renderiza componentes declarativos de tela', (tester) async {
    await tester.pumpWidget(
      host(
        layoutOf([
          block('section', {'subtitle': 'Subtítulo'}, visible: const {}),
          LayoutBlock(
            id: 'card',
            type: 'card',
            order: 1,
            title: 'Aviso',
            props: {'text': 'Mensagem configurada'},
            visibleWhen: const {},
          ),
          LayoutBlock(
            id: 'details',
            type: 'key_value',
            order: 2,
            title: 'Viagens',
            props: {'value': '12'},
            visibleWhen: const {},
          ),
          block('status_badge', {'text': 'Disponível'}),
        ]),
      ),
    );

    expect(find.text('Subtítulo'), findsOneWidget);
    expect(find.text('Mensagem configurada'), findsOneWidget);
    expect(find.text('12'), findsOneWidget);
    expect(find.text('Disponível'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets(
    'list_row mantém o ink dentro de Material sobre superfícies decoradas',
    (tester) async {
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: DecoratedBox(
              decoration: const BoxDecoration(color: Colors.white),
              child: BlockRenderer(
                layout: layoutOf([
                  LayoutBlock(
                    id: 'profile',
                    type: 'list_row',
                    order: 0,
                    title: 'Perfil',
                    props: const {},
                    visibleWhen: const {},
                  ),
                ]),
                builders: {'list_row': LayoutBlocks.listRow},
              ),
            ),
          ),
        ),
      );

      expect(tester.takeException(), isNull);
      expect(find.text('Perfil'), findsOneWidget);
    },
  );

  testWidgets('spacer respeita size e limita o tamanho', (tester) async {
    await tester.pumpWidget(
      host(
        layoutOf([
          block('spacer', {'size': 40}),
        ]),
      ),
    );
    final sized = tester.widget<SizedBox>(find.byType(SizedBox).first);
    expect(sized.height, 40);

    await tester.pumpWidget(
      host(
        layoutOf([
          block('spacer', {'size': 99999}),
        ]),
      ),
    );
    final capped = tester.widget<SizedBox>(find.byType(SizedBox).first);
    expect(capped.height, 200);
  });

  testWidgets('field usa teclado, caixa e limite do servidor', (tester) async {
    await tester.pumpWidget(
      host(
        layoutOf([
          block('field', {
            'label': 'Placa',
            'keyboard': 'plate',
            'uppercase': true,
            'maxLength': 10,
          }),
        ]),
      ),
    );
    final field = tester.widget<TextField>(find.byType(TextField));
    expect(field.maxLength, 10);
    expect(field.textCapitalization, TextCapitalization.characters);
  });

  test(
    'bloco ausente desativa em layout de banco e mantém fallback offline',
    () {
      final databaseLayout = layoutOf([]);
      final offlineLayout = HomeLayout(
        key: 'provider_home',
        title: 'Home',
        version: 0,
        source: 'default',
        blocks: const [],
      );

      expect(
        databaseLayout.isBlockVisible(
          'offer_modal',
          hasDestination: true,
          isAvailable: true,
        ),
        isFalse,
      );
      expect(
        offlineLayout.isBlockVisible(
          'offer_modal',
          hasDestination: true,
          isAvailable: true,
        ),
        isTrue,
      );
    },
  );
}
