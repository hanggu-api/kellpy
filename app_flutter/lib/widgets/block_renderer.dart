import 'package:flutter/material.dart';

import '../models/home_layout.dart';

/// Monta um bloco. Recebe o contexto e a definição vinda do banco.
typedef BlockBuilder = Widget Function(BuildContext context, LayoutBlock block);

/// Desenha uma tela a partir dos blocos vindos do banco.
///
/// A tela informa como montar cada tipo de bloco: os valores (controladores,
/// callbacks) continuam no código — só a *apresentação* vem do servidor. Isso
/// evita um "app dentro do app", onde qualquer campo novo exigiria build.
class BlockRenderer extends StatelessWidget {
  const BlockRenderer({
    super.key,
    required this.layout,
    required this.builders,
    this.hasDestination = false,
    this.isAvailable = false,
  });

  final HomeLayout layout;
  final Map<String, BlockBuilder> builders;
  final bool hasDestination;
  final bool isAvailable;

  @override
  Widget build(BuildContext context) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        for (final block in layout.blocks)
          if (block.isVisible(
            hasDestination: hasDestination,
            isAvailable: isAvailable,
          ))
            _slot(context, block),
      ],
    );
  }

  Widget _slot(BuildContext context, LayoutBlock block) {
    final builder = builders[block.type];
    // Tipo desconhecido é ignorado em silencio: o app pode ser mais antigo que
    // o painel, e um bloco novo nunca pode derrubar a tela.
    if (builder == null) return const SizedBox.shrink();
    return builder(context, block);
  }
}

/// Widgets reutilizáveis dos blocos genéricos. Cada um é 100% configurável por
/// `props` — o código não carrega nenhum texto, cor ou tamanho.
class LayoutBlocks {
  const LayoutBlocks._();

  /// Linha informativa estática para layouts genéricos de perfil.
  static Widget listRow(BuildContext context, LayoutBlock block) {
    final icon = switch (block.props['icon']) {
      'person' => Icons.person_outline,
      'vehicle' => Icons.directions_car_outlined,
      'location' => Icons.location_on_outlined,
      'info' => Icons.info_outline,
      _ => Icons.chevron_right,
    };
    final subtitle = block.props['subtitle'];
    return Material(
      color: Colors.transparent,
      child: ListTile(
        contentPadding: EdgeInsets.zero,
        leading: Icon(icon),
        title: Text(block.title ?? block.textOr('', 'text')),
        subtitle: subtitle is String && subtitle.isNotEmpty
            ? Text(subtitle)
            : null,
        trailing: block.props['showChevron'] == false
            ? null
            : const Icon(Icons.chevron_right),
      ),
    );
  }

  /// Banner informativo configurado no painel.
  static Widget banner(BuildContext context, LayoutBlock block) {
    final theme = Theme.of(context);
    final background = block.colorOr(
      theme.colorScheme.primaryContainer,
      'backgroundColor',
    );
    final foreground = block.colorOr(
      theme.colorScheme.onPrimaryContainer,
      'textColor',
    );
    final message = block.textOr('', 'text');
    return Container(
      width: double.infinity,
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(
        color: background,
        borderRadius: BorderRadius.circular(10),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          if (block.title?.isNotEmpty == true)
            Text(
              block.title!,
              style: theme.textTheme.titleSmall?.copyWith(
                color: foreground,
                fontWeight: FontWeight.w700,
              ),
            ),
          if (message.isNotEmpty) ...[
            if (block.title?.isNotEmpty == true) ...[const SizedBox(height: 4)],
            Text(
              message,
              style: theme.textTheme.bodyMedium?.copyWith(color: foreground),
            ),
          ],
        ],
      ),
    );
  }

  /// Título do AppBar. Não entra na Column: use [BlockRenderer.appBarTitle].
  static String? appBarTitle(HomeLayout layout) {
    return layout.screenTitle;
  }

  /// `text_block`: texto estático com um de cinco estilos.
  static Widget text(BuildContext context, LayoutBlock block) {
    final style = switch (block.props['style']) {
      'headline' => Theme.of(context).textTheme.headlineSmall,
      'subtitle' => Theme.of(context).textTheme.titleMedium,
      'caption' => Theme.of(context).textTheme.bodySmall,
      'button' => Theme.of(context).textTheme.labelLarge,
      _ => Theme.of(context).textTheme.bodyMedium,
    };
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 4),
      child: Text(block.textOr('', 'text'), style: style),
    );
  }

  /// `spacer`: espaço vertical configurável (`size` em pixels).
  static Widget spacer(LayoutBlock block) {
    final size = (block.props['size'] is num)
        ? (block.props['size'] as num).toDouble()
        : 16.0;
    return SizedBox(height: size.clamp(0.0, 200.0));
  }

  /// `divider`.
  static Widget divider(BuildContext context, LayoutBlock block) {
    final height = (block.props['height'] is num)
        ? (block.props['height'] as num).toDouble()
        : 1.0;
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 12),
      child: Divider(
        height: height.clamp(0.0, 20.0),
        color: Theme.of(context).dividerColor,
      ),
    );
  }

  /// Teclado declarado no servidor, dentro dos limites aceitos pelo Flutter.
  static TextInputType keyboardOf(LayoutBlock block) {
    final props = block.props;
    if (props['keyboard'] == 'number') {
      return const TextInputType.numberWithOptions(decimal: true);
    }
    if (props['keyboard'] == 'email') return TextInputType.emailAddress;
    if (props['keyboard'] == 'phone') return TextInputType.phone;
    if (props['keyboard'] == 'plate') return TextInputType.text;
    return TextInputType.text;
  }

  /// Caixa alta configurável (`uppercase`) — usado em placa.
  static TextCapitalization capitalizationOf(LayoutBlock block) =>
      block.props['uppercase'] == true
      ? TextCapitalization.characters
      : TextCapitalization.none;
}
