import 'dart:convert';

import 'package:http/http.dart' as http;

import '../constants/api_config.dart';
import '../utils/app_logger.dart';
import '../utils/geo_distance.dart';
import 'maps_service.dart' show TokenProvider;

class PharmacyServiceException implements Exception {
  const PharmacyServiceException(this.message);

  final String message;

  @override
  String toString() => message;
}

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
    return formatDistanceMeters(km * 1000);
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

  String get priceLabel => price == null
      ? 'Preço e disponibilidade a consultar'
      : 'R\$ ${price!.toStringAsFixed(2)}';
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

  Future<Object?> _getJson(Uri uri, {required String operation}) async {
    final headers = _auth;
    if (headers == null) {
      throw const PharmacyServiceException(
        'Entre na sua conta para consultar farmácias.',
      );
    }

    late final http.Response response;
    try {
      response = await _client.get(uri, headers: headers);
    } catch (error, stack) {
      AppLogger.error(
        'PharmacyService',
        '$operation falhou antes da resposta HTTP.',
        error: error,
        stack: stack,
      );
      throw const PharmacyServiceException(
        'Não foi possível conectar ao serviço de farmácias. Tente novamente.',
      );
    }

    if (response.statusCode != 200) {
      AppLogger.error(
        'PharmacyService',
        '$operation retornou HTTP ${response.statusCode}.',
      );
      throw PharmacyServiceException(
        response.statusCode == 401
            ? 'Sua sessão expirou. Entre novamente.'
            : 'Não foi possível carregar os dados de farmácias. Tente novamente.',
      );
    }

    try {
      return jsonDecode(response.body);
    } on FormatException catch (error, stack) {
      AppLogger.error(
        'PharmacyService',
        '$operation retornou JSON inválido.',
        error: error,
        stack: stack,
      );
      throw const PharmacyServiceException(
        'O serviço de farmácias retornou dados inválidos.',
      );
    }
  }

  /// Farmácias próximas ordenadas por distância.
  Future<List<Pharmacy>> nearby({
    required double lat,
    required double lng,
    double radiusKm = 30,
  }) async {
    final data = await _getJson(
      Uri.parse('${ApiConfig.edgeApiBaseUrl}/pharmacies/nearby').replace(
        queryParameters: {
          'lat': '$lat',
          'lng': '$lng',
          'radiusKm': '$radiusKm',
        },
      ),
      operation: 'nearby',
    );
    if (data is! List) {
      throw const FormatException('Resposta de farmácias próximas inválida.');
    }
    return data.map((item) {
      if (item is! Map<String, dynamic>) {
        throw const FormatException('Farmácia inválida na resposta.');
      }
      return Pharmacy.fromJson(item);
    }).toList();
  }

  /// Autocomplete de remédios.
  Future<List<Medicine>> searchMedicines(String q) async {
    if (q.trim().length < 2) return [];
    final data = await _getJson(
      Uri.parse(
        '${ApiConfig.edgeApiBaseUrl}/pharmacies/medicines',
      ).replace(queryParameters: {'q': q.trim()}),
      operation: 'searchMedicines',
    );
    if (data is! List) {
      throw const FormatException('Resposta de medicamentos inválida.');
    }
    return data.map((item) {
      if (item is! Map<String, dynamic>) {
        throw const FormatException('Medicamento inválido na resposta.');
      }
      return Medicine.fromJson(item);
    }).toList();
  }

  /// ⭐ Ao clicar no remédio: farmácias com estoque, por distância.
  Future<List<MedicineOffer>> pharmaciesForMedicine({
    required String medicineId,
    required double lat,
    required double lng,
    double radiusKm = 30,
  }) async {
    final encodedMedicineId = Uri.encodeComponent(medicineId);
    final data = await _getJson(
      Uri.parse(
        '${ApiConfig.edgeApiBaseUrl}/pharmacies/medicines/$encodedMedicineId/nearby',
      ).replace(
        queryParameters: {
          'lat': '$lat',
          'lng': '$lng',
          'radiusKm': '$radiusKm',
        },
      ),
      operation: 'pharmaciesForMedicine',
    );
    if (data is! Map<String, dynamic> || data['pharmacies'] is! List) {
      throw const FormatException(
        'Resposta de ofertas de medicamentos inválida.',
      );
    }
    return (data['pharmacies'] as List).map((item) {
      if (item is! Map<String, dynamic> ||
          item['pharmacy'] is! Map<String, dynamic>) {
        throw const FormatException('Oferta de medicamento inválida.');
      }
      return MedicineOffer(
        pharmacy: Pharmacy.fromJson(item['pharmacy'] as Map<String, dynamic>),
        price: (item['price'] as num?)?.toDouble(),
      );
    }).toList();
  }

  void dispose() => _client.close();
}
