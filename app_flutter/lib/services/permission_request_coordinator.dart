import 'dart:async';

class PermissionRequestCoordinator {
  PermissionRequestCoordinator._();

  static Future<void> _pendingRequest = Future<void>.value();

  static Future<T> run<T>(Future<T> Function() request) {
    final previousRequest = _pendingRequest;
    final release = Completer<void>();
    _pendingRequest = release.future;
    return _run(previousRequest, release, request);
  }

  static Future<T> _run<T>(
    Future<void> previousRequest,
    Completer<void> release,
    Future<T> Function() request,
  ) async {
    await previousRequest;
    try {
      return await request();
    } finally {
      release.complete();
    }
  }
}
