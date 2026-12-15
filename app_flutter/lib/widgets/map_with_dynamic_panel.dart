import 'package:flutter/material.dart';

const double minimumRideMapViewportHeight = 160;

double maximumRidePanelHeight(
  double availableHeight, {
  double minimumMapHeight = minimumRideMapViewportHeight,
}) =>
    (availableHeight - minimumMapHeight).clamp(0.0, double.infinity).toDouble();

typedef DynamicMapBuilder =
    Widget Function(BuildContext context, BoxConstraints constraints);

class MapWithDynamicPanel extends StatelessWidget {
  const MapWithDynamicPanel({
    super.key,
    required this.mapBuilder,
    required this.panel,
    this.minimumMapHeight = minimumRideMapViewportHeight,
    this.scrollPanel = true,
  });

  final DynamicMapBuilder mapBuilder;
  final Widget panel;
  final double minimumMapHeight;
  final bool scrollPanel;

  @override
  Widget build(BuildContext context) => LayoutBuilder(
    builder: (context, constraints) => Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Expanded(
          child: LayoutBuilder(
            builder: (context, mapConstraints) =>
                mapBuilder(context, mapConstraints),
          ),
        ),
        ConstrainedBox(
          constraints: BoxConstraints(
            maxHeight: maximumRidePanelHeight(
              constraints.maxHeight,
              minimumMapHeight: minimumMapHeight,
            ),
          ),
          child: SafeArea(
            top: false,
            child: scrollPanel
                ? SingleChildScrollView(
                    key: const ValueKey('map-dynamic-panel-scroll-view'),
                    child: panel,
                  )
                : panel,
          ),
        ),
      ],
    ),
  );
}
