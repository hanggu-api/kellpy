bool hasPendingRideBalance({
  required double cancellationFee,
  required double cardBalance,
}) {
  return cancellationFee > 0 || cardBalance > 0;
}
