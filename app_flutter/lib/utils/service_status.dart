const cancellableServiceStatuses = {
  'PAYMENT_AUTHORIZING',
  'PENDING',
  'OFFERED',
  'ACCEPTED',
  'MISSED_PICKUP',
  'ARRIVED',
  'IN_PROGRESS',
};

bool canCancelService(String status) =>
    cancellableServiceStatuses.contains(status);
