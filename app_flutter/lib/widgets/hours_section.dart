import 'package:flutter/material.dart';

// Horarios estilo Google: resumo clicavel que expande a lista dia a dia.
class HoursSection extends StatefulWidget {
  final List<String> openingHours;
  final bool? openNow;
  const HoursSection({super.key, required this.openingHours, this.openNow});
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

class HoursSectionState extends State<HoursSection> {
  bool expanded = false;

  static const canonical = <String>[
    'segunda-feira',
    'terca-feira',
    'quarta-feira',
    'quinta-feira',
    'sexta-feira',
    'sabado',
    'domingo',
  ];

  static String norm(String s) => s
      .toLowerCase()
      .trim()
      .replaceAll('terça-feira', 'terca-feira')
      .replaceAll('terça', 'terca')
      .replaceAll('sábado', 'sabado');

  static int weekdayOf(String line) {
    final lower = norm(line);
    for (var i = 0; i < canonical.length; i++) {
      if (lower.startsWith(canonical[i])) return i + 1;
    }
    const abbr = <String, int>{
      'seg': 1,
      'ter': 2,
      'qua': 3,
      'qui': 4,
      'sex': 5,
      'sab': 6,
      'dom': 7,
    };
    for (final e in abbr.entries) {
      if (lower.startsWith(e.key)) return e.value;
    }
    return -1;
  }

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

  String hoursOf(String line) {
    final colon = line.indexOf(':');
    var h = colon >= 0 ? line.substring(colon + 1).trim() : line.trim();
    h = h.replaceAll(RegExp(r'\s+to\s+', caseSensitive: false), ' - ');
    return h;
  }

  List<DayHours> get days {
    final list = <DayHours>[];
    for (final line in flatLines) {
      final wd = weekdayOf(line);
      if (wd < 0) continue;
      final h = hoursOf(line);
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

  int get today => DateTime.now().weekday;

  String fmtTime(RegExpMatch m) {
    final h = int.parse(m.group(1)!).toString().padLeft(2, '0');
    return '$h:${m.group(2)}';
  }

  DateTime toDt(DateTime base, RegExpMatch m) => DateTime(
    base.year,
    base.month,
    base.day,
    int.parse(m.group(1)!),
    int.parse(m.group(2)!),
  );

  // Resumo estilo Google: ("Aberto - Fecha 18:00", true).
  (String, bool?) summary(List<DayHours> ds) {
    DayHours? t;
    for (final d in ds) {
      if (d.weekday == today) t = d;
    }
    final known = widget.openNow;
    if (t == null) {
      if (known == true) return ('Aberto agora', true);
      if (known == false) return ('Fechado no momento', false);
      return ('Ver horarios', null);
    }
    if (t.closed) {
      if (known == true) return ('Aberto agora', true);
      return ('Fechado hoje', false);
    }
    final times = RegExp(r'(\d{1,2}):(\d{2})').allMatches(t.hours).toList();
    final closeL = times.isNotEmpty ? fmtTime(times.last) : t.hours;
    final openL = times.isNotEmpty ? fmtTime(times.first) : t.hours;
    if (known == false) return ('Fechado - Abre $openL', false);
    if (known == true) return ('Aberto - Fecha $closeL', true);
    final now = DateTime.now();
    if (times.length >= 2) {
      final o = toDt(now, times.first);
      final c = toDt(now, times.last);
      if (!now.isBefore(o) && now.isBefore(c)) {
        return ('Aberto - Fecha $closeL', true);
      }
      if (now.isBefore(o)) return ('Fechado - Abre $openL', false);
      return ('Fechado hoje', false);
    }
    return ('Aberto - $closeL', null);
  }

  @override
  Widget build(BuildContext context) {
    final ds = days;
    if (ds.isEmpty) {
      return Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          for (final line in flatLines)
            Padding(
              padding: const EdgeInsets.symmetric(vertical: 3),
              child: Text(
                line,
                style: const TextStyle(
                  fontSize: 13.5,
                  color: Color(0xFF20232B),
                ),
              ),
            ),
        ],
      );
    }
    final res = summary(ds);
    final text = res.$1;
    final isOpen = res.$2;
    final color = isOpen == true
        ? const Color(0xFF2E7D32)
        : isOpen == false
        ? const Color(0xFFC62828)
        : const Color(0xFF20232B);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        InkWell(
          onTap: () => setState(() => expanded = !expanded),
          borderRadius: BorderRadius.circular(8),
          child: Padding(
            padding: const EdgeInsets.symmetric(vertical: 8),
            child: Row(
              children: [
                const Icon(
                  Icons.schedule_rounded,
                  size: 18,
                  color: Colors.blueGrey,
                ),
                const SizedBox(width: 10),
                Expanded(
                  child: Text(
                    text,
                    style: TextStyle(
                      fontSize: 14.5,
                      fontWeight: FontWeight.w700,
                      color: color,
                    ),
                  ),
                ),
                Icon(
                  expanded
                      ? Icons.expand_less_rounded
                      : Icons.expand_more_rounded,
                  color: Colors.blueGrey,
                ),
              ],
            ),
          ),
        ),
        if (expanded)
          Container(
            margin: const EdgeInsets.only(top: 2, bottom: 6),
            padding: const EdgeInsets.symmetric(vertical: 6, horizontal: 12),
            decoration: BoxDecoration(
              color: const Color(0xFFF6F7F9),
              borderRadius: BorderRadius.circular(12),
            ),
            child: Column(
              children: [
                for (final d in ds)
                  Padding(
                    padding: const EdgeInsets.symmetric(vertical: 5),
                    child: Row(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Expanded(
                          child: Text(
                            d.label,
                            style: TextStyle(
                              fontSize: 13.5,
                              fontWeight: d.weekday == today
                                  ? FontWeight.w800
                                  : FontWeight.w500,
                              color: d.weekday == today
                                  ? const Color(0xFF1A1A2E)
                                  : const Color(0xFF5F6368),
                            ),
                          ),
                        ),
                        const SizedBox(width: 12),
                        Flexible(
                          child: Text(
                            d.hours,
                            textAlign: TextAlign.end,
                            style: TextStyle(
                              fontSize: 13.5,
                              fontWeight: d.weekday == today
                                  ? FontWeight.w800
                                  : FontWeight.w400,
                              color: d.closed
                                  ? Colors.blueGrey
                                  : const Color(0xFF20232B),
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
