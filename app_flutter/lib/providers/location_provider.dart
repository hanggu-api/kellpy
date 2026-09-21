import 'dart:async';

import 'package:flutter/material.dart';
import 'package:geolocator/geolocator.dart';
import 'dart:convert';
import 'package:http/http.dart' as http;
import '../constants/api_config.dart';

class LocationProvider with ChangeNotifier {
  final String? Function()? tokenProvider;
  Position? _position;
  bool _loading = false;
  bool _disposed = false;

  @override
  void notifyListeners() { if (!_disposed) super.notifyListeners(); }

  @override
  void dispose() { _disposed = true; super.dispose(); }
  String? _error;

  Position? get position => _position;
  bool get loading => _loading;
  String? get error => _error;

  LocationProvider({this.tokenProvider});

  Map<String, String> get _headers => {
    'Content-Type': 'application/json',
    if (tokenProvider != null && tokenProvider!() != null)
      'Authorization': 'Bearer ${tokenProvider!()}',
  };

  Future<Position> getCurrentPosition() async {
    final serviceEnabled = await Geolocator.isLocationServiceEnabled();
    if (!serviceEnabled) {
      throw Exception('Localização desativada');
    }

    var permission = await Geolocator.checkPermission();
    if (permission == LocationPermission.denied) {
      permission = await Geolocator.requestPermission();
      if (permission == LocationPermission.denied) {
        throw Exception('Permissão de localização negada');
      }
    }

    if (permission == LocationPermission.deniedForever) {
      throw Exception('Permissão negada permanentemente');
    }

    // Use the cached fix when GPS needs time to obtain a fresh reading.
    final lastKnown = await Geolocator.getLastKnownPosition();
    try {
      _position = await Geolocator.getCurrentPosition(
        locationSettings: const LocationSettings(
          accuracy: LocationAccuracy.high,
          distanceFilter: 0,
          timeLimit: Duration(seconds: 8),
        ),
      );
    } on TimeoutException {
      if (lastKnown == null || DateTime.now().difference(lastKnown.timestamp) > const Duration(minutes: 2)) rethrow;
      _position = lastKnown;
    } catch (_) {
      if (lastKnown == null || DateTime.now().difference(lastKnown.timestamp) > const Duration(minutes: 2)) rethrow;
      _position = lastKnown;
    }
    notifyListeners();
    return _position!;
  }

  Future<void> updateLocation(double lat, double lng) =>
      updateProviderLocation(lat: lat, lng: lng);

  Future<void> updateProviderLocation({
    required double lat,
    required double lng,
    double? heading,
    double? speedKmh,
  }) async {
    _loading = true;
    notifyListeners();

    try {
      final resp = await http.post(
        Uri.parse('${ApiConfig.baseUrl}/providers/location'),
        headers: _headers,
        body: jsonEncode({
          'lat': lat,
          'lng': lng,
          if (heading != null) 'heading': heading,
          if (speedKmh != null) 'speedKmh': speedKmh,
        }),
      );

      if (resp.statusCode != 201 && resp.statusCode != 200) {
        throw Exception(
          jsonDecode(resp.body)['error'] ?? 'Erro ao atualizar localização',
        );
      }
    } finally {
      _loading = false;
      notifyListeners();
    }
  }
}
