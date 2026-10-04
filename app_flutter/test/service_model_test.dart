import 'package:flutter_test/flutter_test.dart';
import 'package:flowai/models/service_model.dart';

void main() {
  final epoch = DateTime.fromMillisecondsSinceEpoch(0, isUtc: true);

  test('falls back safely when required ride timestamps are missing or invalid', () {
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
}
