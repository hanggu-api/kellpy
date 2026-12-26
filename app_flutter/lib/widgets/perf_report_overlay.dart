import 'package:flutter/material.dart';

import '../theme/app_appearance.dart';
import '../utils/perf_monitor.dart';

/// A floating button that shows the performance report when tapped.
/// Place this in your app's home screen to see real-time timing data.
class PerfReportOverlay extends StatefulWidget {
  final Widget child;

  const PerfReportOverlay({super.key, required this.child});

  @override
  State<PerfReportOverlay> createState() => _PerfReportOverlayState();
}

class _PerfReportOverlayState extends State<PerfReportOverlay>
    with SingleTickerProviderStateMixin {
  bool _visible = false;
  late AnimationController _animCtrl;
  late Animation<double> _fadeAnim;

  @override
  void initState() {
    super.initState();
    _animCtrl = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 200),
    );
    _fadeAnim = CurvedAnimation(parent: _animCtrl, curve: Curves.easeInOut);
  }

  @override
  void dispose() {
    _animCtrl.dispose();
    super.dispose();
  }

  void _toggle() {
    setState(() => _visible = !_visible);
    if (_visible) {
      _animCtrl.forward();
    } else {
      _animCtrl.reverse();
    }
  }

  @override
  Widget build(BuildContext context) {
    return Stack(
      children: [
        widget.child,
        Positioned(
          right: 16,
          bottom: 100,
          child: FloatingActionButton.small(
            backgroundColor: AppAppearance.paletteTransparent,
            elevation: AppAppearance.layoutSize0,
            onPressed: _toggle,
            child: Container(
              padding: const EdgeInsets.all(8),
              decoration: BoxDecoration(
                color: AppAppearance.paletteBlack54,
                shape: BoxShape.circle,
              ),
              child: const Icon(
                Icons.speed,
                color: AppAppearance.paletteWhite,
                size: 20,
              ),
            ),
          ),
        ),
        if (_visible)
          Positioned.fill(
            child: GestureDetector(
              onTap: _toggle,
              child: Container(
                color: AppAppearance.paletteBlack54,
                child: FadeTransition(
                  opacity: _fadeAnim,
                  child: Center(
                    child: Container(
                      margin: const EdgeInsets.all(24),
                      padding: const EdgeInsets.all(16),
                      decoration: BoxDecoration(
                        color: Theme.of(context).colorScheme.surface,
                        borderRadius: BorderRadius.circular(
                          AppAppearance.radiusCardSmall,
                        ),
                      ),
                      child: _PerfReportContent(onClose: _toggle),
                    ),
                  ),
                ),
              ),
            ),
          ),
      ],
    );
  }
}

class _PerfReportContent extends StatefulWidget {
  final VoidCallback onClose;

  const _PerfReportContent({required this.onClose});

  @override
  State<_PerfReportContent> createState() => _PerfReportContentState();
}

class _PerfReportContentState extends State<_PerfReportContent> {
  @override
  Widget build(BuildContext context) {
    final summaries = PerfMonitor.instance.summaries;
    final eventCounts = PerfMonitor.instance.eventCounts;
    final sorted = summaries.values.toList()
      ..sort((a, b) => b.avgMicroseconds.compareTo(a.avgMicroseconds));

    return Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Row(
          children: [
            const Icon(Icons.speed, size: 20),
            const SizedBox(width: 8),
            const Text(
              'Performance Report',
              style: TextStyle(
                fontWeight: AppAppearance.fontWeightBold,
                fontSize: AppAppearance.fontSizeBodyLarge,
              ),
            ),
            const Spacer(),
            IconButton(
              onPressed: () {
                PerfMonitor.instance.printReport();
                ScaffoldMessenger.of(context).showSnackBar(
                  const SnackBar(content: Text('Report printed to console')),
                );
              },
              icon: const Icon(Icons.print, size: 18),
              tooltip: 'Print to console',
            ),
            IconButton(
              onPressed: () {
                PerfMonitor.instance.clear();
                setState(() {});
              },
              icon: const Icon(Icons.delete_outline, size: 18),
              tooltip: 'Clear all',
            ),
            IconButton(
              onPressed: widget.onClose,
              icon: const Icon(Icons.close, size: 18),
            ),
          ],
        ),
        const Divider(),
        if (sorted.isEmpty && eventCounts.isEmpty)
          const Padding(
            padding: EdgeInsets.all(16),
            child: Center(
              child: Text('No data yet. Use the app for a few seconds.'),
            ),
          )
        else
          Flexible(
            child: SingleChildScrollView(
              child: Column(
                children: [
                  ...sorted.map((s) => _PerfRow(summary: s)),
                  if (eventCounts.isNotEmpty) ...[
                    const Divider(),
                    Padding(
                      padding: const EdgeInsets.symmetric(
                        vertical: 4,
                        horizontal: 8,
                      ),
                      child: Row(
                        children: [
                          const Expanded(
                            child: Text(
                              'Runtime event counts',
                              style: TextStyle(
                                fontWeight: AppAppearance.fontWeightBold,
                              ),
                            ),
                          ),
                          Text(
                            '${(PerfMonitor.instance.measurementDuration.inSeconds / 60).toStringAsFixed(1)} min',
                            style: const TextStyle(
                              color: AppAppearance.paletteGrey,
                              fontSize: AppAppearance.fontSizeCaptionSmall,
                            ),
                          ),
                        ],
                      ),
                    ),
                    ...eventCounts.entries.map(
                      (entry) => Padding(
                        padding: const EdgeInsets.symmetric(
                          vertical: 3,
                          horizontal: 8,
                        ),
                        child: Row(
                          children: [
                            Expanded(
                              child: Text(
                                entry.key,
                                style: const TextStyle(
                                  fontSize: AppAppearance.fontSizeCaption,
                                ),
                              ),
                            ),
                            Text(
                              '${entry.value}',
                              style: const TextStyle(
                                fontWeight: AppAppearance.fontWeightBold,
                              ),
                            ),
                          ],
                        ),
                      ),
                    ),
                  ],
                ],
              ),
            ),
          ),
        const Divider(),
        Row(
          mainAxisAlignment: MainAxisAlignment.spaceEvenly,
          children: [
            _LegendDot(color: AppAppearance.materialRed, label: '>500ms'),
            _LegendDot(color: AppAppearance.paletteOrange, label: '100-500ms'),
            _LegendDot(color: AppAppearance.paletteGreen, label: '<100ms'),
          ],
        ),
      ],
    );
  }
}

class _PerfRow extends StatelessWidget {
  final PerfSummary summary;

  const _PerfRow({required this.summary});

  Color get _color {
    switch (summary.rating) {
      case PerfRating.slow:
        return AppAppearance.materialRed;
      case PerfRating.medium:
        return AppAppearance.paletteOrange;
      case PerfRating.fast:
        return AppAppearance.paletteGreen;
    }
  }

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 4, horizontal: 8),
      child: Row(
        children: [
          Container(
            width: 8,
            height: 8,
            decoration: BoxDecoration(color: _color, shape: BoxShape.circle),
          ),
          const SizedBox(width: 8),
          Expanded(
            flex: 3,
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  summary.name,
                  style: const TextStyle(
                    fontWeight: AppAppearance.fontWeightSemiBold,
                    fontSize: AppAppearance.fontSizeCaption,
                  ),
                ),
                Text(
                  summary.suggestion,
                  style: TextStyle(
                    fontSize: AppAppearance.fontSizeMicro,
                    color: _color,
                  ),
                ),
              ],
            ),
          ),
          const SizedBox(width: 8),
          Column(
            crossAxisAlignment: CrossAxisAlignment.end,
            children: [
              Text(
                '${summary.avgMs.toStringAsFixed(0)}ms',
                style: TextStyle(
                  fontWeight: AppAppearance.fontWeightBold,
                  color: _color,
                  fontSize: AppAppearance.fontSizeCaption,
                ),
              ),
              Text(
                '(${summary.count}x)',
                style: const TextStyle(
                  fontSize: AppAppearance.fontSizeMicro,
                  color: AppAppearance.paletteGrey,
                ),
              ),
            ],
          ),
        ],
      ),
    );
  }
}

class _LegendDot extends StatelessWidget {
  final Color color;
  final String label;

  const _LegendDot({required this.color, required this.label});

  @override
  Widget build(BuildContext context) {
    return Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        Container(
          width: 6,
          height: 6,
          decoration: BoxDecoration(color: color, shape: BoxShape.circle),
        ),
        const SizedBox(width: 4),
        Text(
          label,
          style: const TextStyle(fontSize: AppAppearance.fontSizeMicro),
        ),
      ],
    );
  }
}
