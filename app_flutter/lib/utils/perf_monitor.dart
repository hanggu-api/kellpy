import 'dart:async';
import 'dart:collection';
import 'dart:developer' as developer;
import 'package:flutter/material.dart';

/// Performance measurement utility — tracks timing for each loading step.
///
/// Usage:
/// ```dart
/// final stopwatch = PerfMonitor.start('layout_load');
/// await loadLayout();
/// stopwatch.stop();
///
/// // Or with a block:
/// await PerfMonitor.measure('api_call', () => fetchData());
/// ```
class PerfMonitor {
  PerfMonitor._();

  static final _instance = PerfMonitor._();
  static PerfMonitor get instance => _instance;

  final Queue<PerfRecord> _records = Queue<PerfRecord>();
  DateTime _measurementStartedAt = DateTime.now();
  static const _maxRecords = 200;
  static bool _enabled = true;
  final Map<String, int> _eventCounts = {};

  /// Enable/disable all performance monitoring.
  static void setEnabled(bool value) => _enabled = value;
  static bool get isEnabled => _enabled;

  /// Count a named runtime event without storing payloads or identifiers.
  static void countEvent(String name) {
    if (!_enabled) return;
    if (name.trim().isEmpty) {
      throw ArgumentError.value(name, 'name', 'Must not be empty.');
    }
    _instance._eventCounts.update(
      name,
      (count) => count + 1,
      ifAbsent: () => 1,
    );
  }

  /// Start timing an operation. Returns a [PerfStopwatch] to stop later.
  static PerfStopwatch start(
    String name, {
    String? category,
    Map<String, dynamic>? metadata,
  }) {
    if (!_enabled) return PerfStopwatch._disabled();
    final sw = PerfStopwatch._(name, category: category, metadata: metadata);
    sw._start();
    return sw;
  }

  /// Measure an async operation.
  static Future<T> measure<T>(
    String name,
    Future<T> Function() operation, {
    String? category,
    Map<String, dynamic>? metadata,
  }) async {
    final sw = start(name, category: category, metadata: metadata);
    try {
      return await operation();
    } finally {
      sw.stop();
    }
  }

  /// Measure a sync operation.
  static T measureSync<T>(
    String name,
    T Function() operation, {
    String? category,
    Map<String, dynamic>? metadata,
  }) {
    final sw = start(name, category: category, metadata: metadata);
    try {
      return operation();
    } finally {
      sw.stop();
    }
  }

  /// Record a timing manually (e.g. from backend response headers).
  static void record(
    String name, {
    required int microseconds,
    String? category,
    Map<String, dynamic>? metadata,
  }) {
    if (!_enabled) return;
    final record = PerfRecord(
      name: name,
      category: category ?? 'manual',
      microseconds: microseconds,
      timestamp: DateTime.now(),
      metadata: metadata,
    );
    _instance._records.addLast(record);
    if (_instance._records.length > _maxRecords) {
      _instance._records.removeFirst();
    }
    _instance._logRecord(record);
  }

  /// Get all recorded timings.
  List<PerfRecord> get records => List.unmodifiable(_instance._records);

  /// Get timings for a specific category.
  List<PerfRecord> recordsByCategory(String category) =>
      _instance._records.where((r) => r.category == category).toList();

  /// Get aggregate runtime event counts.
  Map<String, int> get eventCounts => Map.unmodifiable(_instance._eventCounts);

  Duration get measurementDuration =>
      DateTime.now().difference(_measurementStartedAt);

  /// Get summary statistics for a named operation.
  PerfSummary? summary(String name) {
    final matching = _instance._records.where((r) => r.name == name).toList();
    if (matching.isEmpty) return null;
    return PerfSummary.fromRecords(name, matching);
  }

  /// Get all summaries grouped by name.
  Map<String, PerfSummary> get summaries {
    final grouped = <String, List<PerfRecord>>{};
    for (final r in _instance._records) {
      grouped.putIfAbsent(r.name, () => []).add(r);
    }
    return {
      for (final entry in grouped.entries)
        entry.key: PerfSummary.fromRecords(entry.key, entry.value),
    };
  }

  /// Clear all records.
  void clear() {
    _instance._records.clear();
    _instance._eventCounts.clear();
    _instance._measurementStartedAt = DateTime.now();
  }

  /// Export records as JSON for backend reporting.
  String exportJson() {
    final summaries = this.summaries;
    return _recordsToJson(summaries);
  }

  /// Print a formatted report to the console.
  void printReport() {
    final summaries = this.summaries;
    final eventCounts = this.eventCounts;
    if (summaries.isEmpty && eventCounts.isEmpty) {
      debugPrint('[PerfMonitor] No performance data yet.');
      return;
    }

    final buf = StringBuffer();
    buf.writeln('╔══════════════════════════════════════════════════════════╗');
    buf.writeln('║           KILLPY PERFORMANCE REPORT                      ║');
    buf.writeln('╠══════════════════════════════════════════════════════════╣');

    final sorted = summaries.values.toList()
      ..sort((a, b) => b.avgMicroseconds.compareTo(a.avgMicroseconds));

    for (final s in sorted) {
      final avgMs = (s.avgMicroseconds / 1000).toStringAsFixed(1);
      final maxMs = (s.maxMicroseconds / 1000).toStringAsFixed(1);
      final minMs = (s.minMicroseconds / 1000).toStringAsFixed(1);
      final count = s.count;
      final category = s.category;
      final flag = _flagFor(s.avgMicroseconds);
      buf.writeln(
        '║ $flag ${s.name.padRight(28)} ${avgMs.padLeft(7)}ms avg  '
        '${minMs.padLeft(7)}ms min  ${maxMs.padLeft(7)}ms max  '
        '($count calls) ${category.padRight(10)}║',
      );
    }

    if (eventCounts.isNotEmpty) {
      buf.writeln(
        '╠══════════════════════════════════════════════════════════╣',
      );
      buf.writeln('║ EVENT COUNTS');
      for (final entry
          in eventCounts.entries.toList()
            ..sort((a, b) => a.key.compareTo(b.key))) {
        buf.writeln('║ ${entry.key}: ${entry.value}');
      }
    }

    buf.writeln('╠══════════════════════════════════════════════════════════╣');
    buf.writeln('║ Total records: ${_instance._records.length}');
    buf.writeln('║ Measurement window: ${measurementDuration.inSeconds}s');
    buf.writeln('║ Legend: 🔴 >500ms  🟡 100-500ms  🟢 <100ms');
    buf.writeln('╚══════════════════════════════════════════════════════════╝');

    debugPrint(buf.toString());

    // Also send to developer timeline
    developer.postEvent('perf_report', {
      'records': _recordsToJson(summaries),
      'eventCounts': eventCounts,
      'total': _instance._records.length,
    });
  }

  String _flagFor(int microseconds) {
    if (microseconds > 500_000) return '🔴';
    if (microseconds > 100_000) return '🟡';
    return '🟢';
  }

  void _logRecord(PerfRecord record) {
    final ms = (record.microseconds / 1000).toStringAsFixed(1);
    final flag = _flagFor(record.microseconds);
    debugPrint(
      '[PerfMonitor] $flag ${record.name}: ${ms}ms (${record.category})',
    );

    if (record.microseconds > 500_000) {
      developer.postEvent('perf_slow', {
        'name': record.name,
        'category': record.category,
        'microseconds': record.microseconds,
        'metadata': record.metadata,
      });
    }
  }

  String _recordsToJson(Map<String, PerfSummary> summaries) {
    return summaries.entries
        .map((e) {
          final s = e.value;
          return '${e.key}: avg=${(s.avgMicroseconds / 1000).toStringAsFixed(1)}ms '
              'min=${(s.minMicroseconds / 1000).toStringAsFixed(1)}ms '
              'max=${(s.maxMicroseconds / 1000).toStringAsFixed(1)}ms '
              'count=${s.count}';
        })
        .join('\n');
  }
}

/// A stopwatch that records to [PerfMonitor] when stopped.
class PerfStopwatch {
  final String name;
  final String? category;
  final Map<String, dynamic>? metadata;
  final Stopwatch _sw = Stopwatch();
  bool _stopped = false;
  final bool _disabled;

  PerfStopwatch._(this.name, {this.category, this.metadata})
    : _disabled = false;

  PerfStopwatch._disabled()
    : name = '',
      category = null,
      metadata = null,
      _disabled = true;

  void _start() {
    if (!_disabled) _sw.start();
  }

  void stop() {
    if (_stopped || _disabled) return;
    _stopped = true;
    _sw.stop();
    PerfMonitor.record(
      name,
      microseconds: _sw.elapsedMicroseconds,
      category: category,
      metadata: metadata,
    );
  }
}

/// A single performance measurement record.
class PerfRecord {
  final String name;
  final String category;
  final int microseconds;
  final DateTime timestamp;
  final Map<String, dynamic>? metadata;

  const PerfRecord({
    required this.name,
    required this.category,
    required this.microseconds,
    required this.timestamp,
    this.metadata,
  });

  double get milliseconds => microseconds / 1000.0;

  Map<String, dynamic> toJson() => {
    'name': name,
    'category': category,
    'microseconds': microseconds,
    'milliseconds': milliseconds,
    'timestamp': timestamp.toIso8601String(),
    'metadata': metadata,
  };
}

/// Summary statistics for a named operation.
class PerfSummary {
  final String name;
  final String category;
  final int count;
  final int avgMicroseconds;
  final int minMicroseconds;
  final int maxMicroseconds;
  final int totalMicroseconds;

  const PerfSummary({
    required this.name,
    required this.category,
    required this.count,
    required this.avgMicroseconds,
    required this.minMicroseconds,
    required this.maxMicroseconds,
    required this.totalMicroseconds,
  });

  factory PerfSummary.fromRecords(String name, List<PerfRecord> records) {
    final total = records.fold<int>(0, (sum, r) => sum + r.microseconds);
    final min = records.fold<int>(
      records.first.microseconds,
      (m, r) => r.microseconds < m ? r.microseconds : m,
    );
    final max = records.fold<int>(
      records.first.microseconds,
      (m, r) => r.microseconds > m ? r.microseconds : m,
    );
    return PerfSummary(
      name: name,
      category: records.first.category,
      count: records.length,
      avgMicroseconds: total ~/ records.length,
      minMicroseconds: min,
      maxMicroseconds: max,
      totalMicroseconds: total,
    );
  }

  double get avgMs => avgMicroseconds / 1000.0;
  double get minMs => minMicroseconds / 1000.0;
  double get maxMs => maxMicroseconds / 1000.0;

  /// Performance classification.
  PerfRating get rating {
    if (avgMicroseconds > 500_000) return PerfRating.slow;
    if (avgMicroseconds > 100_000) return PerfRating.medium;
    return PerfRating.fast;
  }

  /// Suggested improvement based on timing.
  String get suggestion {
    switch (rating) {
      case PerfRating.slow:
        return '🔴 CRÍTICO: ${avgMs.toStringAsFixed(0)}ms — precisa de otimização urgente';
      case PerfRating.medium:
        return '🟡 ATENÇÃO: ${avgMs.toStringAsFixed(0)}ms — pode melhorar';
      case PerfRating.fast:
        return '🟢 OK: ${avgMs.toStringAsFixed(0)}ms — aceitável';
    }
  }
}

enum PerfRating { fast, medium, slow }

/// Categories for organizing performance measurements.
class PerfCategory {
  static const startup = 'startup';
  static const api = 'api';
  static const image = 'image';
  static const map = 'map';
  static const location = 'location';
  static const render = 'render';
  static const navigation = 'navigation';
  static const layout = 'layout';
  static const payment = 'payment';
  static const cache = 'cache';
}

/// Mixin for widgets that want to measure their build/render time.
mixin PerfMeasureMixin<T extends StatefulWidget> on State<T> {
  PerfStopwatch? _buildSw;

  @override
  Widget build(BuildContext context) {
    _buildSw?.stop();
    _buildSw = PerfMonitor.start(
      '${widget.runtimeType}_build',
      category: PerfCategory.render,
    );
    return buildMeasured(context);
  }

  Widget buildMeasured(BuildContext context);

  @override
  void dispose() {
    _buildSw?.stop();
    super.dispose();
  }
}

/// A widget that measures its own build time.
class PerfMeasuredWidget extends StatelessWidget {
  final Widget child;
  final String name;
  final String? category;

  const PerfMeasuredWidget({
    super.key,
    required this.child,
    required this.name,
    this.category,
  });

  @override
  Widget build(BuildContext context) {
    return _PerfMeasuredWidgetInner(
      name: name,
      category: category,
      child: child,
    );
  }
}

class _PerfMeasuredWidgetInner extends StatefulWidget {
  final Widget child;
  final String name;
  final String? category;

  const _PerfMeasuredWidgetInner({
    required this.child,
    required this.name,
    this.category,
  });

  @override
  State<_PerfMeasuredWidgetInner> createState() =>
      _PerfMeasuredWidgetInnerState();
}

class _PerfMeasuredWidgetInnerState extends State<_PerfMeasuredWidgetInner> {
  PerfStopwatch? _sw;

  @override
  void initState() {
    super.initState();
    _sw = PerfMonitor.start(widget.name, category: widget.category);
  }

  @override
  Widget build(BuildContext context) {
    _sw?.stop();
    return widget.child;
  }

  @override
  void dispose() {
    _sw?.stop();
    super.dispose();
  }
}
