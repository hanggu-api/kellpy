import 'package:flutter/material.dart';

import '../models/home_layout.dart';
import '../theme/app_appearance.dart';

typedef NativeLayoutSlotBuilder =
    Widget Function(BuildContext context, LayoutDocumentNode node);

class LayoutDocumentRenderer extends StatelessWidget {
  const LayoutDocumentRenderer({
    super.key,
    required this.document,
    required this.nativeSlots,
    this.scrollController,
    this.expandNativeContent = false,
    this.states = const {},
  });

  final LayoutDocumentNode document;
  final Map<String, NativeLayoutSlotBuilder> nativeSlots;
  final ScrollController? scrollController;
  final bool expandNativeContent;
  final Map<String, bool> states;

  @override
  Widget build(BuildContext context) => _buildNode(context, document);

  Widget _buildNode(BuildContext context, LayoutDocumentNode node) {
    if (!node.isVisible(states)) return const SizedBox.shrink();
    final children = _visibleChildren(node);

    switch (node.type) {
      case 'column':
        return Column(
          mainAxisSize: _mainAxisSize(node.props['mainAxisSize']),
          mainAxisAlignment: _mainAxisAlignment(
            node.props['mainAxisAlignment'],
          ),
          crossAxisAlignment: _crossAxisAlignment(
            node.props['crossAxisAlignment'],
          ),
          children: _withSpacing(
            context,
            children,
            node.props['spacing'],
            expandNativeContent: expandNativeContent,
          ),
        );
      case 'row':
        return Row(
          mainAxisSize: _mainAxisSize(node.props['mainAxisSize']),
          mainAxisAlignment: _mainAxisAlignment(
            node.props['mainAxisAlignment'],
          ),
          crossAxisAlignment: _crossAxisAlignment(
            node.props['crossAxisAlignment'],
          ),
          children: _withSpacing(
            context,
            children,
            node.props['spacing'],
            horizontal: true,
            expandNativeContent: expandNativeContent,
          ),
        );
      case 'stack':
        return Stack(
          fit: switch (node.props['fit']) {
            'expand' => StackFit.expand,
            'passthrough' => StackFit.passthrough,
            _ => StackFit.loose,
          },
          alignment: _alignment(node.props['alignment']),
          children: [for (final child in children) _buildNode(context, child)],
        );
      case 'scroll_view':
        final horizontal = node.props['direction'] == 'horizontal';
        return SingleChildScrollView(
          controller: horizontal ? null : scrollController,
          scrollDirection: horizontal ? Axis.horizontal : Axis.vertical,
          padding: _insets(node.props['padding']),
          child: _buildNode(context, node.children.single),
        );
      case 'padding':
        return Padding(
          padding: _insets(node.props['padding']),
          child: _buildNode(context, node.children.single),
        );
      case 'container':
        return Container(
          width: _dimension(node.props['width']),
          height: _dimension(node.props['height']),
          margin: _insets(node.props['margin']),
          padding: _insets(node.props['padding']),
          alignment: _alignment(node.props['alignment']),
          clipBehavior: node.props['clip'] == true ? Clip.antiAlias : Clip.none,
          decoration: BoxDecoration(
            color: _color(node.props['backgroundColor']),
            border: node.props['borderColor'] is String
                ? Border.all(
                    color: _color(node.props['borderColor'])!,
                    width: _dimension(node.props['borderWidth']) ?? 1,
                  )
                : null,
            borderRadius: _borderRadius(node.props),
          ),
          child: _childContent(context, children),
        );
      case 'expanded':
        return Expanded(
          flex: _integer(node.props['flex'], fallback: 1, min: 1, max: 12),
          child: _buildNode(context, node.children.single),
        );
      case 'positioned':
        final child = _buildNode(context, node.children.single);
        if (node.props['fill'] == true) return Positioned.fill(child: child);
        return Positioned(
          left: _dimension(node.props['left']),
          top: _dimension(node.props['top']),
          right: _dimension(node.props['right']),
          bottom: _dimension(node.props['bottom']),
          child: child,
        );
      case 'safe_area':
        return SafeArea(
          top: node.props['top'] != false,
          bottom: node.props['bottom'] != false,
          left: node.props['left'] != false,
          right: node.props['right'] != false,
          child: _buildNode(context, node.children.single),
        );
      case 'spacer':
        return SizedBox(
          width: _dimension(node.props['width']),
          height: _dimension(node.props['height']),
        );
      case 'divider':
        return Divider(
          color: _color(node.props['color']),
          height: _dimension(node.props['height']) ?? AppAppearance.spacing16,
          thickness: _dimension(node.props['thickness']) ?? 1,
          indent: _dimension(node.props['indent']) ?? 0,
          endIndent: _dimension(node.props['endIndent']) ?? 0,
        );
      case 'text':
        return Text(
          node.props['text'] is String ? node.props['text'] as String : '',
          textAlign: _textAlign(node.props['textAlign']),
          maxLines: _integer(
            node.props['maxLines'],
            fallback: 8,
            min: 1,
            max: 20,
          ),
          overflow: TextOverflow.ellipsis,
          style: Theme.of(context).textTheme.bodyMedium?.copyWith(
            color: _color(node.props['color']),
            fontSize: _dimension(node.props['fontSize']),
            fontWeight: _fontWeight(node.props['fontWeight']),
          ),
        );
      case 'native_slot':
        return nativeSlots[node.props['name']]?.call(context, node) ??
            const SizedBox.shrink();
      default:
        return const SizedBox.shrink();
    }
  }

  List<LayoutDocumentNode> _visibleChildren(LayoutDocumentNode node) =>
      node.children.where((child) => child.isVisible(states)).toList();

  Widget _childContent(
    BuildContext context,
    List<LayoutDocumentNode> children,
  ) {
    if (children.isEmpty) return const SizedBox.shrink();
    if (children.length == 1) return _buildNode(context, children.single);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [for (final child in children) _buildNode(context, child)],
    );
  }

  List<Widget> _withSpacing(
    BuildContext context,
    List<LayoutDocumentNode> children,
    Object? rawSpacing, {
    bool horizontal = false,
    bool expandNativeContent = false,
  }) {
    final spacing = _dimension(rawSpacing) ?? 0;
    return [
      for (var index = 0; index < children.length; index++) ...[
        if (index > 0)
          SizedBox(
            width: horizontal ? spacing : null,
            height: horizontal ? null : spacing,
          ),
        if (expandNativeContent &&
            children[index].type == 'native_slot' &&
            children[index].props['name'] == 'native_content')
          Expanded(child: _buildNode(context, children[index]))
        else
          _buildNode(context, children[index]),
      ],
    ];
  }

  EdgeInsets _insets(Object? value) {
    if (value is num) {
      final all = value.toDouble().clamp(0, 160).toDouble();
      return EdgeInsets.all(all);
    }
    if (value is List &&
        value.length == 4 &&
        value.every((item) => item is num)) {
      return EdgeInsets.fromLTRB(
        _dimension(value[0]) ?? AppAppearance.spacing0,
        _dimension(value[1]) ?? AppAppearance.spacing0,
        _dimension(value[2]) ?? AppAppearance.spacing0,
        _dimension(value[3]) ?? AppAppearance.spacing0,
      );
    }
    if (value is Map) {
      return EdgeInsets.fromLTRB(
        _dimension(value['left']) ?? AppAppearance.spacing0,
        _dimension(value['top']) ?? AppAppearance.spacing0,
        _dimension(value['right']) ?? AppAppearance.spacing0,
        _dimension(value['bottom']) ?? AppAppearance.spacing0,
      );
    }
    return EdgeInsets.zero;
  }

  BorderRadius? _borderRadius(Map<String, dynamic> props) {
    final radius = _dimension(props['borderRadius']);
    if (radius != null) return BorderRadius.circular(radius);
    final top = _dimension(props['topRadius']);
    final bottom = _dimension(props['bottomRadius']);
    if (top == null && bottom == null) return null;
    return BorderRadius.vertical(
      top: Radius.circular(top ?? AppAppearance.radiusNone),
      bottom: Radius.circular(bottom ?? AppAppearance.radiusNone),
    );
  }

  Color? _color(Object? raw) {
    if (raw is! String || raw.isEmpty) return null;
    return RideOption.parseHex(raw, fallback: AppAppearance.paletteTransparent);
  }

  double? _dimension(Object? value) =>
      value is num ? value.toDouble().clamp(0, 2000).toDouble() : null;

  int _integer(
    Object? value, {
    required int fallback,
    required int min,
    required int max,
  }) => value is num ? value.toInt().clamp(min, max) : fallback;

  MainAxisSize _mainAxisSize(Object? value) =>
      value == 'min' ? MainAxisSize.min : MainAxisSize.max;

  MainAxisAlignment _mainAxisAlignment(Object? value) => switch (value) {
    'center' => MainAxisAlignment.center,
    'end' => MainAxisAlignment.end,
    'spaceBetween' => MainAxisAlignment.spaceBetween,
    'spaceAround' => MainAxisAlignment.spaceAround,
    'spaceEvenly' => MainAxisAlignment.spaceEvenly,
    _ => MainAxisAlignment.start,
  };

  CrossAxisAlignment _crossAxisAlignment(Object? value) => switch (value) {
    'center' => CrossAxisAlignment.center,
    'end' => CrossAxisAlignment.end,
    'stretch' => CrossAxisAlignment.stretch,
    _ => CrossAxisAlignment.start,
  };

  AlignmentGeometry _alignment(Object? value) => switch (value) {
    'center' => Alignment.center,
    'topCenter' => Alignment.topCenter,
    'bottomCenter' => Alignment.bottomCenter,
    'centerLeft' => Alignment.centerLeft,
    'centerRight' => Alignment.centerRight,
    'topLeft' => Alignment.topLeft,
    'topRight' => Alignment.topRight,
    'bottomLeft' => Alignment.bottomLeft,
    'bottomRight' => Alignment.bottomRight,
    _ => Alignment.topLeft,
  };

  TextAlign _textAlign(Object? value) => switch (value) {
    'center' => TextAlign.center,
    'right' => TextAlign.right,
    'justify' => TextAlign.justify,
    'end' => TextAlign.end,
    _ => TextAlign.start,
  };

  FontWeight? _fontWeight(Object? value) => switch (value) {
    300 => AppAppearance.fontWeightLight,
    400 => AppAppearance.fontWeightRegular,
    500 => AppAppearance.fontWeightMedium,
    600 => AppAppearance.fontWeightSemiBold,
    700 => AppAppearance.fontWeightBold,
    800 => AppAppearance.fontWeightExtraBold,
    _ => null,
  };
}
