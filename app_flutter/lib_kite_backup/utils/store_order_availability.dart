import '../widgets/hours_section.dart';

class StoreOrderAvailability {
  const StoreOrderAvailability({required this.isOpen, required this.message});

  final bool? isOpen;
  final String? message;

  bool get canOrder => isOpen == true;

  static StoreOrderAvailability resolve({
    required bool? openNow,
    required List<String> openingHours,
    DateTime? now,
  }) {
    final schedule = BusinessHoursSchedule.resolve(openingHours, now: now);
    final isOpen = openNow ?? schedule.isOpen;
    if (isOpen == true) {
      return const StoreOrderAvailability(isOpen: true, message: null);
    }

    if (isOpen == false) {
      final minutesUntilOpening = schedule.isOpen == false
          ? schedule.minutesUntilChange
          : null;
      final opening = minutesUntilOpening == null
          ? 'horário de abertura não informado'
          : 'abre em ${_durationLabel(minutesUntilOpening)}';
      return StoreOrderAvailability(
        isOpen: false,
        message: 'Fechado · $opening',
      );
    }

    return const StoreOrderAvailability(
      isOpen: null,
      message: 'Horário não confirmado · pedido indisponível',
    );
  }

  static String _durationLabel(int minutes) {
    if (minutes < 60) return '$minutes min';
    if (minutes < 1440) {
      final hours = minutes ~/ 60;
      final remainder = minutes % 60;
      return remainder == 0 ? '${hours}h' : '${hours}h ${remainder}min';
    }
    final days = minutes ~/ 1440;
    final remainingHours = (minutes % 1440) ~/ 60;
    return remainingHours == 0 ? '${days}d' : '${days}d ${remainingHours}h';
  }
}
