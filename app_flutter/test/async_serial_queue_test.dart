import 'dart:async';

import 'package:flutter_test/flutter_test.dart';
import 'package:flowai/utils/async_serial_queue.dart';

void main() {
  test('runs asynchronous operations in submission order', () async {
    final queue = AsyncSerialQueue();
    final firstOperationGate = Completer<void>();
    final events = <String>[];

    final first = queue.run(() async {
      events.add('first started');
      await firstOperationGate.future;
      events.add('first finished');
    });
    final second = queue.run(() async {
      events.add('second');
    });

    await Future<void>.delayed(Duration.zero);
    expect(events, ['first started']);

    firstOperationGate.complete();
    await Future.wait([first, second]);

    expect(events, ['first started', 'first finished', 'second']);
  });
}
