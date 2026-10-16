import 'dart:convert';

import 'package:http/http.dart' as http;

import '../constants/api_config.dart';
import '../utils/app_logger.dart';
import 'maps_service.dart' show TokenProvider;

/// Farmácia com distância calculada no backend (haversine).
class Pharmacy {
  final String id;
  final String name;
  final String address;
  final String? neighborhood;
  final String city;
  final String? zipCode;
  final String? phone;
  final String? website;
  final String? instagram;
  final String? logoUrl;
  final String? imageUrl;
  final double lat;
  final double lng;
  final double? distanceKm;
  final bool is24h;

  const Pharmacy({
    required this.id,
    required this.name,
    required this.address,
    this.neighborhood,
    required this.city,
    this.zipCode,
    this.phone,
    this.website,
    this.instagram,
    this.logoUrl,
    this.imageUrl,
    required this.lat,
    required this.lng,
    this.distanceKm,
    this.is24h = false,
  });

  factory Pharmacy.fromJson(Map<String, dynamic> json) => Pharmacy(
        id: json['id'] as String,
        name: json['name'] as String,
        address: json['address'] as String? ?? '',
        neighborhood: json['neighborhood'] as String?,
        city: json['city'] as String? ?? 'Imperatriz',
        zipCode: json['zipCode'] as String?,
        phone: json['phone'] as String?,
        website: json['website'] as String?,
        instagram: json['instagram'] as String?,
        logoUrl: json['logoUrl'] as String?,
        imageUrl: json['imageUrl'] as String?,
        lat: (json['lat'] as num).toDouble(),
        lng: (json['lng'] as num).toDouble(),
        distanceKm: (json['distanceKm'] as num?)?.toDouble(),
        is24h: json['is24h'] as bool? ?? false,
      );

  String get distanceLabel {
    final km = distanceKm;
    if (km == null) return '';
    if (km < 1) return '${(km * 1000).round()}m';
    return '${km.toStringAsFixed(1).replaceAll('.', ',')} km';
  }
}

/// Remédio do catálogo.
class Medicine {
  final String id;
  final String name;
  final String? dosage;
  final String category;

  const Medicine({
    required this.id,
    required this.name,
    this.dosage,
    required this.category,
  });

  factory Medicine.fromJson(Map<String, dynamic> json) => Medicine(
        id: json['id'] as String,
        name: json['name'] as String,
        dosage: json['dosage'] as String?,
        category: json['category'] as String? ?? 'geral',
      );
}

/// Farmácia + preço do remédio clicado + distância.
class MedicineOffer {
  final Pharmacy pharmacy;
  final double? price;

  const MedicineOffer({required this.pharmacy, this.price});

  String get priceLabel =>
      price == null ? 'Preço e disponibilidade a consultar' : 'R\$ ${price!.toStringAsFixed(2)}';
}

/// Cliente HTTP do módulo farmácia (`/pharmacies/*` no backend).
class PharmacyService {
  PharmacyService({http.Client? client, this.tokenProvider})
      : _client = client ?? http.Client();

  final http.Client _client;
  final TokenProvider? tokenProvider;

  Map<String, String>? get _auth {
    final token = tokenProvider?.call();
    if (token == null || token.isEmpty) return null;
    return {'Authorization': 'Bearer $token'};
  }

  /// Farmácias próximas ordenadas por distância.
  Future<List<Pharmacy>> nearby({
    required double lat,
    required double lng,
    double radiusKm = 30,
  }) async {
    final auth = _auth;
    if (auth == null) return [];
    try {
      final resp = await _client.get(
        Uri.parse('${ApiConfig.edgeApiBaseUrl}/pharmacies/nearby').replace(
          queryParameters: {
            'lat': '$lat',
            'lng': '$lng',
            'radiusKm': '$radiusKm',
          },
        ),
        headers: auth,
      );
      if (resp.statusCode != 200) return [];
      final data = jsonDecode(resp.body) as List;
      return data
          .map((e) => Pharmacy.fromJson(e as Map<String, dynamic>))
          .toList();
    } catch (e) {
      AppLogger.warn('PharmacyService', 'nearby falhou: $e');
      return [];
    }
  }

  /// Autocomplete de remédios.
  Future<List<Medicine>> searchMedicines(String q) async {
    final auth = _auth;
    if (auth == null || q.trim().length < 2) return [];
    try {
      final resp = await _client.get(
        Uri.parse(
          '${ApiConfig.edgeApiBaseUrl}/pharmacies/medicines',
        ).replace(queryParameters: {'q': q.trim()}),
        headers: auth,
      );
      if (resp.statusCode != 200) return [];
      final data = jsonDecode(resp.body) as List;
      return data
          .map((e) => Medicine.fromJson(e as Map<String, dynamic>))
          .toList();
    } catch (_) {
      return [];
    }
  }

  /// ⭐ Ao clicar no remédio: farmácias com estoque, por distância.
  Future<List<MedicineOffer>> pharmaciesForMedicine({
    required String medicineId,
    required double lat,
    required double lng,
    double radiusKm = 30,
  }) async {
    final auth = _auth;
    if (auth == null) return [];
    try {
      final resp = await _client.get(
        Uri.parse(
          '${ApiConfig.edgeApiBaseUrl}/pharmacies/medicines/$medicineId/nearby',
        ).replace(
          queryParameters: {
            'lat': '$lat',
            'lng': '$lng',
            'radiusKm': '$radiusKm',
          },
        ),
        headers: auth,
      );
      if (resp.statusCode != 200) return [];
      final data = jsonDecode(resp.body) as Map<String, dynamic>;
      final list = data['pharmacies'] as List? ?? const [];
      return list.map((e) {
        final m = e as Map<String, dynamic>;
        return MedicineOffer(
          pharmacy:
              Pharmacy.fromJson(m['pharmacy'] as Map<String, dynamic>),
          price: (m['price'] as num?)?.toDouble(),
        );
      }).toList();
    } catch (e) {
      AppLogger.warn('PharmacyService', 'pharmaciesForMedicine falhou: $e');
      return [];
    }
  }

  void dispose() => _client.close();
}
