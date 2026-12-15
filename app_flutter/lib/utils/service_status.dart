const activeServiceStatuses = {
  'PAYMENT_AUTHORIZING',
  'PENDING',
  'OFFERED',
  'ACCEPTED',
  'MISSED_PICKUP',
  'ARRIVED',
  'IN_PROGRESS',
};

bool canCancelService(String status) => activeServiceStatuses.contains(status);

bool isActiveServiceStatus(String status) =>
    activeServiceStatuses.contains(status);

bool canRateCompletedRide({
  required String status,
  required String paymentStatus,
}) =>
    status == 'COMPLETED' && paymentStatus == 'PAID';

String? clientRideEndedMessage(String status) => switch (status) {
  'CANCELLED' => 'A corrida foi encerrada. Você já pode solicitar uma nova.',
  'EXPIRED' => 'A busca por motorista terminou. Solicite uma nova corrida.',
  _ => null,
};
