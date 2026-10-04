import 'dart:async';

import 'package:flutter/foundation.dart' show kIsWeb;
import 'package:flutter/material.dart';
import 'package:geolocator/geolocator.dart';
import 'package:http/http.dart' as http;
import 'dart:convert';
import '../constants/api_config.dart';

class LocationProvider with ChangeNotifier {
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

  final String? Function()? tokenProvider;
  LocationProvider({this.tokenProvider});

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

    // Geolocator Web does not implement getLastKnownPosition; use cached fixes
    // only on native platforms and request the browser's current GPS position.
    final lastKnown = kIsWeb ? null : await Geolocator.getLastKnownPosition();
    try {
      _position = await Geolocator.getCurrentPosition(
        locationSettings: const LocationSettings(
          accuracy: LocationAccuracy.high,
          distanceFilter: 0,
          timeLimit: Duration(seconds: 8),
        ),
      );
    } on TimeoutException {
      if (lastKnown == null || DateTime.now().difference(lastKnown.timestamp) > const Duration(minutes: 2)) {
        rethrow;
      }
      _position = lastKnown;
    } catch (_) {
      if (lastKnown == null || DateTime.now().difference(lastKnown.timestamp) > const Duration(minutes: 2)) {
        rethrow;
      }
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
      final token = tokenProvider?.call();
      if (token == null || token.isEmpty) throw Exception('Sessão expirada');
      final response = await http.post(
        Uri.parse('${ApiConfig.baseUrl}/providers/location'),
        headers: {'Content-Type': 'application/json', 'Authorization': 'Bearer $token'},
        body: jsonEncode({'lat': lat, 'lng': lng, 'heading': ?heading, 'speedKmh': ?speedKmh}),
      );
      if (response.statusCode < 200 || response.statusCode >= 300) throw Exception('Falha ao atualizar localização');
    } finally {
      _loading = false;
      notifyListeners();
    }
  }
}
