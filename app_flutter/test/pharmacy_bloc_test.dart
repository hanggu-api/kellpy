import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'package:flowai/blocs/pharmacy/pharmacy_bloc.dart';
import 'package:flowai/blocs/pharmacy/pharmacy_event.dart';
import 'package:flowai/blocs/pharmacy/pharmacy_state.dart';
import 'package:flowai/services/store_service.dart';

void main() {
  StoreService serviceFor(
    Future<http.Response> Function(http.Request) handler,
  ) {
    return StoreService(
      client: MockClient(handler),
      tokenProvider: () => 'test-token',
    );
  }

  test(
    'emits loading and empty when pharmacy search has no products',
    () async {
      final service = serviceFor(
        (_) async => http.Response(
          '{"products":[],"hasMore":false,"nextOffset":0}',
          200,
        ),
      );
      final bloc = PharmacyBloc(storeService: service);
      addTearDown(() async {
        await bloc.close();
        service.dispose();
      });

      final states = <PharmacyState>[];
      final subscription = bloc.stream.listen(states.add);
      addTearDown(subscription.cancel);

      bloc.add(
        const SearchPharmacyProducts(
          query: 'dipirona',
          latitude: -5.52,
          longitude: -47.47,
        ),
      );
      await bloc.stream.firstWhere((state) => state is PharmacyEmpty);

      expect(states, [isA<PharmacyLoading>(), isA<PharmacyEmpty>()]);
    },
  );

  test('emits failure when pharmacy search API fails', () async {
    final service = serviceFor((_) async => http.Response('unavailable', 503));
    final bloc = PharmacyBloc(storeService: service);
    addTearDown(() async {
      await bloc.close();
      service.dispose();
    });

    bloc.add(
      const SearchPharmacyProducts(
        query: 'dipirona',
        latitude: -5.52,
        longitude: -47.47,
      ),
    );
    final state = await bloc.stream.firstWhere(
      (state) => state is PharmacyFailure,
    );

    expect(state, isA<PharmacyFailure>());
  });

  test('ignores pagination before an initial search', () async {
    var requests = 0;
    final service = serviceFor((_) async {
      requests++;
      return http.Response(
        '{"products":[],"hasMore":false,"nextOffset":0}',
        200,
      );
    });
    final bloc = PharmacyBloc(storeService: service);
    addTearDown(() async {
      await bloc.close();
      service.dispose();
    });

    bloc.add(const LoadMorePharmacyProducts());
    await Future<void>.delayed(Duration.zero);

    expect(requests, 0);
    expect(bloc.state, isA<PharmacyInitial>());
  });

  test('loads nearby pharmacies and filters non-pharmacy stores', () async {
    SharedPreferences.setMockInitialValues({});
    final service = serviceFor(
      (_) async => http.Response(
        jsonEncode([
          {
            'id': 'pharmacy-1',
            'slug': 'farmacia-centro',
            'name': 'Farmácia Centro',
            'type': 'pharmacy',
            'status': 'active',
            'distanceKm': 1.2,
            'location': {
              'address': 'Rua Central',
              'neighborhood': 'Centro',
              'city': 'Imperatriz',
              'state': 'MA',
            },
          },
          {
            'id': 'market-1',
            'slug': 'mercado-centro',
            'name': 'Mercado Centro',
            'type': 'supermarket',
            'status': 'active',
            'distanceKm': 1.4,
            'location': {
              'address': 'Rua Central',
              'neighborhood': 'Centro',
              'city': 'Imperatriz',
              'state': 'MA',
            },
          },
        ]),
        200,
      ),
    );
    final bloc = PharmacyBloc(storeService: service);
    addTearDown(() async {
      await bloc.close();
      service.dispose();
    });

    bloc.add(const LoadNearbyPharmacies(latitude: -5.52, longitude: -47.47));
    final state =
        await bloc.stream.firstWhere((state) => state is NearbyPharmaciesLoaded)
            as NearbyPharmaciesLoaded;

    expect(state.pharmacies, hasLength(1));
    expect(state.pharmacies.single.name, 'Farmácia Centro');
  });
}
