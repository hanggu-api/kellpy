import 'package:flutter_test/flutter_test.dart';
import 'package:flowai/models/service_model.dart';

void main() {
  final epoch = DateTime.fromMillisecondsSinceEpoch(0, isUtc: true);

  test(
    'falls back safely when required ride timestamps are missing or invalid',
    () {
      final request = ServiceRequest.fromJson({
        'id': 'ride-1',
        'clientId': 'client-1',
        'title': 'Viagem',
        'category': 'carro',
        'originLat': -7.1,
        'originLng': -48.2,
        'originAddress': 'Origem',
        'status': 'IN_PROGRESS',
        'createdAt': null,
        'updatedAt': 'not-a-date',
      });

      expect(request.createdAt, epoch);
      expect(request.updatedAt, epoch);
    },
  );

  test('makes the boarding PIN visible only after the driver arrives', () {
    for (final status in [
      'PENDING',
      'ACCEPTED',
      'MISSED_PICKUP',
      'ARRIVED',
      'IN_PROGRESS',
      'COMPLETED',
    ]) {
      final request = ServiceRequest.fromJson({
        'id': 'ride-1',
        'clientId': 'client-1',
        'title': 'Viagem',
        'category': 'carro',
        'originLat': -7.1,
        'originLng': -48.2,
        'originAddress': 'Origem',
        'status': status,
        'startPin': '4815',
        'createdAt': epoch.toIso8601String(),
        'updatedAt': epoch.toIso8601String(),
      });

      expect(request.canShowStartPin, status == 'ARRIVED', reason: status);
    }
  });

  test('does not show an empty boarding PIN after the driver arrives', () {
    final request = ServiceRequest.fromJson({
      'id': 'ride-1',
      'clientId': 'client-1',
      'title': 'Viagem',
      'category': 'carro',
      'originLat': -7.1,
      'originLng': -48.2,
      'originAddress': 'Origem',
      'status': 'ARRIVED',
      'startPin': '',
      'createdAt': epoch.toIso8601String(),
      'updatedAt': epoch.toIso8601String(),
    });

    expect(request.canShowStartPin, isFalse);
  });

  test('reads the early-dropoff request type from a ride response', () {
    final request = ServiceRequest.fromJson({
      'id': 'ride-1',
      'clientId': 'client-1',
      'title': 'Viagem',
      'category': 'carro',
      'originLat': -7.1,
      'originLng': -48.2,
      'originAddress': 'Origem',
      'status': 'IN_PROGRESS',
      'createdAt': epoch.toIso8601String(),
      'updatedAt': epoch.toIso8601String(),
      'cancellationProposal': {
        'id': 'proposal-1',
        'status': 'PROVIDER_APPROVAL_PENDING',
        'reason': 'Passageiro Solicitou Desembarque Antecipado',
        'amountCents': 4100,
        'requestType': 'EARLY_DROPOFF',
      },
    });

    expect(request.cancellationProposal?.requestType, 'EARLY_DROPOFF');
  });

  test('reads the cancellation policy snapshot for the ride', () {
    final request = ServiceRequest.fromJson({
      'id': 'ride-1',
      'clientId': 'client-1',
      'title': 'Viagem',
      'category': 'carro',
      'originLat': -7.1,
      'originLng': -48.2,
      'originAddress': 'Origem',
      'status': 'ACCEPTED',
      'createdAt': epoch.toIso8601String(),
      'updatedAt': epoch.toIso8601String(),
      'cancellationPolicySnapshot':
          '{"movementThresholdM":750,"movementFeeCents":0,'
          '"movementFeePercent":35,"stationaryWaitSeconds":240,'
          '"movingWaitSeconds":300,"arrivalFeePercent":10,'
          '"noShowFeePercent":80}',
    });

    expect(request.cancellationPolicy, isNotNull);
    expect(request.cancellationPolicy!.movementThresholdM, 750);
    expect(request.cancellationPolicy!.movementFeePercent, 35);
    expect(request.cancellationPolicy!.arrivalFeePercent, 10);
  });

  test('reads the no-show reason on a requeued ride', () {
    final request = ServiceRequest.fromJson({
      'id': 'ride-1',
      'clientId': 'client-1',
      'title': 'Viagem',
      'category': 'carro',
      'originLat': -7.1,
      'originLng': -48.2,
      'originAddress': 'Origem',
      'status': 'PENDING',
      'cancellationFee': 42.5,
      'cancellationReason': 'Passageiro ausente confirmado por GPS',
      'createdAt': epoch.toIso8601String(),
      'updatedAt': epoch.toIso8601String(),
    });

    expect(request.cancellationReason, 'Passageiro ausente confirmado por GPS');
    expect(request.cancellationFee, 42.5);
  });

  test('shows free cancellation below 500 m and the fee at 500 m', () {
    final request = ServiceRequest.fromJson({
      'id': 'ride-1',
      'clientId': 'client-1',
      'title': 'Viagem',
      'category': 'carro',
      'originLat': -7.1,
      'originLng': -48.2,
      'originAddress': 'Origem',
      'status': 'ACCEPTED',
      'finalAmount': 8.0,
      'driverDistanceM': 499,
      'createdAt': epoch.toIso8601String(),
      'updatedAt': epoch.toIso8601String(),
      'cancellationPolicySnapshot':
          '{"movementThresholdM":500,"movementFeeCents":0,'
          '"movementFeePercent":50,"stationaryWaitSeconds":240,'
          '"movingWaitSeconds":300,"arrivalFeePercent":10,'
          '"noShowFeePercent":80}',
    });

    expect(request.cancellationFeeLabel, 'Cancelamento grátis');
    expect(request.cancellationFeePreview, isNull);

    final thresholdRide = request.copyWith(driverDistanceM: 500);
    expect(thresholdRide.cancellationFeeLabel, 'Taxa de cancelamento');
    expect(thresholdRide.cancellationFeePreview, 4.0);
  });

  test('ignores malformed cancellation policy snapshots', () {
    final request = ServiceRequest.fromJson({
      'id': 'ride-1',
      'clientId': 'client-1',
      'title': 'Viagem',
      'category': 'carro',
      'originLat': -7.1,
      'originLng': -48.2,
      'originAddress': 'Origem',
      'status': 'ACCEPTED',
      'createdAt': epoch.toIso8601String(),
      'updatedAt': epoch.toIso8601String(),
      'cancellationPolicySnapshot':
          '{"movementThresholdM":750,"movementFeeCents":100,'
          '"movementFeePercent":35,"stationaryWaitSeconds":240,'
          '"movingWaitSeconds":300,"arrivalFeePercent":10,'
          '"noShowFeePercent":80}',
    });

    expect(request.cancellationPolicy, isNull);
  });

  test('falls back safely when a service offer timestamp is invalid', () {
    final offer = ServiceOffer.fromJson({
      'id': 'offer-1',
      'serviceRequestId': 'ride-1',
      'providerId': 'provider-1',
      'price': 20,
      'status': 'PENDING',
      'createdAt': 'not-a-date',
    });

    expect(offer.createdAt, epoch);
  });

  test('reads assigned driver and vehicle details from a service response', () {
    final request = ServiceRequest.fromJson({
      'id': 'ride-1',
      'clientId': 'client-1',
      'title': 'Viagem',
      'category': 'carro',
      'originLat': -7.1,
      'originLng': -48.2,
      'originAddress': 'Origem',
      'status': 'COMPLETED',
      'createdAt': epoch.toIso8601String(),
      'updatedAt': epoch.toIso8601String(),
      'assignedDriver': {
        'id': 'driver-1',
        'name': 'Maria',
        'vehicleType': 'carro',
        'vehicleBrand': 'Toyota',
        'vehicleModel': 'Corolla',
        'vehicleColor': 'Prata',
        'vehicleYear': '2024',
        'vehiclePlate': 'ABC1D23',
        'heading': 135,
      },
    });

    expect(request.assignedDriver?.vehicleBrand, 'Toyota');
    expect(request.assignedDriver?.vehicleModel, 'Corolla');
    expect(request.assignedDriver?.vehicleColor, 'Prata');
    expect(request.assignedDriver?.vehicleYear, '2024');
    expect(request.assignedDriver?.vehiclePlate, 'ABC1D23');
    expect(request.assignedDriver?.heading, 135);
  });

  test('uses the arrived driver GPS position for the pickup photo', () {
    final request = ServiceRequest.fromJson({
      'id': 'ride-1',
      'clientId': 'client-1',
      'title': 'Viagem',
      'category': 'carro',
      'originLat': -7.1,
      'originLng': -48.2,
      'originAddress': 'Origem',
      'status': 'ARRIVED',
      'createdAt': epoch.toIso8601String(),
      'updatedAt': epoch.toIso8601String(),
      'assignedDriver': {
        'id': 'driver-1',
        'name': 'Maria',
        'vehicleType': 'carro',
        'lat': -7.2,
        'lng': -48.3,
      },
    });

    expect(request.pickupPhotoLocation.lat, -7.2);
    expect(request.pickupPhotoLocation.lng, -48.3);
  });

  test(
    'falls back to the pickup coordinates when driver GPS is unavailable',
    () {
      final request = ServiceRequest.fromJson({
        'id': 'ride-1',
        'clientId': 'client-1',
        'title': 'Viagem',
        'category': 'carro',
        'originLat': -7.1,
        'originLng': -48.2,
        'originAddress': 'Origem',
        'status': 'ARRIVED',
        'createdAt': epoch.toIso8601String(),
        'updatedAt': epoch.toIso8601String(),
        'assignedDriver': {
          'id': 'driver-1',
          'name': 'Maria',
          'vehicleType': 'carro',
        },
      });

      expect(request.pickupPhotoLocation.lat, -7.1);
      expect(request.pickupPhotoLocation.lng, -48.2);
    },
  );
}
