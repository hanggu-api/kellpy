import '../constants/api_config.dart';
import '../models/store.dart';

String? resolveStoreImageUrl(String? value) {
  final trimmed = value?.trim();
  if (trimmed == null || trimmed.isEmpty) return null;
  final uri = Uri.tryParse(trimmed);
  if (uri == null) return null;
  return uri.hasScheme
      ? uri.toString()
      : Uri.parse(ApiConfig.baseUrl).resolve(trimmed).toString();
}

String? storeCardImageAsset(StoreData store) {
  final identity = '${store.slug} ${store.name}'.toLowerCase().replaceAll(
    RegExp(r'[^a-z0-9]+'),
    ' ',
  );
  if (identity.contains('smille')) return 'assets/icon/icone2/smille.webp';
  if (identity.contains('vitta farma')) return 'assets/icon/icone2/vittafarma.webp';
  return null;
}
