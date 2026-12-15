import 'package:flutter_test/flutter_test.dart';

import 'package:flowai/utils/infinite_pagination.dart';

void main() {
  group('InfiniteListWindow', () {
    test('shows four items initially and reveals eight at a time', () {
      final window = InfiniteListWindow();

      expect(window.countFor(20), 4);
      expect(window.revealNext(20), isTrue);
      expect(window.countFor(20), 12);
      expect(window.revealNext(20), isTrue);
      expect(window.countFor(20), 20);
      expect(window.revealNext(20), isFalse);
    });

    test('caps visible items to available data and resets to four', () {
      final window = InfiniteListWindow();

      expect(window.countFor(2), 2);
      expect(window.revealNext(10), isTrue);
      expect(window.countFor(10), 10);

      window.reset();

      expect(window.countFor(10), 4);
    });

    test('supports a larger initial window and page size', () {
      final window = InfiniteListWindow(initialCount: 12, pageSize: 12);

      expect(window.countFor(30), 12);
      expect(window.revealNext(30), isTrue);
      expect(window.countFor(30), 24);

      window.reset();

      expect(window.countFor(30), 12);
    });
  });
}
