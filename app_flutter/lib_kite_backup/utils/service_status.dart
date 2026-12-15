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

String? clientRideEndedMessage(String status) => switch (status) {
  'CANCELLED' => 'A corrida foi encerrada. Você já pode solicitar uma nova.',
  'EXPIRED' => 'A busca por motorista terminou. Solicite uma nova corrida.',
  _ => null,
};
