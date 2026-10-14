import 'dart:convert';

import 'package:shared_preferences/shared_preferences.dart';

class PendingPixRideDraft {
  const PendingPixRideDraft({
    required this.title,
    required this.category,
    required this.originAddress,
    required this.originLat,
    required this.originLng,
    required this.destAddress,
    required this.destLat,
    required this.destLng,
    required this.idempotencyKey,
    this.prepaymentId,
  });

  final String title;
  final String category;
  final String originAddress;
  final double originLat;
  final double originLng;
  final String destAddress;
  final double destLat;
  final double destLng;
  final String idempotencyKey;
  final String? prepaymentId;

  PendingPixRideDraft withPrepaymentId(String value) => PendingPixRideDraft(
    title: title,
    category: category,
    originAddress: originAddress,
    originLat: originLat,
    originLng: originLng,
    destAddress: destAddress,
    destLat: destLat,
    destLng: destLng,
    idempotencyKey: idempotencyKey,
    prepaymentId: value,
  );

  Map<String, dynamic> toJson() => {
    'title': title,
    'category': category,
    'originAddress': originAddress,
    'originLat': originLat,
    'originLng': originLng,
    'destAddress': destAddress,
    'destLat': destLat,
    'destLng': destLng,
    'idempotencyKey': idempotencyKey,
    'prepaymentId': prepaymentId,
  };

  static PendingPixRideDraft? fromJson(Object? value) {
    if (value is! Map<String, dynamic>) return null;
    final originLat = value['originLat'];
    final originLng = value['originLng'];
    final destLat = value['destLat'];
    final destLng = value['destLng'];
    if (originLat is! num ||
        originLng is! num ||
        destLat is! num ||
        destLng is! num) {
      return null;
    }

    final title = value['title'];
    final category = value['category'];
    final originAddress = value['originAddress'];
    final destAddress = value['destAddress'];
    final idempotencyKey = value['idempotencyKey'];
    final prepaymentId = value['prepaymentId'];
    if (title is! String ||
        category is! String ||
        originAddress is! String ||
        destAddress is! String ||
        idempotencyKey is! String ||
        (prepaymentId != null && prepaymentId is! String)) {
      return null;
    }

    return PendingPixRideDraft(
      title: title,
      category: category,
      originAddress: originAddress,
      originLat: originLat.toDouble(),
      originLng: originLng.toDouble(),
      destAddress: destAddress,
      destLat: destLat.toDouble(),
      destLng: destLng.toDouble(),
      idempotencyKey: idempotencyKey,
      prepaymentId: prepaymentId as String?,
    );
  }
}

class PendingPixRideStorage {
  static const _key = 'pending_pix_ride_draft';

  static Future<void> save(PendingPixRideDraft draft) async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.setString(_key, jsonEncode(draft.toJson()));
  }

  static Future<PendingPixRideDraft?> read() async {
    final prefs = await SharedPreferences.getInstance();
    final encoded = prefs.getString(_key);
    if (encoded == null) return null;

    try {
      final decoded = jsonDecode(encoded);
      final draft = PendingPixRideDraft.fromJson(decoded);
      if (draft == null) await clear();
      return draft;
    } on FormatException {
      await clear();
      return null;
    }
  }

  static Future<void> clear() async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.remove(_key);
  }
}
