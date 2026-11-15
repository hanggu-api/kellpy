enum WaitingTimePhase { free, finalThirtySeconds, expired }

WaitingTimePhase waitingTimePhase(Duration remaining) {
  if (remaining <= Duration.zero) return WaitingTimePhase.expired;
  if (remaining <= const Duration(seconds: 30)) {
    return WaitingTimePhase.finalThirtySeconds;
  }
  return WaitingTimePhase.free;
}
