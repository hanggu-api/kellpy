abstract final class InfinitePagination {
  static const initialPageSize = 4;
  static const nextPageSize = 8;
}

class InfiniteListWindow {
  InfiniteListWindow({
    this.initialCount = InfinitePagination.initialPageSize,
    this.pageSize = InfinitePagination.nextPageSize,
  }) : _visibleCount = initialCount;

  final int initialCount;
  final int pageSize;
  int _visibleCount;

  int countFor(int totalItems) => _visibleCount.clamp(0, totalItems);

  void reset() {
    _visibleCount = initialCount;
  }

  bool revealNext(int totalItems) {
    if (_visibleCount >= totalItems) return false;
    _visibleCount = (_visibleCount + pageSize).clamp(0, totalItems);
    return true;
  }
}
