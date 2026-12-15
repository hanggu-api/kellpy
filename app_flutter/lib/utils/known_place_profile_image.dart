import '../constants/api_config.dart';

String? knownPlaceProfileImageUrl({String? placeId, String? name}) {
  const smilleFoodsId = '3bbfe186-65f1-4a6a-bd2a-a0498825171a';
  final normalizedName = name?.trim().toLowerCase();
  if (placeId != 'catalog:place:$smilleFoodsId' &&
      normalizedName != 'restaurante smille foods' &&
      normalizedName != 'smille foods') {
    return null;
  }
  return '${ApiConfig.edgeApiBaseUrl}/geo/places/menu/photo/smille_foods_profile.png';
}
