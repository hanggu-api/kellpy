import 'package:flutter/material.dart';

import '../theme/app_appearance.dart';
import '../theme/brand_theme.dart';

// Horarios estilo Google: resumo clicavel que expande a lista dia a dia.
class HoursSection extends StatefulWidget {
  final List<String> openingHours;
  final bool? openNow;
  final DateTime? now;
  const HoursSection({
    super.key,
    required this.openingHours,
    this.openNow,
    this.now,
  });
  @override
  State<HoursSection> createState() => HoursSectionState();
}

class DayHours {
  final int weekday; // 1 = segunda ... 7 = domingo
  final String label;
  final String hours;
  final bool closed;
  const DayHours(this.weekday, this.label, this.hours, {this.closed = false});
}

class BusinessHoursStatus {
  final String? label;
  final bool? isOpen;

  const BusinessHoursStatus(this.label, this.isOpen);
}

abstract final class BusinessHoursSchedule {
  static const _dayNames = <String>[
    'segunda-feira',
    'terca-feira',
    'quarta-feira',
    'quinta-feira',
    'sexta-feira',
    'sabado',
    'domingo',
  ];

  static String _normalize(String value) => value
      .toLowerCase()
      .trim()
      .replaceAll('á', 'a')
      .replaceAll('à', 'a')
      .replaceAll('â', 'a')
      .replaceAll('ã', 'a')
      .replaceAll('é', 'e')
      .replaceAll('ê', 'e')
      .replaceAll('í', 'i')
      .replaceAll('ó', 'o')
      .replaceAll('ô', 'o')
      .replaceAll('õ', 'o')
      .replaceAll('ú', 'u')
      .replaceAll('ç', 'c');

  static int _weekday(String line) {
    final normalized = _normalize(line);
    for (var index = 0; index < _dayNames.length; index++) {
      if (normalized.startsWith(_dayNames[index])) return index + 1;
    }
    const abbreviations = <String, int>{
      'seg': 1,
      'mon': 1,
      'ter': 2,
      'tue': 2,
      'qua': 3,
      'wed': 3,
      'qui': 4,
      'thu': 4,
      'sex': 5,
      'fri': 5,
      'sab': 6,
      'sat': 6,
      'dom': 7,
      'sun': 7,
    };
    for (final entry in abbreviations.entries) {
      if (normalized.startsWith(entry.key)) return entry.value;
    }
    return -1;
  }

  static List<String> _flatten(List<String> openingHours) => [
    for (final raw in openingHours)
      for (final part in raw.split(';'))
        if (part.trim().isNotEmpty) part.trim(),
  ];

  static T? _firstOrNull<T>(Iterable<T> values) {
    final iterator = values.iterator;
    return iterator.moveNext() ? iterator.current : null;
  }

  static String _hoursOf(String line) {
    final colon = line.indexOf(':');
    var hours = colon >= 0 ? line.substring(colon + 1).trim() : line.trim();
    hours = hours.replaceAll(RegExp(r'\s+to\s+', caseSensitive: false), ' - ');
    return hours;
  }

  static BusinessHoursStatus resolve(
    List<String> openingHours, {
    DateTime? now,
    bool? fallbackOpenNow,
  }) {
    final current = now ?? DateTime.now();
    final flatLines = _flatten(openingHours);
    final todayLine = _firstOrNull(
      flatLines.where((line) => _weekday(line) == current.weekday),
    );
    final previousWeekday = current.weekday == 1 ? 7 : current.weekday - 1;
    final previousLine = _firstOrNull(
      flatLines.where((line) => _weekday(line) == previousWeekday),
    );

    final currentMinutes = current.hour * 60 + current.minute;
    final previousIntervals = previousLine == null
        ? const <(int, int)>[]
        : _intervals(_hoursOf(previousLine));
    final overnightClose = _firstOrNull(
      previousIntervals
          .where((interval) => interval.$2 > 1440)
          .map((interval) => interval.$2 - 1440)
          .where((close) => currentMinutes < close),
    );
    if (overnightClose != null) {
      return BusinessHoursStatus(
        'Aberta - Fecha ${_formatMinutes(overnightClose)}',
        true,
      );
    }

    if (todayLine == null) return _fallback(fallbackOpenNow);

    final todayHours = _hoursOf(todayLine);
    if (RegExp(
      r'24\s*(?:h|horas|hours)',
      caseSensitive: false,
    ).hasMatch(todayHours)) {
      return const BusinessHoursStatus('Aberta 24 horas', true);
    }
    if (RegExp(r'fechado|closed', caseSensitive: false).hasMatch(todayHours) ||
        todayHours.isEmpty) {
      return const BusinessHoursStatus('Fechada hoje', false);
    }

    final intervals = _intervals(todayHours);
    if (intervals.isEmpty) return _fallback(fallbackOpenNow);
    for (final interval in intervals) {
      if (currentMinutes >= interval.$1 && currentMinutes < interval.$2) {
        final close = interval.$2 > 1440 ? interval.$2 - 1440 : interval.$2;
        return BusinessHoursStatus(
          'Aberta - Fecha ${_formatMinutes(close)}',
          true,
        );
      }
    }

    final upcoming = _firstOrNull(
      intervals.where((interval) => interval.$1 > currentMinutes),
    );
    if (upcoming != null) {
      return BusinessHoursStatus(
        'Fechada - Abre ${_formatMinutes(upcoming.$1)}',
        false,
      );
    }
    return const BusinessHoursStatus('Fechada hoje', false);
  }

  static BusinessHoursStatus _fallback(bool? openNow) => openNow == null
      ? const BusinessHoursStatus(null, null)
      : BusinessHoursStatus(
          openNow ? 'Aberta agora' : 'Fechada no momento',
          openNow,
        );

  static List<(int, int)> _intervals(String hours) {
    final normalized = hours.replaceAll('–', '-').replaceAll('—', '-');
    final matches = RegExp(
      r'(\d{1,2}):(\d{2})',
    ).allMatches(normalized).toList();
    if (matches.isEmpty) return const [];
    final minutes = <int>[];
    for (final match in matches) {
      final hour = int.parse(match.group(1)!);
      final minute = int.parse(match.group(2)!);
      if (hour > 24 || minute > 59 || (hour == 24 && minute != 0)) {
        return const [];
      }
      minutes.add(hour * 60 + minute);
    }
    if (minutes.length.isOdd) return const [];

    final intervals = <(int, int)>[];
    for (var index = 0; index < minutes.length; index += 2) {
      final start = minutes[index];
      var end = minutes[index + 1];
      if (start >= 1440) return const [];
      if (end <= start) end += 1440;
      intervals.add((start, end));
    }
    intervals.sort((a, b) => a.$1.compareTo(b.$1));
    return intervals;
  }

  static String _formatMinutes(int minutes) {
    final normalized = minutes % 1440;
    return '${(normalized ~/ 60).toString().padLeft(2, '0')}:${(normalized % 60).toString().padLeft(2, '0')}';
  }
}

class HoursSectionState extends State<HoursSection> {
  bool expanded = false;

  static String norm(String s) => s
      .toLowerCase()
      .trim()
      .replaceAll('terça-feira', 'terca-feira')
      .replaceAll('terça', 'terca')
      .replaceAll('sábado', 'sabado');

  static String dayLabel(String line) {
    final name = norm(line.split(':').first);
    const pretty = <String, String>{
      'segunda-feira': 'segunda-feira',
      'terca-feira': 'terça-feira',
      'quarta-feira': 'quarta-feira',
      'quinta-feira': 'quinta-feira',
      'sexta-feira': 'sexta-feira',
      'sabado': 'sábado',
      'domingo': 'domingo',
    };
    for (final e in pretty.entries) {
      if (name.startsWith(e.key)) return e.value;
    }
    return line.split(':').first.trim();
  }

  // Achata: o catalogo manda 1 string com ";" separando os dias.
  List<String> get flatLines {
    final out = <String>[];
    for (final raw in widget.openingHours) {
      for (final part in raw.split(';')) {
        final line = part.trim();
        if (line.isNotEmpty) out.add(line);
      }
    }
    return out;
  }

  List<DayHours> get days {
    final list = <DayHours>[];
    for (final line in flatLines) {
      final wd = BusinessHoursSchedule._weekday(line);
      if (wd < 0) continue;
      final h = BusinessHoursSchedule._hoursOf(line);
      final closed =
          RegExp(r'fechado|closed', caseSensitive: false).hasMatch(h) ||
          h.isEmpty;
      list.add(
        DayHours(wd, dayLabel(line), closed ? 'Fechado' : h, closed: closed),
      );
    }
    list.sort((a, b) => a.weekday.compareTo(b.weekday));
    return list;
  }

  int get today => (widget.now ?? DateTime.now()).weekday;

  @override
  Widget build(BuildContext context) {
    final ds = days;
    if (ds.isEmpty) {
      return Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          for (final line in flatLines)
            Padding(
              padding: const EdgeInsets.symmetric(
                vertical: AppAppearance.spacing3,
              ),
              child: Text(
                line,
                style: const TextStyle(
                  fontSize: AppAppearance.fontSizeSmallHalf,
                  color: AppAppearance.placeStrongInk,
                ),
              ),
            ),
        ],
      );
    }
    final status = BusinessHoursSchedule.resolve(
      widget.openingHours,
      now: widget.now,
      fallbackOpenNow: widget.openNow,
    );
    final text = status.label ?? 'Ver horarios';
    final isOpen = status.isOpen;
    final color = isOpen == true
        ? AppAppearance.colorFF2E7D32
        : isOpen == false
        ? AppAppearance.colorFFC62828
        : AppAppearance.placeStrongInk;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        InkWell(
          onTap: () => setState(() => expanded = !expanded),
          borderRadius: BorderRadius.circular(AppAppearance.radiusTight),
          child: Padding(
            padding: const EdgeInsets.symmetric(
              vertical: AppAppearance.spacing8,
            ),
            child: Row(
              children: [
                const Icon(
                  Icons.schedule_rounded,
                  size: AppAppearance.layoutSize18,
                  color: BrandColors.muted,
                ),
                const SizedBox(width: AppAppearance.layoutSize10),
                Expanded(
                  child: Text(
                    text,
                    style: TextStyle(
                      fontSize: AppAppearance.fontSizeBodyHalfLarge,
                      fontWeight: AppAppearance.fontWeightBold,
                      color: color,
                    ),
                  ),
                ),
                Icon(
                  expanded
                      ? Icons.expand_less_rounded
                      : Icons.expand_more_rounded,
                  color: BrandColors.muted,
                ),
              ],
            ),
          ),
        ),
        if (expanded)
          Container(
            margin: const EdgeInsets.only(
              top: AppAppearance.spacing2,
              bottom: AppAppearance.spacing6,
            ),
            padding: const EdgeInsets.symmetric(
              vertical: AppAppearance.spacing6,
              horizontal: AppAppearance.spacing12,
            ),
            decoration: BoxDecoration(
              color: AppAppearance.colorFFF6F7F9,
              borderRadius: BorderRadius.circular(AppAppearance.radiusMedium),
            ),
            child: Column(
              children: [
                for (final d in ds)
                  Padding(
                    padding: const EdgeInsets.symmetric(
                      vertical: AppAppearance.spacing5,
                    ),
                    child: Row(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Expanded(
                          child: Text(
                            d.label,
                            style: TextStyle(
                              fontSize: AppAppearance.fontSizeSmallHalf,
                              fontWeight: d.weekday == today
                                  ? AppAppearance.fontWeightExtraBold
                                  : AppAppearance.fontWeightMedium,
                              color: d.weekday == today
                                  ? AppAppearance.colorFF1A1A2E
                                  : AppAppearance.inkDim,
                            ),
                          ),
                        ),
                        const SizedBox(width: AppAppearance.layoutSize12),
                        Flexible(
                          child: Text(
                            d.hours,
                            textAlign: TextAlign.end,
                            style: TextStyle(
                              fontSize: AppAppearance.fontSizeSmallHalf,
                              fontWeight: d.weekday == today
                                  ? AppAppearance.fontWeightExtraBold
                                  : AppAppearance.fontWeightRegular,
                              color: d.closed
                                  ? BrandColors.muted
                                  : AppAppearance.placeStrongInk,
                            ),
                          ),
                        ),
                      ],
                    ),
                  ),
              ],
            ),
          ),
      ],
    );
  }
}
