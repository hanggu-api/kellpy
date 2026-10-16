double? _jsonDouble(dynamic value) {
  if (value is num) return value.toDouble();
  if (value is String) {
    return double.tryParse(value.trim().replaceAll(',', '.'));
  }
  return null;
}

double _requiredJsonDouble(dynamic value, String field) {
  final parsed = _jsonDouble(value);
  if (parsed == null) throw FormatException('Campo numérico inválido: $field');
  return parsed;
}

int? _jsonInt(dynamic value) {
  if (value is num) return value.toInt();
  if (value is String) return int.tryParse(value.trim());
  return null;
}

final DateTime _fallbackJsonDate = DateTime.utc(1970);

DateTime _jsonDate(dynamic value) => value is String
    ? DateTime.tryParse(value) ?? _fallbackJsonDate
    : _fallbackJsonDate;

class ServiceRequest {
  final String id;
  final String clientId;
  final String title;
  final String category;
  final double originLat;
  final double originLng;
  final String originAddress;
  final double? destLat;
  final double? destLng;
  final String? destAddress;
  final double? suggestedPrice;
  final double? baseFare;
  final double finalAmount;
  final List<FareAdjustment> fareAdjustments;
  final String paymentMethod;
  final String paymentStatus;
  final DateTime? paidAt;
  final String status;
  final String? providerId;
  final AssignedDriver? assignedDriver;
  final RideLocationSnapshot? passengerLocation;
  final DateTime createdAt;
  final DateTime updatedAt;

  /// Valor entregue ao motorista quando o cliente cancela a viagem atribuída.
  final double cancellationFee;
  final DateTime? waitingStartedAt;
  final DateTime? waitingFreeUntil;
  final int? waitingSeconds;
  final double waitingFee;
  final double totalAmount;
  final String? startPin;

  /// Segredo de cliente Stripe de uso imediato, retornado apenas ao criar a corrida.
  final String? paymentIntentClientSecret;

  /// Prestadores notificados no despacho, antes do aceite.
  final List<NotifiedDriver> notifiedDrivers;

  ServiceRequest({
    required this.id,
    required this.clientId,
    required this.title,
    required this.category,
    required this.originLat,
    required this.originLng,
    required this.originAddress,
    this.destLat,
    this.destLng,
    this.destAddress,
    this.suggestedPrice,
    this.baseFare,
    this.finalAmount = 0.0,
    this.fareAdjustments = const [],
    this.paymentMethod = 'CASH',
    this.paymentStatus = 'PENDING',
    this.paidAt,
    required this.status,
    this.providerId,
    this.assignedDriver,
    this.passengerLocation,
    required this.createdAt,
    required this.updatedAt,
    this.cancellationFee = 0.0,
    this.waitingStartedAt,
    this.waitingFreeUntil,
    this.waitingSeconds,
    this.waitingFee = 0.0,
    this.totalAmount = 0.0,
    this.startPin,
    this.paymentIntentClientSecret,
    this.notifiedDrivers = const [],
  });

  bool get canShowStartPin =>
      status == 'ARRIVED' && (startPin?.isNotEmpty ?? false);

  factory ServiceRequest.fromJson(Map<String, dynamic> json) => ServiceRequest(
    id: json['id'] as String,
    clientId: json['clientId'] as String,
    title: json['title'] as String,
    category: json['category'] as String,
    originLat: _requiredJsonDouble(json['originLat'], 'originLat'),
    originLng: _requiredJsonDouble(json['originLng'], 'originLng'),
    originAddress: json['originAddress'] as String,
    destLat: _jsonDouble(json['destLat']),
    destLng: _jsonDouble(json['destLng']),
    destAddress: json['destAddress'] as String?,
    suggestedPrice: json['suggestedPrice'] != null
        ? _jsonDouble(json['suggestedPrice'])
        : null,
    baseFare: _jsonDouble(json['baseFare']),
    finalAmount:
        _jsonDouble(json['finalAmount']) ??
        _jsonDouble(json['totalAmount']) ??
        0.0,
    fareAdjustments: (json['fareAdjustments'] as List<dynamic>? ?? const [])
        .whereType<Map<String, dynamic>>()
        .map(FareAdjustment.fromJson)
        .toList(),
    paymentMethod: json['paymentMethod'] as String? ?? 'CASH',
    paymentStatus: json['paymentStatus'] as String? ?? 'PENDING',
    paidAt: json['paidAt'] != null
        ? DateTime.tryParse(json['paidAt'] as String)
        : null,
    status: json['status'] as String,
    providerId: json['providerId'] as String?,
    assignedDriver: json['assignedDriver'] is Map<String, dynamic>
        ? AssignedDriver.fromJson(
            json['assignedDriver'] as Map<String, dynamic>,
          )
        : null,
    passengerLocation: json['passengerLocation'] is Map<String, dynamic>
        ? RideLocationSnapshot.fromJson(
            json['passengerLocation'] as Map<String, dynamic>,
          )
        : null,
    createdAt: _jsonDate(json['createdAt']),
    updatedAt: _jsonDate(json['updatedAt']),
    cancellationFee: _jsonDouble(json['cancellationFee']) ?? 0.0,
    waitingStartedAt: json['waitingStartedAt'] != null
        ? DateTime.tryParse(json['waitingStartedAt'] as String)
        : null,
    waitingFreeUntil: json['waitingFreeUntil'] != null
        ? DateTime.tryParse(json['waitingFreeUntil'] as String)
        : null,
    waitingSeconds: _jsonInt(json['waitingSeconds']),
    waitingFee: _jsonDouble(json['waitingFee']) ?? 0.0,
    totalAmount: _jsonDouble(json['totalAmount']) ?? 0.0,
    startPin: json['startPin'] as String?,
    paymentIntentClientSecret: json['paymentIntentClientSecret'] as String?,
    notifiedDrivers: (json['notifiedDrivers'] as List<dynamic>? ?? const [])
        .whereType<Map<String, dynamic>>()
        .map(NotifiedDriver.fromJson)
        .toList(),
  );

  Map<String, dynamic> toJson() => {
    'id': id,
    'clientId': clientId,
    'title': title,
    'category': category,
    'originLat': originLat,
    'originLng': originLng,
    'originAddress': originAddress,
    'destLat': destLat,
    'destLng': destLng,
    'destAddress': destAddress,
    'suggestedPrice': suggestedPrice,
    'baseFare': baseFare,
    'finalAmount': finalAmount,
    'status': status,
    'providerId': providerId,
    'cancellationFee': cancellationFee,
    'createdAt': createdAt.toIso8601String(),
    'updatedAt': updatedAt.toIso8601String(),
  };

  ServiceRequest copyWith({
    String? id,
    String? clientId,
    String? title,
    String? category,
    double? originLat,
    double? originLng,
    String? originAddress,
    double? destLat,
    double? destLng,
    String? destAddress,
    double? suggestedPrice,
    double? baseFare,
    double? finalAmount,
    List<FareAdjustment>? fareAdjustments,
    String? paymentMethod,
    String? paymentStatus,
    DateTime? paidAt,
    String? status,
    String? providerId,
    AssignedDriver? assignedDriver,
    RideLocationSnapshot? passengerLocation,
    DateTime? createdAt,
    DateTime? updatedAt,
    double? cancellationFee,
    DateTime? waitingStartedAt,
    DateTime? waitingFreeUntil,
    int? waitingSeconds,
    double? waitingFee,
    double? totalAmount,
    String? startPin,
    String? paymentIntentClientSecret,
  }) {
    return ServiceRequest(
      id: id ?? this.id,
      clientId: clientId ?? this.clientId,
      title: title ?? this.title,
      category: category ?? this.category,
      originLat: originLat ?? this.originLat,
      originLng: originLng ?? this.originLng,
      originAddress: originAddress ?? this.originAddress,
      destLat: destLat ?? this.destLat,
      destLng: destLng ?? this.destLng,
      destAddress: destAddress ?? this.destAddress,
      suggestedPrice: suggestedPrice ?? this.suggestedPrice,
      baseFare: baseFare ?? this.baseFare,
      finalAmount: finalAmount ?? this.finalAmount,
      fareAdjustments: fareAdjustments ?? this.fareAdjustments,
      paymentMethod: paymentMethod ?? this.paymentMethod,
      paymentStatus: paymentStatus ?? this.paymentStatus,
      paidAt: paidAt ?? this.paidAt,
      status: status ?? this.status,
      providerId: providerId ?? this.providerId,
      assignedDriver: assignedDriver ?? this.assignedDriver,
      passengerLocation: passengerLocation ?? this.passengerLocation,
      createdAt: createdAt ?? this.createdAt,
      updatedAt: updatedAt ?? this.updatedAt,
      cancellationFee: cancellationFee ?? this.cancellationFee,
      waitingStartedAt: waitingStartedAt ?? this.waitingStartedAt,
      waitingFreeUntil: waitingFreeUntil ?? this.waitingFreeUntil,
      waitingSeconds: waitingSeconds ?? this.waitingSeconds,
      waitingFee: waitingFee ?? this.waitingFee,
      totalAmount: totalAmount ?? this.totalAmount,
      startPin: startPin ?? this.startPin,
      paymentIntentClientSecret:
          paymentIntentClientSecret ?? this.paymentIntentClientSecret,
    );
  }
}

class FareAdjustment {
  final String type;
  final String reason;
  final double amount;

  const FareAdjustment({
    required this.type,
    required this.reason,
    required this.amount,
  });

  factory FareAdjustment.fromJson(Map<String, dynamic> json) => FareAdjustment(
    type: json['type'] as String? ?? 'OTHER',
    reason: json['reason'] as String? ?? 'Adicional da viagem',
    amount: _jsonDouble(json['amount']) ?? 0.0,
  );
}

class AssignedDriver {
  final String id;
  final String name;
  final String vehicleType;
  final String? avatarUrl;
  final double ratingAvg;
  final int ratingCount;
  final int completedTrips;
  final String? vehicleBrand;
  final String? vehicleModel;
  final String? vehicleColor;
  final String? vehicleYear;
  final String? vehiclePlate;
  final double? lat;
  final double? lng;
  final double? speedKmh;
  final DateTime? locationUpdatedAt;

  const AssignedDriver({
    required this.id,
    required this.name,
    required this.vehicleType,
    this.avatarUrl,
    this.ratingAvg = 0,
    this.ratingCount = 0,
    this.completedTrips = 0,
    this.vehicleBrand,
    this.vehicleModel,
    this.vehicleColor,
    this.vehicleYear,
    this.vehiclePlate,
    this.lat,
    this.lng,
    this.speedKmh,
    this.locationUpdatedAt,
  });

  factory AssignedDriver.fromJson(Map<String, dynamic> json) => AssignedDriver(
    id: json['id'] as String,
    name: json['name'] as String? ?? 'Motorista',
    vehicleType: json['vehicleType'] as String? ?? 'carro',
    avatarUrl: json['avatarUrl'] as String?,
    ratingAvg: _jsonDouble(json['ratingAvg']) ?? 0,
    ratingCount: _jsonInt(json['ratingCount']) ?? 0,
    completedTrips: _jsonInt(json['completedTrips']) ?? 0,
    vehicleBrand: json['vehicleBrand'] as String?,
    vehicleModel: json['vehicleModel'] as String?,
    vehicleColor: json['vehicleColor'] as String?,
    vehicleYear: json['vehicleYear'] as String?,
    vehiclePlate: json['vehiclePlate'] as String?,
    lat: _jsonDouble(json['lat']),
    lng: _jsonDouble(json['lng']),
    speedKmh: _jsonDouble(json['speedKmh']),
    locationUpdatedAt: json['locationUpdatedAt'] is String
        ? DateTime.tryParse(json['locationUpdatedAt'] as String)
        : null,
  );

  AssignedDriver copyWith({
    String? id,
    String? name,
    String? vehicleType,
    String? vehicleBrand,
    String? vehicleModel,
    String? vehicleColor,
    String? vehicleYear,
    String? vehiclePlate,
    double? lat,
    double? lng,
    double? speedKmh,
    DateTime? locationUpdatedAt,
  }) {
    return AssignedDriver(
      id: id ?? this.id,
      name: name ?? this.name,
      vehicleType: vehicleType ?? this.vehicleType,
      avatarUrl: avatarUrl ?? avatarUrl,
      ratingAvg: ratingAvg,
      ratingCount: ratingCount,
      completedTrips: completedTrips,
      vehicleBrand: vehicleBrand ?? this.vehicleBrand,
      vehicleModel: vehicleModel ?? this.vehicleModel,
      vehicleColor: vehicleColor ?? this.vehicleColor,
      vehicleYear: vehicleYear ?? this.vehicleYear,
      vehiclePlate: vehiclePlate ?? this.vehiclePlate,
      lat: lat ?? this.lat,
      lng: lng ?? this.lng,
      speedKmh: speedKmh ?? this.speedKmh,
      locationUpdatedAt: locationUpdatedAt ?? this.locationUpdatedAt,
    );
  }
}

class RideLocationSnapshot {
  final double lat;
  final double lng;
  final DateTime? updatedAt;

  const RideLocationSnapshot({
    required this.lat,
    required this.lng,
    this.updatedAt,
  });

  factory RideLocationSnapshot.fromJson(Map<String, dynamic> json) =>
      RideLocationSnapshot(
        lat: _requiredJsonDouble(json['lat'], 'passengerLocation.lat'),
        lng: _requiredJsonDouble(json['lng'], 'passengerLocation.lng'),
        updatedAt: json['updatedAt'] is String
            ? DateTime.tryParse(json['updatedAt'] as String)
            : null,
      );
}

/// Prestador notificado no despacho, ainda sem aceite da corrida.
///
/// Não traz telefone nem avaliações: apenas o suficiente para o passageiro
/// enxergar o veículo e o nome de quem está recebendo a notificação.
class NotifiedDriver {
  final String id;
  final String name;
  final String vehicleType;
  final String? avatarUrl;
  final String? vehicleModel;
  final String? vehicleColor;
  final String? vehiclePlate;
  final double? lat;
  final double? lng;
  final double? speedKmh;
  final DateTime? locationUpdatedAt;

  const NotifiedDriver({
    required this.id,
    required this.name,
    required this.vehicleType,
    this.avatarUrl,
    this.vehicleModel,
    this.vehicleColor,
    this.vehiclePlate,
    this.lat,
    this.lng,
    this.speedKmh,
    this.locationUpdatedAt,
  });

  bool get isMoto => vehicleType.toLowerCase() == 'moto';

  factory NotifiedDriver.fromJson(Map<String, dynamic> json) => NotifiedDriver(
    id: json['id'] as String,
    name: json['name'] as String? ?? 'Motorista',
    vehicleType: json['vehicleType'] as String? ?? 'carro',
    avatarUrl: json['avatarUrl'] as String?,
    vehicleModel: json['vehicleModel'] as String?,
    vehicleColor: json['vehicleColor'] as String?,
    vehiclePlate: json['vehiclePlate'] as String?,
    lat: _jsonDouble(json['lat']),
    lng: _jsonDouble(json['lng']),
  );
}

class RideLocationSnapshot {
  final double lat;
  final double lng;
  final DateTime? updatedAt;

  const RideLocationSnapshot({
    required this.lat,
    required this.lng,
    this.updatedAt,
  });

  factory RideLocationSnapshot.fromJson(Map<String, dynamic> json) =>
      RideLocationSnapshot(
        lat: _requiredJsonDouble(json['lat'], 'passengerLocation.lat'),
        lng: _requiredJsonDouble(json['lng'], 'passengerLocation.lng'),
        updatedAt: json['updatedAt'] is String
            ? DateTime.tryParse(json['updatedAt'] as String)
            : null,
      );
}

/// Prestador notificado no despacho, ainda sem aceite da corrida.
///
/// Não traz telefone nem avaliações: apenas o suficiente para o passageiro
/// enxergar o veículo e o nome de quem está recebendo a notificação.
class NotifiedDriver {
  final String id;
  final String name;
  final String vehicleType;
  final String? avatarUrl;
  final String? vehicleModel;
  final String? vehicleColor;
  final String? vehiclePlate;
  final double? lat;
  final double? lng;

  const NotifiedDriver({
    required this.id,
    required this.name,
    required this.vehicleType,
    this.avatarUrl,
    this.vehicleModel,
    this.vehicleColor,
    this.vehiclePlate,
    this.lat,
    this.lng,
  });

  bool get isMoto => vehicleType.toLowerCase() == 'moto';

  factory NotifiedDriver.fromJson(Map<String, dynamic> json) => NotifiedDriver(
    id: json['id'] as String,
    name: json['name'] as String? ?? 'Motorista',
    vehicleType: json['vehicleType'] as String? ?? 'carro',
    avatarUrl: json['avatarUrl'] as String?,
    vehicleModel: json['vehicleModel'] as String?,
    vehicleColor: json['vehicleColor'] as String?,
    vehiclePlate: json['vehiclePlate'] as String?,
    lat: _jsonDouble(json['lat']),
    lng: _jsonDouble(json['lng']),
  );
}

class ServiceOffer {
  final String id;
  final String serviceRequestId;
  final String providerId;
  final double price;
  final String status;
  final String? message;
  final DateTime createdAt;

  ServiceOffer({
    required this.id,
    required this.serviceRequestId,
    required this.providerId,
    required this.price,
    required this.status,
    this.message,
    required this.createdAt,
  });

  factory ServiceOffer.fromJson(Map<String, dynamic> json) => ServiceOffer(
    id: json['id'] as String,
    serviceRequestId: json['serviceRequestId'] as String,
    providerId: json['providerId'] as String,
    price: _requiredJsonDouble(json['price'], 'price'),
    status: json['status'] as String,
    message: json['message'] as String?,
    createdAt: _jsonDate(json['createdAt']),
  );
}
