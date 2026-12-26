import '../services/maps_service.dart';

Map<String, dynamic> _storeJsonMap(dynamic value) =>
    value is Map ? Map<String, dynamic>.from(value) : <String, dynamic>{};

String? _storeOptionalString(dynamic value) {
  if (value is! String || value.trim().isEmpty) return null;
  return value.trim();
}

bool _storeBool(dynamic value, {bool fallback = false}) {
  if (value is bool) return value;
  if (value is num) return value == 1;
  return fallback;
}

List<String> _storeSearchFields(dynamic value) {
  final fields = value is List
      ? value.whereType<String>()
      : value is String
      ? value.split(',')
      : const <String>[];
  const allowedFields = ['name', 'description', 'category'];
  final selected = allowedFields
      .where((field) => fields.map((item) => item.trim()).contains(field))
      .toList(growable: false);
  return selected.isEmpty ? allowedFields : selected;
}

List<String> _storeStringList(dynamic value) => value is List
    ? value.whereType<String>().toList(growable: false)
    : const <String>[];

bool? _storeNullableBool(dynamic value) {
  if (value == null) return null;
  if (value is bool) return value;
  if (value is num) return value == 1;
  if (value is String) {
    if (value == '1' || value.toLowerCase() == 'true') return true;
    if (value == '0' || value.toLowerCase() == 'false') return false;
  }
  return null;
}

List<String> _storeOpeningHours(dynamic value) {
  final values = value is List
      ? value.whereType<String>()
      : value is String
      ? [value]
      : const <String>[];
  return values
      .expand((hours) => hours.split(';'))
      .map((hours) => hours.trim())
      .where((hours) => hours.isNotEmpty)
      .toList(growable: false);
}

class StoreLocation {
  const StoreLocation({
    required this.lat,
    required this.lng,
    required this.address,
    this.neighborhood,
    this.city,
    this.state,
    this.phone,
    this.whatsapp,
    this.website,
    this.instagram,
    this.facebook,
  });

  final double? lat;
  final double? lng;
  final String address;
  final String? neighborhood;
  final String? city;
  final String? state;
  final String? phone;
  final String? whatsapp;
  final String? website;
  final String? instagram;
  final String? facebook;

  factory StoreLocation.fromJson(Map<String, dynamic> json) => StoreLocation(
    lat: (json['lat'] as num?)?.toDouble(),
    lng: (json['lng'] as num?)?.toDouble(),
    address: json['address'] as String? ?? '',
    neighborhood: _storeOptionalString(json['neighborhood']),
    city: _storeOptionalString(json['city']),
    state: _storeOptionalString(json['state']),
    phone: _storeOptionalString(json['phone']),
    whatsapp: _storeOptionalString(json['whatsapp']),
    website: _storeOptionalString(json['website']),
    instagram: _storeOptionalString(json['instagram']),
    facebook: _storeOptionalString(json['facebook']),
  );
}

class StoreCategory {
  const StoreCategory({
    required this.id,
    required this.name,
    required this.slug,
    this.order = 0,
    this.active = true,
    this.productCount = 0,
    this.imageUrl,
    this.imageCredit,
    this.imageLicense,
    this.imageLicenseUrl,
    this.imageSourceUrl,
    this.isUploadedImage = false,
  });

  final String id;
  final String name;
  final String slug;
  final int order;
  final bool active;
  final int productCount;
  final String? imageUrl;
  final String? imageCredit;
  final String? imageLicense;
  final String? imageLicenseUrl;
  final String? imageSourceUrl;
  final bool isUploadedImage;

  StoreCategory copyWith({int? order}) => StoreCategory(
    id: id,
    name: name,
    slug: slug,
    order: order ?? this.order,
    active: active,
    productCount: productCount,
    imageUrl: imageUrl,
    imageCredit: imageCredit,
    imageLicense: imageLicense,
    imageLicenseUrl: imageLicenseUrl,
    imageSourceUrl: imageSourceUrl,
    isUploadedImage: isUploadedImage,
  );

  factory StoreCategory.fromJson(Map<String, dynamic> json) => StoreCategory(
    id: json['id'] as String? ?? '',
    name: json['name'] as String? ?? '',
    slug: json['slug'] as String? ?? '',
    order: (json['order'] as num?)?.toInt() ?? 0,
    active: _storeBool(json['active'], fallback: true),
    productCount: (json['productCount'] as num?)?.toInt() ?? 0,
    imageUrl: _storeOptionalString(json['imageUrl']),
    imageCredit: _storeOptionalString(json['imageCredit']),
    imageLicense: _storeOptionalString(json['imageLicense']),
    imageLicenseUrl: _storeOptionalString(json['imageLicenseUrl']),
    imageSourceUrl: _storeOptionalString(json['imageSourceUrl']),
    isUploadedImage: _storeBool(json['isUploadedImage']),
  );
}

class StoreProduct {
  const StoreProduct({
    required this.id,
    required this.name,
    required this.priceCents,
    this.description = '',
    this.imageUrl,
    this.promotionId,
    this.promotionName,
    this.promotionEndsAt,
    this.featured = false,
    this.categoryId,
    this.category,
    this.active = true,
    this.trackInventory = false,
    this.stockQuantity = 0,
    this.compareAtPriceCents,
    this.ratingAvg,
    this.ratingCount = 0,
    this.variants = const [],
    this.media = const [],
  });

  final String id;
  final String name;
  final String description;
  final int priceCents;
  final String? imageUrl;
  final String? promotionId;
  final String? promotionName;
  final DateTime? promotionEndsAt;
  final bool featured;
  final String? categoryId;
  final String? category;
  final bool active;
  final bool trackInventory;
  final int stockQuantity;
  final int? compareAtPriceCents;
  final double? ratingAvg;
  final int ratingCount;
  final List<StoreProductVariant> variants;
  final List<StoreProductMedia> media;

  factory StoreProduct.fromJson(Map<String, dynamic> json) {
    final categoryJson = _storeJsonMap(json['category']);
    return StoreProduct(
      id: json['id'] as String? ?? '',
      name: json['name'] as String? ?? '',
      description: json['description'] as String? ?? '',
      priceCents: (json['priceCents'] as num?)?.toInt() ?? 0,
      imageUrl: _storeOptionalString(json['imageUrl']),
      promotionId: _storeOptionalString(json['promotionId']),
      promotionName: _storeOptionalString(json['promotionName']),
      promotionEndsAt: DateTime.tryParse(
        json['promotionEndsAt'] as String? ?? '',
      ),
      featured: _storeBool(json['featured']),
      categoryId: _storeOptionalString(json['categoryId']),
      category:
          _storeOptionalString(json['category']) ??
          _storeOptionalString(categoryJson['name']),
      active: _storeBool(json['active'], fallback: true),
      trackInventory: _storeBool(json['trackInventory']),
      stockQuantity: (json['stockQuantity'] as num?)?.toInt() ?? 0,
      compareAtPriceCents: (json['compareAtPriceCents'] as num?)?.toInt(),
      ratingAvg: (json['ratingAvg'] as num?)?.toDouble(),
      ratingCount: (json['ratingCount'] as num?)?.toInt() ?? 0,
      variants: (json['variants'] as List? ?? const [])
          .whereType<Map>()
          .map(
            (item) =>
                StoreProductVariant.fromJson(Map<String, dynamic>.from(item)),
          )
          .toList(growable: false),
      media: (json['media'] as List? ?? const [])
          .whereType<Map>()
          .map(
            (item) =>
                StoreProductMedia.fromJson(Map<String, dynamic>.from(item)),
          )
          .toList(growable: false),
    );
  }
}

class StoreProductMedia {
  const StoreProductMedia({
    required this.id,
    required this.mediaType,
    required this.url,
    this.contentType,
    this.sizeBytes,
    this.durationMs,
    this.position = 0,
  });

  final String id;
  final String mediaType;
  final String url;
  final String? contentType;
  final int? sizeBytes;
  final int? durationMs;
  final int position;

  bool get isVideo => mediaType == 'VIDEO';

  factory StoreProductMedia.fromJson(Map<String, dynamic> json) =>
      StoreProductMedia(
        id: json['id'] as String? ?? '',
        mediaType: json['mediaType'] as String? ?? 'IMAGE',
        url: json['url'] as String? ?? '',
        contentType: _storeOptionalString(json['contentType']),
        sizeBytes: (json['sizeBytes'] as num?)?.toInt(),
        durationMs: (json['durationMs'] as num?)?.toInt(),
        position: (json['position'] as num?)?.toInt() ?? 0,
      );
}

class StoreProductVariant {
  const StoreProductVariant({
    required this.id,
    required this.name,
    this.sku,
    this.priceCents,
    this.stockQuantity = 0,
    this.active = true,
  });

  final String id;
  final String name;
  final String? sku;
  final int? priceCents;
  final int stockQuantity;
  final bool active;

  factory StoreProductVariant.fromJson(Map<String, dynamic> json) =>
      StoreProductVariant(
        id: json['id'] as String? ?? '',
        name: json['name'] as String? ?? '',
        sku: _storeOptionalString(json['sku']),
        priceCents: (json['priceCents'] as num?)?.toInt(),
        stockQuantity: (json['stockQuantity'] as num?)?.toInt() ?? 0,
        active: _storeBool(json['active'], fallback: true),
      );
}

class StoreProfessional {
  const StoreProfessional({
    required this.id,
    required this.name,
    required this.role,
    this.bio,
    this.photoUrl,
  });

  final String id;
  final String name;
  final String role;
  final String? bio;
  final String? photoUrl;

  factory StoreProfessional.fromJson(Map<String, dynamic> json) =>
      StoreProfessional(
        id: json['id'] as String? ?? '',
        name: json['name'] as String? ?? '',
        role: json['role'] as String? ?? '',
        bio: _storeOptionalString(json['bio']),
        photoUrl: _storeOptionalString(json['photoUrl']),
      );
}

class StoreOffering {
  const StoreOffering({
    required this.id,
    required this.name,
    required this.priceCents,
    this.description = '',
    this.durationMinutes = 30,
    this.professionalId,
    this.professional,
  });

  final String id;
  final String name;
  final String description;
  final int priceCents;
  final int durationMinutes;
  final String? professionalId;
  final StoreProfessional? professional;

  factory StoreOffering.fromJson(Map<String, dynamic> json) {
    final professionalJson = json['professional'];
    final professionalName = _storeOptionalString(json['professionalName']);
    final professionalRole = _storeOptionalString(json['professionalRole']);
    return StoreOffering(
      id: json['id'] as String? ?? '',
      name: json['name'] as String? ?? '',
      description: json['description'] as String? ?? '',
      priceCents: (json['priceCents'] as num?)?.toInt() ?? 0,
      durationMinutes: (json['durationMinutes'] as num?)?.toInt() ?? 30,
      professionalId: _storeOptionalString(json['professionalId']),
      professional: professionalJson is Map
          ? StoreProfessional.fromJson(
              Map<String, dynamic>.from(professionalJson),
            )
          : professionalName == null
          ? null
          : StoreProfessional(
              id: json['professionalId'] as String? ?? '',
              name: professionalName,
              role: professionalRole ?? '',
            ),
    );
  }
}

class StoreAvailabilitySlot {
  const StoreAvailabilitySlot({
    required this.id,
    required this.date,
    required this.startTime,
    required this.endTime,
    this.status = 'AVAILABLE',
    this.professionalId,
    this.serviceId,
    this.professional,
    this.serviceName,
  });

  final String id;
  final DateTime? date;
  final String startTime;
  final String endTime;
  final String status;
  final String? professionalId;
  final String? serviceId;
  final StoreProfessional? professional;
  final String? serviceName;

  factory StoreAvailabilitySlot.fromJson(Map<String, dynamic> json) {
    final professionalJson = json['professional'];
    final serviceJson = _storeJsonMap(json['service']);
    final professionalName = _storeOptionalString(json['professionalName']);
    final professionalRole = _storeOptionalString(json['professionalRole']);
    return StoreAvailabilitySlot(
      id: json['id'] as String? ?? '',
      date: DateTime.tryParse(json['date'] as String? ?? ''),
      startTime: json['startTime'] as String? ?? '',
      endTime: json['endTime'] as String? ?? '',
      status: json['status'] as String? ?? 'AVAILABLE',
      professionalId: _storeOptionalString(json['professionalId']),
      serviceId: _storeOptionalString(json['serviceId']),
      professional: professionalJson is Map
          ? StoreProfessional.fromJson(
              Map<String, dynamic>.from(professionalJson),
            )
          : professionalName == null
          ? null
          : StoreProfessional(
              id: json['professionalId'] as String? ?? '',
              name: professionalName,
              role: professionalRole ?? '',
            ),
      serviceName:
          _storeOptionalString(json['serviceName']) ??
          _storeOptionalString(serviceJson['name']),
    );
  }
}

class StoreAppointment {
  const StoreAppointment({
    required this.id,
    required this.storeId,
    required this.storeName,
    required this.serviceName,
    required this.date,
    required this.startTime,
    required this.endTime,
    required this.status,
    this.professionalName,
    this.customerName,
    this.customerPhone,
    this.priceCents = 0,
    this.durationMinutes = 30,
    this.customerNote,
    this.merchantNote,
  });

  final String id;
  final String storeId;
  final String storeName;
  final String serviceName;
  final DateTime? date;
  final String startTime;
  final String endTime;
  final String status;
  final String? professionalName;
  final String? customerName;
  final String? customerPhone;
  final int priceCents;
  final int durationMinutes;
  final String? customerNote;
  final String? merchantNote;

  factory StoreAppointment.fromJson(Map<String, dynamic> json) =>
      StoreAppointment(
        id: json['id'] as String? ?? '',
        storeId: json['storeId'] as String? ?? '',
        storeName: json['storeName'] as String? ?? '',
        serviceName: json['serviceName'] as String? ?? 'Atendimento',
        date: DateTime.tryParse(json['date'] as String? ?? ''),
        startTime: json['startTime'] as String? ?? '',
        endTime: json['endTime'] as String? ?? '',
        status: json['status'] as String? ?? 'PENDING',
        professionalName: _storeOptionalString(json['professionalName']),
        customerName: _storeOptionalString(json['customerName']),
        customerPhone: _storeOptionalString(json['customerPhone']),
        priceCents: (json['priceCents'] as num?)?.toInt() ?? 0,
        durationMinutes: (json['durationMinutes'] as num?)?.toInt() ?? 30,
        customerNote: _storeOptionalString(json['customerNote']),
        merchantNote: _storeOptionalString(json['merchantNote']),
      );
}

class StorePromotion {
  const StorePromotion({
    required this.id,
    required this.productId,
    required this.productName,
    required this.name,
    required this.discountType,
    required this.discountValue,
    required this.startsAt,
    required this.endsAt,
    required this.active,
    this.artworkTemplateId = 'split-editorial',
    this.artworkBackgroundColor = '#F8F4F0',
    this.artworkTextColor = '#111111',
    this.artworkAccentColor = '#4B67CA',
    this.artworkDiscountColor = '#188038',
    this.artworkButtonColor = '#FF3D65',
    this.artworkOfferColor = '#FFD54F',
  });

  final String id;
  final String productId;
  final String productName;
  final String name;
  final String discountType;
  final int discountValue;
  final DateTime? startsAt;
  final DateTime? endsAt;
  final bool active;
  final String artworkTemplateId;
  final String artworkBackgroundColor;
  final String artworkTextColor;
  final String artworkAccentColor;
  final String artworkDiscountColor;
  final String artworkButtonColor;
  final String artworkOfferColor;

  factory StorePromotion.fromJson(Map<String, dynamic> json) => StorePromotion(
    id: json['id'] as String? ?? '',
    productId: json['productId'] as String? ?? '',
    productName: json['productName'] as String? ?? '',
    name: json['name'] as String? ?? '',
    discountType: json['discountType'] as String? ?? 'PERCENT',
    discountValue: (json['discountValue'] as num?)?.toInt() ?? 0,
    startsAt: DateTime.tryParse(json['startsAt'] as String? ?? ''),
    endsAt: DateTime.tryParse(json['endsAt'] as String? ?? ''),
    active: _storeBool(json['active']),
    artworkTemplateId:
        _storeOptionalString(json['artworkTemplateId']) ?? 'split-editorial',
    artworkBackgroundColor:
        _storeOptionalString(json['artworkBackgroundColor']) ?? '#F8F4F0',
    artworkTextColor:
        _storeOptionalString(json['artworkTextColor']) ?? '#111111',
    artworkAccentColor:
        _storeOptionalString(json['artworkAccentColor']) ?? '#4B67CA',
    artworkDiscountColor:
        _storeOptionalString(json['artworkDiscountColor']) ?? '#188038',
    artworkButtonColor:
        _storeOptionalString(json['artworkButtonColor']) ?? '#FF3D65',
    artworkOfferColor:
        _storeOptionalString(json['artworkOfferColor']) ?? '#FFD54F',
  );
}

class StoreDailySales {
  const StoreDailySales({
    required this.date,
    required this.orders,
    required this.revenueCents,
  });

  final String date;
  final int orders;
  final int revenueCents;

  factory StoreDailySales.fromJson(Map<String, dynamic> json) =>
      StoreDailySales(
        date: json['date'] as String? ?? '',
        orders: (json['orders'] as num?)?.toInt() ?? 0,
        revenueCents: (json['revenueCents'] as num?)?.toInt() ?? 0,
      );
}

class StoreTopProduct {
  const StoreTopProduct({
    required this.id,
    required this.name,
    required this.quantity,
    required this.revenueCents,
  });

  final String id;
  final String name;
  final int quantity;
  final int revenueCents;

  factory StoreTopProduct.fromJson(Map<String, dynamic> json) =>
      StoreTopProduct(
        id: json['productId'] as String? ?? '',
        name: json['name'] as String? ?? 'Produto',
        quantity: (json['quantity'] as num?)?.toInt() ?? 0,
        revenueCents: (json['revenueCents'] as num?)?.toInt() ?? 0,
      );
}

class StorePeakHour {
  const StorePeakHour({required this.hour, required this.orders});

  final String hour;
  final int orders;

  factory StorePeakHour.fromJson(Map<String, dynamic> json) => StorePeakHour(
    hour: json['hour'] as String? ?? '',
    orders: (json['orders'] as num?)?.toInt() ?? 0,
  );
}

class StoreMerchantAnalytics {
  const StoreMerchantAnalytics({
    required this.period,
    required this.from,
    required this.through,
    required this.todayOrders,
    required this.todayRevenueCents,
    required this.todayViews,
    required this.ratingAvg,
    required this.ratingCount,
    required this.orders,
    required this.paidOrders,
    required this.revenueCents,
    required this.averageTicketCents,
    required this.views,
    required this.salesByDay,
    required this.topProducts,
    required this.peakHours,
    required this.appointmentCounts,
  });

  final String period;
  final DateTime? from;
  final DateTime? through;
  final int todayOrders;
  final int todayRevenueCents;
  final int todayViews;
  final double? ratingAvg;
  final int ratingCount;
  final int orders;
  final int paidOrders;
  final int revenueCents;
  final int averageTicketCents;
  final int views;
  final List<StoreDailySales> salesByDay;
  final List<StoreTopProduct> topProducts;
  final List<StorePeakHour> peakHours;
  final Map<String, int> appointmentCounts;

  factory StoreMerchantAnalytics.fromJson(Map<String, dynamic> json) {
    final today = _storeJsonMap(json['today']);
    final summary = _storeJsonMap(json['summary']);
    final appointmentCounts = <String, int>{};
    final appointments = _storeJsonMap(json['appointments']);
    for (final entry in appointments.entries) {
      if (entry.value is num) {
        appointmentCounts[entry.key] = (entry.value as num).toInt();
      }
    }
    List<T> parseList<T>(
      dynamic value,
      T Function(Map<String, dynamic>) parse,
    ) => (value as List? ?? const [])
        .whereType<Map>()
        .map((item) => parse(Map<String, dynamic>.from(item)))
        .toList(growable: false);

    return StoreMerchantAnalytics(
      period: json['period'] as String? ?? '7d',
      from: DateTime.tryParse(json['from'] as String? ?? ''),
      through: DateTime.tryParse(json['through'] as String? ?? ''),
      todayOrders: (today['orders'] as num?)?.toInt() ?? 0,
      todayRevenueCents: (today['revenueCents'] as num?)?.toInt() ?? 0,
      todayViews: (today['views'] as num?)?.toInt() ?? 0,
      ratingAvg: (today['ratingAvg'] as num?)?.toDouble(),
      ratingCount: (today['ratingCount'] as num?)?.toInt() ?? 0,
      orders: (summary['orders'] as num?)?.toInt() ?? 0,
      paidOrders: (summary['paidOrders'] as num?)?.toInt() ?? 0,
      revenueCents: (summary['revenueCents'] as num?)?.toInt() ?? 0,
      averageTicketCents: (summary['averageTicketCents'] as num?)?.toInt() ?? 0,
      views: (summary['views'] as num?)?.toInt() ?? 0,
      salesByDay: parseList(json['salesByDay'], StoreDailySales.fromJson),
      topProducts: parseList(json['topProducts'], StoreTopProduct.fromJson),
      peakHours: parseList(json['peakHours'], StorePeakHour.fromJson),
      appointmentCounts: appointmentCounts,
    );
  }
}

class StorePromotionAnalyticsItem {
  const StorePromotionAnalyticsItem({
    required this.id,
    required this.name,
    required this.productId,
    required this.productName,
    required this.discountType,
    required this.discountValue,
    required this.startsAt,
    required this.endsAt,
    required this.active,
    required this.archived,
    required this.views,
    required this.clicks,
    required this.orders,
    required this.redemptions,
    required this.revenueCents,
  });

  final String id;
  final String name;
  final String productId;
  final String productName;
  final String discountType;
  final int discountValue;
  final DateTime? startsAt;
  final DateTime? endsAt;
  final bool active;
  final bool archived;
  final int views;
  final int clicks;
  final int orders;
  final int redemptions;
  final int revenueCents;

  factory StorePromotionAnalyticsItem.fromJson(Map<String, dynamic> json) =>
      StorePromotionAnalyticsItem(
        id: json['id'] as String? ?? '',
        name: json['name'] as String? ?? 'Promoção',
        productId: json['productId'] as String? ?? '',
        productName: json['productName'] as String? ?? 'Produto',
        discountType: json['discountType'] as String? ?? 'PERCENT',
        discountValue: (json['discountValue'] as num?)?.toInt() ?? 0,
        startsAt: DateTime.tryParse(json['startsAt'] as String? ?? ''),
        endsAt: DateTime.tryParse(json['endsAt'] as String? ?? ''),
        active: _storeBool(json['active']),
        archived: _storeBool(json['archived']),
        views: (json['views'] as num?)?.toInt() ?? 0,
        clicks: (json['clicks'] as num?)?.toInt() ?? 0,
        orders: (json['orders'] as num?)?.toInt() ?? 0,
        redemptions: (json['redemptions'] as num?)?.toInt() ?? 0,
        revenueCents: (json['revenueCents'] as num?)?.toInt() ?? 0,
      );
}

class StorePromotionAnalytics {
  const StorePromotionAnalytics({
    required this.period,
    required this.from,
    required this.through,
    required this.views,
    required this.clicks,
    required this.orders,
    required this.redemptions,
    required this.revenueCents,
    required this.promotions,
  });

  final String period;
  final DateTime? from;
  final DateTime? through;
  final int views;
  final int clicks;
  final int orders;
  final int redemptions;
  final int revenueCents;
  final List<StorePromotionAnalyticsItem> promotions;

  factory StorePromotionAnalytics.fromJson(Map<String, dynamic> json) {
    final summary = _storeJsonMap(json['summary']);
    return StorePromotionAnalytics(
      period: json['period'] as String? ?? '7d',
      from: DateTime.tryParse(json['from'] as String? ?? ''),
      through: DateTime.tryParse(json['through'] as String? ?? ''),
      views: (summary['views'] as num?)?.toInt() ?? 0,
      clicks: (summary['clicks'] as num?)?.toInt() ?? 0,
      orders: (summary['orders'] as num?)?.toInt() ?? 0,
      redemptions: (summary['redemptions'] as num?)?.toInt() ?? 0,
      revenueCents: (summary['revenueCents'] as num?)?.toInt() ?? 0,
      promotions: (json['promotions'] as List? ?? const [])
          .whereType<Map>()
          .map(
            (item) => StorePromotionAnalyticsItem.fromJson(
              Map<String, dynamic>.from(item),
            ),
          )
          .toList(growable: false),
    );
  }
}

class StoreData {
  const StoreData({
    required this.id,
    required this.slug,
    required this.name,
    required this.type,
    this.placeId,
    this.categoryName,
    this.businessCategoryId,
    this.businessCategoryName,
    this.capabilities = const [],
    this.hasPreparedFoodMenu = false,
    required this.location,
    this.status = 'active',
    this.description,
    this.brandColor = '#4B67CA',
    this.logoImage,
    this.heroImage,
    this.coverImage,
    this.searchHint,
    this.searchFields = const ['name', 'description', 'category'],
    this.distanceKm,
    this.ratingAvg,
    this.ratingCount = 0,
    this.deliveryEnabled = false,
    this.pickupEnabled = false,
    this.hasActiveOffer = false,
    this.deliveryFeeCents = 0,
    this.deliveryFeeMode = 'FIXED',
    this.deliveryFreeDistanceMeters = 0,
    this.openingHours = const [],
    this.openNow,
    this.bookingEnabled = false,
    this.whatsapp,
    this.website,
    this.instagram,
    this.facebook,
    this.categories = const [],
    this.products = const [],
    this.services = const [],
    this.professionals = const [],
    this.availability = const [],
  });

  final String id;
  final String slug;
  final String name;
  final String type;
  final String? placeId;
  final String? categoryName;
  final String? businessCategoryId;
  final String? businessCategoryName;
  final List<String> capabilities;
  final bool hasPreparedFoodMenu;
  final String status;
  final String? description;
  final String brandColor;
  final String? logoImage;
  final String? heroImage;
  final String? coverImage;
  final String? searchHint;
  final List<String> searchFields;
  final double? distanceKm;
  final double? ratingAvg;
  final int ratingCount;
  final bool deliveryEnabled;
  final bool pickupEnabled;
  final bool hasActiveOffer;
  final int deliveryFeeCents;
  final String deliveryFeeMode;
  final int deliveryFreeDistanceMeters;
  final List<String> openingHours;
  final bool? openNow;
  final bool bookingEnabled;
  final String? whatsapp;
  final String? website;
  final String? instagram;
  final String? facebook;
  final StoreLocation location;
  final List<StoreCategory> categories;
  final List<StoreProduct> products;
  final List<StoreOffering> services;
  final List<StoreProfessional> professionals;
  final List<StoreAvailabilitySlot> availability;

  factory StoreData.fromJson(Map<String, dynamic> json) => StoreData(
    id: json['id'] as String? ?? json['storeId'] as String? ?? '',
    slug: json['slug'] as String? ?? '',
    name: json['name'] as String? ?? '',
    type: json['type'] as String? ?? 'generic',
    placeId: _storeOptionalString(json['placeId']),
    categoryName: _storeOptionalString(json['categoryName']),
    businessCategoryId: _storeOptionalString(json['businessCategoryId']),
    businessCategoryName: _storeOptionalString(json['businessCategoryName']),
    capabilities: _storeStringList(json['capabilities']),
    hasPreparedFoodMenu: _storeBool(json['hasPreparedFoodMenu']),
    status: json['status'] as String? ?? 'active',
    description: _storeOptionalString(json['description']),
    brandColor: json['brandColor'] as String? ?? '#4B67CA',
    logoImage: _storeOptionalString(json['logoImage']),
    heroImage: _storeOptionalString(json['heroImage']),
    coverImage: _storeOptionalString(json['coverImage']),
    searchHint: _storeOptionalString(json['searchHint']),
    searchFields: _storeSearchFields(json['searchFields']),
    distanceKm: (json['distanceKm'] as num?)?.toDouble(),
    ratingAvg: (json['ratingAvg'] as num?)?.toDouble(),
    ratingCount: (json['ratingCount'] as num?)?.toInt() ?? 0,
    deliveryEnabled: _storeBool(json['deliveryEnabled']),
    pickupEnabled: _storeBool(json['pickupEnabled']),
    hasActiveOffer: _storeBool(json['hasActiveOffer']),
    deliveryFeeCents: (json['deliveryFeeCents'] as num?)?.toInt() ?? 0,
    deliveryFeeMode: json['deliveryFeeMode'] as String? ?? 'FIXED',
    deliveryFreeDistanceMeters:
        (json['deliveryFreeDistanceMeters'] as num?)?.toInt() ?? 0,
    openingHours: _storeOpeningHours(json['openingHours']),
    openNow: _storeNullableBool(json['openNow']),
    bookingEnabled: _storeBool(json['bookingEnabled']),
    whatsapp: _storeOptionalString(json['whatsapp']),
    website: _storeOptionalString(json['website']),
    instagram: _storeOptionalString(json['instagram']),
    facebook: _storeOptionalString(json['facebook']),
    location: StoreLocation.fromJson(
      json['location'] is Map
          ? _storeJsonMap(json['location'])
          : {
              'address': json['address'],
              'city': json['city'],
              'state': json['state'],
              'website': json['website'],
              'instagram': json['instagram'],
              'facebook': json['facebook'],
              'whatsapp': json['whatsapp'],
            },
    ),
    categories: (json['categories'] as List? ?? const [])
        .whereType<Map>()
        .map((item) => StoreCategory.fromJson(Map<String, dynamic>.from(item)))
        .toList(),
    products: (json['products'] as List? ?? const [])
        .whereType<Map>()
        .map((item) => StoreProduct.fromJson(Map<String, dynamic>.from(item)))
        .toList(),
    services: (json['services'] as List? ?? const [])
        .whereType<Map>()
        .map((item) => StoreOffering.fromJson(Map<String, dynamic>.from(item)))
        .toList(),
    professionals: (json['professionals'] as List? ?? const [])
        .whereType<Map>()
        .map(
          (item) => StoreProfessional.fromJson(Map<String, dynamic>.from(item)),
        )
        .toList(),
    availability: (json['availability'] as List? ?? const [])
        .whereType<Map>()
        .map(
          (item) =>
              StoreAvailabilitySlot.fromJson(Map<String, dynamic>.from(item)),
        )
        .toList(),
  );

  PlacePrediction toPrediction() {
    final category = categories.map((item) => item.name).join(' ');
    final group = hasPreparedFoodMenu
        ? PlaceGroup.food
        : placeGroupFromJson(type, category: category);
    final address = [
      location.address,
      location.neighborhood,
      location.city,
      location.state,
    ].whereType<String>().where((part) => part.trim().isNotEmpty).join(', ');
    return PlacePrediction(
      placeId: placeId ?? id,
      description: address.isEmpty ? name : address,
      mainText: name,
      secondaryText: address.isEmpty ? null : address,
      distanceMeters: distanceKm == null ? null : (distanceKm! * 1000).round(),
      types: [type, ...categories.map((item) => item.name)],
      kind: PlacePredictionKind.place,
      group: group,
      openNow: openNow,
      meta: {
        'kind': 'place',
        'group': group.name,
        if (ratingAvg != null) 'rating': ratingAvg,
        'category':
            categoryName ??
            (categories.isNotEmpty ? categories.first.name : type),
        'storeId': id,
        'storeSlug': slug,
        'storeType': type,
        'businessCategoryId': businessCategoryId,
        'businessCategoryName': businessCategoryName,
        'capabilities': capabilities,
        'hasPreparedFoodMenu': hasPreparedFoodMenu,
        'storeImageUrl': logoImage ?? heroImage ?? coverImage,
        'deliveryEnabled': deliveryEnabled,
        'bookingEnabled': bookingEnabled,
        'lat': location.lat,
        'lng': location.lng,
      },
    );
  }
}

class StoreSearchSnapshot {
  const StoreSearchSnapshot({
    required this.stores,
    required this.isStale,
    this.lastUpdatedAt,
  });

  final List<StoreData> stores;
  final bool isStale;
  final DateTime? lastUpdatedAt;
}

class StoreDirectoryPage {
  const StoreDirectoryPage({
    required this.stores,
    required this.hasMore,
    required this.nextOffset,
  });

  final List<StoreData> stores;
  final bool hasMore;
  final int nextOffset;

  factory StoreDirectoryPage.fromJson(Map<String, dynamic> json) =>
      StoreDirectoryPage(
        stores: (json['places'] as List? ?? const [])
            .whereType<Map>()
            .map((item) => StoreData.fromJson(Map<String, dynamic>.from(item)))
            .toList(growable: false),
        hasMore: json['hasMore'] as bool? ?? false,
        nextOffset: (json['nextOffset'] as num?)?.toInt() ?? 0,
      );
}

class StoreCatalogData {
  const StoreCatalogData({
    required this.storeId,
    required this.slug,
    required this.name,
    this.categories = const [],
    this.products = const [],
    this.services = const [],
  });

  final String storeId;
  final String slug;
  final String name;
  final List<StoreCategory> categories;
  final List<StoreProduct> products;
  final List<StoreOffering> services;

  factory StoreCatalogData.fromJson(
    Map<String, dynamic> json,
  ) => StoreCatalogData(
    storeId: json['storeId'] as String? ?? '',
    slug: json['slug'] as String? ?? '',
    name: json['name'] as String? ?? '',
    categories: (json['categories'] as List? ?? const [])
        .whereType<Map>()
        .map((item) => StoreCategory.fromJson(Map<String, dynamic>.from(item)))
        .toList(),
    products: (json['products'] as List? ?? const [])
        .whereType<Map>()
        .map((item) => StoreProduct.fromJson(Map<String, dynamic>.from(item)))
        .toList(),
    services: (json['services'] as List? ?? const [])
        .whereType<Map>()
        .map((item) => StoreOffering.fromJson(Map<String, dynamic>.from(item)))
        .toList(),
  );
}

class StoreProductFavorite {
  const StoreProductFavorite({
    required this.product,
    required this.storeId,
    required this.storeSlug,
    required this.storeType,
    this.businessCategoryId,
    this.hasPreparedFoodMenu = false,
    required this.storeName,
    this.storeHeroImage,
    this.storeCoverImage,
  });

  final StoreProduct product;
  final String storeId;
  final String storeSlug;
  final String storeType;
  final String? businessCategoryId;
  final bool hasPreparedFoodMenu;
  final String storeName;
  final String? storeHeroImage;
  final String? storeCoverImage;

  factory StoreProductFavorite.fromJson(Map<String, dynamic> json) {
    final product = _storeJsonMap(json['product']);
    final store = _storeJsonMap(json['store']);
    return StoreProductFavorite(
      product: StoreProduct.fromJson(product),
      storeId: store['id'] as String? ?? '',
      storeSlug: store['slug'] as String? ?? '',
      storeType: store['type'] as String? ?? 'generic',
      businessCategoryId: _storeOptionalString(store['businessCategoryId']),
      hasPreparedFoodMenu: _storeBool(store['hasPreparedFoodMenu']),
      storeName: store['name'] as String? ?? 'Loja',
      storeHeroImage: _storeOptionalString(store['heroImage']),
      storeCoverImage: _storeOptionalString(store['coverImage']),
    );
  }
}

class ClientFavorites {
  const ClientFavorites({this.stores = const [], this.products = const []});

  final List<StoreData> stores;
  final List<StoreProductFavorite> products;

  factory ClientFavorites.fromJson(Map<String, dynamic> json) =>
      ClientFavorites(
        stores: (json['stores'] as List? ?? const [])
            .whereType<Map>()
            .map((item) => StoreData.fromJson(Map<String, dynamic>.from(item)))
            .toList(growable: false),
        products: (json['products'] as List? ?? const [])
            .whereType<Map>()
            .map(
              (item) => StoreProductFavorite.fromJson(
                Map<String, dynamic>.from(item),
              ),
            )
            .toList(growable: false),
      );
}

class StoreOrderLineInput {
  const StoreOrderLineInput({
    required this.productId,
    required this.quantity,
    this.optionIds = const [],
    this.notes,
  });

  final String productId;
  final int quantity;
  final List<String> optionIds;
  final String? notes;

  Map<String, Object?> toJson() => {
    'productId': productId,
    'quantity': quantity,
    if (optionIds.isNotEmpty) 'optionIds': optionIds,
    if (notes != null && notes!.isNotEmpty) 'notes': notes,
  };
}

class StoreOrderReceipt {
  const StoreOrderReceipt({
    required this.id,
    required this.status,
    required this.totalCents,
    required this.deliveryMethod,
    required this.createdAt,
    this.deliveryFeeCents = 0,
    this.paymentMethod = 'CONTACT_STORE',
    this.paymentStatus = 'UNPAID',
    this.orderChannel = 'STORE',
    this.tableLabel,
    this.pixQrCode,
    this.pixQrCodeBase64,
    this.pixTicketUrl,
    this.paymentExpiresAt,
    this.guestAccessToken,
  });

  final String id;
  final String status;
  final int totalCents;
  final String deliveryMethod;
  final DateTime? createdAt;
  final int deliveryFeeCents;
  final String paymentMethod;
  final String paymentStatus;
  final String orderChannel;
  final String? tableLabel;
  final String? pixQrCode;
  final String? pixQrCodeBase64;
  final String? pixTicketUrl;
  final DateTime? paymentExpiresAt;
  final String? guestAccessToken;

  factory StoreOrderReceipt.fromJson(Map<String, dynamic> json) {
    final pix = _storeJsonMap(json['pix']);
    return StoreOrderReceipt(
      id: json['id'] as String? ?? '',
      status: json['status'] as String? ?? 'PENDING',
      totalCents: (json['totalCents'] as num?)?.toInt() ?? 0,
      deliveryMethod: json['deliveryMethod'] as String? ?? 'PICKUP',
      createdAt: DateTime.tryParse(json['createdAt'] as String? ?? ''),
      deliveryFeeCents: (json['deliveryFeeCents'] as num?)?.toInt() ?? 0,
      paymentMethod: json['paymentMethod'] as String? ?? 'CONTACT_STORE',
      paymentStatus: json['paymentStatus'] as String? ?? 'UNPAID',
      orderChannel: json['orderChannel'] as String? ?? 'STORE',
      tableLabel: _storeOptionalString(json['tableLabel']),
      pixQrCode: _storeOptionalString(pix['qrCode']),
      pixQrCodeBase64: _storeOptionalString(pix['qrCodeBase64']),
      pixTicketUrl: _storeOptionalString(pix['ticketUrl']),
      paymentExpiresAt: DateTime.tryParse(pix['expiresAt'] as String? ?? ''),
      guestAccessToken: _storeOptionalString(json['guestAccessToken']),
    );
  }
}

class StoreDeliveryQuote {
  const StoreDeliveryQuote({
    required this.id,
    required this.deliveryFeeCents,
    required this.deliveryAddress,
    this.deliveryDistanceMeters,
    this.deliveryDurationSeconds,
    this.expiresAt,
  });

  final String id;
  final int deliveryFeeCents;
  final String deliveryAddress;
  final int? deliveryDistanceMeters;
  final int? deliveryDurationSeconds;
  final DateTime? expiresAt;

  factory StoreDeliveryQuote.fromJson(
    Map<String, dynamic> json,
  ) => StoreDeliveryQuote(
    id: json['id'] as String? ?? '',
    deliveryFeeCents: (json['deliveryFeeCents'] as num?)?.toInt() ?? 0,
    deliveryAddress: json['deliveryAddress'] as String? ?? '',
    deliveryDistanceMeters: (json['deliveryDistanceMeters'] as num?)?.toInt(),
    deliveryDurationSeconds: (json['deliveryDurationSeconds'] as num?)?.toInt(),
    expiresAt: DateTime.tryParse(json['expiresAt'] as String? ?? ''),
  );
}

class StoreDeliveryEstimate {
  const StoreDeliveryEstimate({
    required this.deliveryFeeCents,
    this.deliveryDistanceMeters,
    this.deliveryDurationSeconds,
  });

  final int deliveryFeeCents;
  final int? deliveryDistanceMeters;
  final int? deliveryDurationSeconds;

  factory StoreDeliveryEstimate.fromJson(
    Map<String, dynamic> json,
  ) => StoreDeliveryEstimate(
    deliveryFeeCents: (json['deliveryFeeCents'] as num?)?.toInt() ?? 0,
    deliveryDistanceMeters: (json['deliveryDistanceMeters'] as num?)?.toInt(),
    deliveryDurationSeconds: (json['deliveryDurationSeconds'] as num?)?.toInt(),
  );
}

class StoreOrderItemSummary {
  const StoreOrderItemSummary({
    required this.productName,
    required this.quantity,
    required this.unitPriceCents,
    this.productId,
    this.variantName,
    this.notes,
    this.description,
    this.imageUrl,
    this.reviewRating,
    this.reviewComment,
  });

  final String productName;
  final int quantity;
  final int unitPriceCents;
  final String? productId;
  final String? variantName;
  final String? notes;
  final String? description;
  final String? imageUrl;
  final int? reviewRating;
  final String? reviewComment;

  factory StoreOrderItemSummary.fromJson(Map<String, dynamic> json) =>
      StoreOrderItemSummary(
        productName: json['productName'] as String? ?? 'Produto indisponível',
        quantity: (json['quantity'] as num?)?.toInt() ?? 0,
        unitPriceCents: (json['unitPriceCents'] as num?)?.toInt() ?? 0,
        productId: _storeOptionalString(json['productId']),
        variantName: _storeOptionalString(json['variantName']),
        notes: _storeOptionalString(json['notes']),
        description: _storeOptionalString(json['description']),
        imageUrl: _storeOptionalString(json['imageUrl']),
        reviewRating: (json['reviewRating'] as num?)?.toInt(),
        reviewComment: _storeOptionalString(json['reviewComment']),
      );
}

class StoreOrderSummary {
  const StoreOrderSummary({
    required this.id,
    required this.status,
    required this.totalCents,
    required this.createdAt,
    required this.items,
    this.deliveryMethod = 'PICKUP',
    this.deliveryAddress,
    this.notes,
    this.customerName,
    this.customerPhone,
    this.paymentMethod = 'CONTACT_STORE',
    this.paymentStatus = 'UNPAID',
    this.orderChannel = 'STORE',
    this.tableLabel,
    this.courierFeeCents,
    this.courierSettlementStatus,
    this.courierSettlementMethod,
    this.cancellationApprovalRequired = false,
  });

  final String id;
  final String status;
  final int totalCents;
  final DateTime? createdAt;
  final List<StoreOrderItemSummary> items;
  final String deliveryMethod;
  final String? deliveryAddress;
  final String? notes;
  final String? customerName;
  final String? customerPhone;
  final String paymentMethod;
  final String paymentStatus;
  final String orderChannel;
  final String? tableLabel;
  final int? courierFeeCents;
  final String? courierSettlementStatus;
  final String? courierSettlementMethod;
  final bool cancellationApprovalRequired;

  factory StoreOrderSummary.fromJson(
    Map<String, dynamic> json,
  ) => StoreOrderSummary(
    id: json['id'] as String? ?? '',
    status: json['status'] as String? ?? 'PENDING',
    totalCents: (json['totalCents'] as num?)?.toInt() ?? 0,
    createdAt: DateTime.tryParse(json['createdAt'] as String? ?? ''),
    deliveryMethod: json['deliveryMethod'] as String? ?? 'PICKUP',
    deliveryAddress: _storeOptionalString(json['deliveryAddress']),
    notes: _storeOptionalString(json['notes']),
    customerName: _storeOptionalString(json['customerName']),
    customerPhone: _storeOptionalString(json['customerPhone']),
    paymentMethod: json['paymentMethod'] as String? ?? 'CONTACT_STORE',
    paymentStatus: json['paymentStatus'] as String? ?? 'UNPAID',
    orderChannel: json['orderChannel'] as String? ?? 'STORE',
    tableLabel: _storeOptionalString(json['tableLabel']),
    courierFeeCents: (json['courierFeeCents'] as num?)?.toInt(),
    courierSettlementStatus: _storeOptionalString(
      json['courierSettlementStatus'],
    ),
    courierSettlementMethod: _storeOptionalString(
      json['courierSettlementMethod'],
    ),
    cancellationApprovalRequired: _storeBool(
      json['cancellationApprovalRequired'],
    ),
    items: (json['items'] as List? ?? const [])
        .whereType<Map>()
        .map(
          (item) =>
              StoreOrderItemSummary.fromJson(Map<String, dynamic>.from(item)),
        )
        .toList(growable: false),
  );
}

class CustomerStoreOrder {
  const CustomerStoreOrder({
    required this.id,
    required this.status,
    required this.storeName,
    required this.totalCents,
    required this.createdAt,
    required this.deliveryMethod,
    required this.deliveryFeeCents,
    required this.paymentMethod,
    required this.paymentStatus,
    this.reviewRating,
    this.reviewComment,
  });

  final String id;
  final String status;
  final String storeName;
  final int totalCents;
  final DateTime? createdAt;
  final String deliveryMethod;
  final int deliveryFeeCents;
  final String paymentMethod;
  final String paymentStatus;
  final int? reviewRating;
  final String? reviewComment;

  bool get isActive => !const {'COMPLETED', 'CANCELLED'}.contains(status);

  CustomerStoreOrder copyWith({String? status}) => CustomerStoreOrder(
    id: id,
    status: status ?? this.status,
    storeName: storeName,
    totalCents: totalCents,
    createdAt: createdAt,
    deliveryMethod: deliveryMethod,
    deliveryFeeCents: deliveryFeeCents,
    paymentMethod: paymentMethod,
    paymentStatus: paymentStatus,
    reviewRating: reviewRating,
    reviewComment: reviewComment,
  );

  factory CustomerStoreOrder.fromJson(Map<String, dynamic> json) =>
      CustomerStoreOrder(
        id: json['id'] as String? ?? '',
        status: json['status'] as String? ?? 'PENDING',
        storeName: json['storeName'] as String? ?? 'Loja',
        totalCents: (json['totalCents'] as num?)?.toInt() ?? 0,
        createdAt: DateTime.tryParse(json['createdAt'] as String? ?? ''),
        deliveryMethod: json['deliveryMethod'] as String? ?? 'PICKUP',
        deliveryFeeCents: (json['deliveryFeeCents'] as num?)?.toInt() ?? 0,
        paymentMethod: json['paymentMethod'] as String? ?? 'CONTACT_STORE',
        paymentStatus: json['paymentStatus'] as String? ?? 'UNPAID',
        reviewRating: (json['reviewRating'] as num?)?.toInt(),
        reviewComment: _storeOptionalString(json['reviewComment']),
      );
}

class StoreTrackingLocation {
  const StoreTrackingLocation({
    this.name,
    this.slug,
    this.type,
    this.lat,
    this.lng,
    this.address,
    this.locationUpdatedAt,
    this.imageUrl,
  });

  final String? name;
  final String? slug;
  final String? type;
  final double? lat;
  final double? lng;
  final String? address;
  final DateTime? locationUpdatedAt;
  final String? imageUrl;

  bool get isLocationStale =>
      locationUpdatedAt == null ||
      DateTime.now().difference(locationUpdatedAt!.toLocal()) >
          const Duration(seconds: 20);

  StoreTrackingLocation copyWith({
    double? lat,
    double? lng,
    DateTime? locationUpdatedAt,
  }) => StoreTrackingLocation(
    name: name,
    slug: slug,
    type: type,
    lat: lat ?? this.lat,
    lng: lng ?? this.lng,
    address: address,
    locationUpdatedAt: locationUpdatedAt ?? this.locationUpdatedAt,
    imageUrl: imageUrl,
  );

  factory StoreTrackingLocation.fromJson(Map<String, dynamic> json) =>
      StoreTrackingLocation(
        name: _storeOptionalString(json['name']),
        slug: _storeOptionalString(json['slug']),
        type: _storeOptionalString(json['type']),
        lat: (json['lat'] as num?)?.toDouble(),
        lng: (json['lng'] as num?)?.toDouble(),
        address: _storeOptionalString(json['address']),
        locationUpdatedAt: DateTime.tryParse(
          json['locationUpdatedAt'] as String? ?? '',
        ),
        imageUrl: _storeOptionalString(json['imageUrl']),
      );
}

class StoreOrderChatPreview {
  const StoreOrderChatPreview({
    required this.body,
    required this.createdAt,
    this.senderName,
  });

  final String body;
  final DateTime? createdAt;
  final String? senderName;

  factory StoreOrderChatPreview.fromJson(Map<String, dynamic> json) =>
      StoreOrderChatPreview(
        body: json['body'] as String? ?? '',
        createdAt: DateTime.tryParse(json['createdAt'] as String? ?? ''),
        senderName: _storeOptionalString(json['senderName']),
      );
}

class StoreOrderChatMessage {
  const StoreOrderChatMessage({
    required this.id,
    required this.channel,
    required this.senderUserId,
    required this.senderRole,
    required this.body,
    required this.createdAt,
    required this.mine,
    this.senderName,
  });

  final String id;
  final String channel;
  final String senderUserId;
  final String senderRole;
  final String body;
  final DateTime? createdAt;
  final bool mine;
  final String? senderName;

  factory StoreOrderChatMessage.fromJson(Map<String, dynamic> json) =>
      StoreOrderChatMessage(
        id: json['id'] as String? ?? '',
        channel: json['channel'] as String? ?? 'STORE',
        senderUserId: json['senderUserId'] as String? ?? '',
        senderRole: json['senderRole'] as String? ?? '',
        body: json['body'] as String? ?? '',
        createdAt: DateTime.tryParse(json['createdAt'] as String? ?? ''),
        mine: json['mine'] == true,
        senderName: _storeOptionalString(json['senderName']),
      );
}

class StoreOrderChatConversation {
  const StoreOrderChatConversation({
    required this.canSend,
    required this.messages,
  });

  final bool canSend;
  final List<StoreOrderChatMessage> messages;

  factory StoreOrderChatConversation.fromJson(Map<String, dynamic> json) =>
      StoreOrderChatConversation(
        canSend: json['canSend'] == true,
        messages: (json['messages'] as List? ?? const [])
            .whereType<Map>()
            .map(
              (message) => StoreOrderChatMessage.fromJson(
                Map<String, dynamic>.from(message),
              ),
            )
            .toList(growable: false),
      );
}

class StoreOrderTracking {
  const StoreOrderTracking({
    required this.id,
    required this.status,
    required this.deliveryMethod,
    required this.deliveryAddress,
    required this.totalCents,
    required this.deliveryFeeCents,
    required this.paymentMethod,
    required this.paymentStatus,
    this.orderChannel = 'STORE',
    this.tableLabel,
    required this.createdAt,
    required this.store,
    required this.destination,
    this.courier,
    this.notes,
    this.items = const [],
    this.canCancel = false,
    this.cancellationApprovalRequired = false,
    this.storeChatPreview,
    this.courierChatPreview,
  });

  final String id;
  final String status;
  final String deliveryMethod;
  final String? deliveryAddress;
  final int totalCents;
  final int deliveryFeeCents;
  final String paymentMethod;
  final String paymentStatus;
  final String orderChannel;
  final String? tableLabel;
  final DateTime? createdAt;
  final StoreTrackingLocation store;
  final StoreTrackingLocation destination;
  final StoreTrackingLocation? courier;
  final String? notes;
  final List<StoreOrderItemSummary> items;
  final bool canCancel;
  final bool cancellationApprovalRequired;
  final StoreOrderChatPreview? storeChatPreview;
  final StoreOrderChatPreview? courierChatPreview;

  bool get isActive => !const {'COMPLETED', 'CANCELLED'}.contains(status);

  StoreOrderTracking copyWith({
    String? status,
    StoreTrackingLocation? courier,
    bool? canCancel,
    bool? cancellationApprovalRequired,
  }) => StoreOrderTracking(
    id: id,
    status: status ?? this.status,
    deliveryMethod: deliveryMethod,
    deliveryAddress: deliveryAddress,
    totalCents: totalCents,
    deliveryFeeCents: deliveryFeeCents,
    paymentMethod: paymentMethod,
    paymentStatus: paymentStatus,
    orderChannel: orderChannel,
    tableLabel: tableLabel,
    createdAt: createdAt,
    store: store,
    destination: destination,
    courier: courier ?? this.courier,
    notes: notes,
    items: items,
    canCancel: canCancel ?? (status == null ? this.canCancel : false),
    cancellationApprovalRequired:
        cancellationApprovalRequired ?? this.cancellationApprovalRequired,
    storeChatPreview: storeChatPreview,
    courierChatPreview: courierChatPreview,
  );

  factory StoreOrderTracking.fromJson(
    Map<String, dynamic> json,
  ) => StoreOrderTracking(
    id: json['id'] as String? ?? '',
    status: json['status'] as String? ?? 'PENDING',
    deliveryMethod: json['deliveryMethod'] as String? ?? 'PICKUP',
    deliveryAddress: _storeOptionalString(json['deliveryAddress']),
    totalCents: (json['totalCents'] as num?)?.toInt() ?? 0,
    deliveryFeeCents: (json['deliveryFeeCents'] as num?)?.toInt() ?? 0,
    paymentMethod: json['paymentMethod'] as String? ?? 'CONTACT_STORE',
    paymentStatus: json['paymentStatus'] as String? ?? 'UNPAID',
    orderChannel: json['orderChannel'] as String? ?? 'STORE',
    tableLabel: _storeOptionalString(json['tableLabel']),
    createdAt: DateTime.tryParse(json['createdAt'] as String? ?? ''),
    store: StoreTrackingLocation.fromJson(_storeJsonMap(json['store'])),
    destination: StoreTrackingLocation.fromJson(
      _storeJsonMap(json['destination']),
    ),
    courier: json['courier'] is Map
        ? StoreTrackingLocation.fromJson(_storeJsonMap(json['courier']))
        : null,
    notes: _storeOptionalString(json['notes']),
    canCancel: json['canCancel'] == true,
    cancellationApprovalRequired: json['cancellationApprovalRequired'] == true,
    storeChatPreview:
        json['chatPreviews'] is Map &&
            (json['chatPreviews'] as Map)['store'] is Map
        ? StoreOrderChatPreview.fromJson(
            Map<String, dynamic>.from(
              (json['chatPreviews'] as Map)['store'] as Map,
            ),
          )
        : null,
    courierChatPreview:
        json['chatPreviews'] is Map &&
            (json['chatPreviews'] as Map)['courier'] is Map
        ? StoreOrderChatPreview.fromJson(
            Map<String, dynamic>.from(
              (json['chatPreviews'] as Map)['courier'] as Map,
            ),
          )
        : null,
    items: (json['items'] as List? ?? const [])
        .whereType<Map>()
        .map(
          (item) =>
              StoreOrderItemSummary.fromJson(Map<String, dynamic>.from(item)),
        )
        .toList(growable: false),
  );
}

class StoreOrderCancellationResult {
  const StoreOrderCancellationResult({
    required this.status,
    this.storeApprovalRequired = false,
  });

  final String status;
  final bool storeApprovalRequired;
}

class StoreMercadoPagoStatus {
  const StoreMercadoPagoStatus({
    required this.configured,
    required this.connected,
    this.connectedAt,
  });

  final bool configured;
  final bool connected;
  final DateTime? connectedAt;

  factory StoreMercadoPagoStatus.fromJson(Map<String, dynamic> json) =>
      StoreMercadoPagoStatus(
        configured: _storeBool(json['configured']),
        connected: _storeBool(json['connected']),
        connectedAt: DateTime.tryParse(json['connectedAt'] as String? ?? ''),
      );
}

class StoreMercadoPagoPointStatus {
  const StoreMercadoPagoPointStatus({
    required this.configured,
    required this.connected,
    required this.pointReady,
    required this.applicationFeeCents,
    this.connectedAt,
    this.pointDeviceId,
    this.environment,
  });

  final bool configured;
  final bool connected;
  final bool pointReady;
  final int applicationFeeCents;
  final DateTime? connectedAt;
  final String? pointDeviceId;
  final String? environment;

  factory StoreMercadoPagoPointStatus.fromJson(Map<String, dynamic> json) =>
      StoreMercadoPagoPointStatus(
        configured: _storeBool(json['configured']),
        connected: _storeBool(json['connected']),
        pointReady: _storeBool(json['pointReady']),
        applicationFeeCents:
            (json['applicationFeeCents'] as num?)?.toInt() ?? 0,
        connectedAt: DateTime.tryParse(json['connectedAt'] as String? ?? ''),
        pointDeviceId: _storeOptionalString(json['pointDeviceId']),
        environment: _storeOptionalString(json['environment']),
      );
}

class StoreMercadoPagoPointDevice {
  const StoreMercadoPagoPointDevice({
    required this.id,
    this.operatingMode,
    this.storeId,
    this.externalPosId,
  });

  final String id;
  final String? operatingMode;
  final String? storeId;
  final String? externalPosId;

  factory StoreMercadoPagoPointDevice.fromJson(Map<String, dynamic> json) =>
      StoreMercadoPagoPointDevice(
        id: json['id'] as String? ?? '',
        operatingMode: _storeOptionalString(json['operatingMode']),
        storeId: _storeOptionalString(json['storeId']),
        externalPosId: _storeOptionalString(json['externalPosId']),
      );
}

class StoreMercadoPagoPointDevices {
  const StoreMercadoPagoPointDevices({
    required this.devices,
    this.selectedDeviceId,
  });

  final List<StoreMercadoPagoPointDevice> devices;
  final String? selectedDeviceId;

  factory StoreMercadoPagoPointDevices.fromJson(Map<String, dynamic> json) =>
      StoreMercadoPagoPointDevices(
        devices: (json['devices'] as List? ?? const [])
            .whereType<Map>()
            .map(
              (device) => StoreMercadoPagoPointDevice.fromJson(
                Map<String, dynamic>.from(device),
              ),
            )
            .where((device) => device.id.isNotEmpty)
            .toList(growable: false),
        selectedDeviceId: _storeOptionalString(json['selectedDeviceId']),
      );
}

class StorePaymentOptions {
  const StorePaymentOptions({
    required this.pixAvailable,
    required this.pointAvailable,
    required this.paymentMethods,
  });

  final bool pixAvailable;
  final bool pointAvailable;
  final List<String> paymentMethods;

  factory StorePaymentOptions.fromJson(Map<String, dynamic> json) =>
      StorePaymentOptions(
        pixAvailable: _storeBool(json['pixAvailable']),
        pointAvailable: _storeBool(json['pointAvailable']),
        paymentMethods: (json['paymentMethods'] as List? ?? const [])
            .whereType<String>()
            .toList(growable: false),
      );
}
