import 'dart:async';

import 'package:flutter/foundation.dart';

class StoreDirectoryClock {
  StoreDirectoryClock._();

  static final ValueNotifier<DateTime> now = ValueNotifier(DateTime.now());
  static Timer? _timer;

  static void start() {
    _timer ??= Timer.periodic(const Duration(minutes: 1), (_) {
      now.value = DateTime.now();
    });
  }
}
