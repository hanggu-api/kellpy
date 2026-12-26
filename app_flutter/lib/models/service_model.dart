import 'dart:convert';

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

class RideCancellationProposal {
  const RideCancellationProposal({
    required this.id,
    required this.status,
    required this.reason,
    required this.amountCents,
    this.requestType = 'DRIVER_CANCELLATION',
  });

  final String id;
  final String status;
  final String reason;
  final int amountCents;
  final String requestType;

  factory RideCancellationProposal.fromJson(Map<String, dynamic> json) =>
      RideCancellationProposal(
        id: json['id'] as String,
        status: json['status'] as String,
        reason: json['reason'] as String? ?? '',
        amountCents: _jsonInt(json['amountCents']) ?? 0,
        requestType: json['requestType'] as String? ?? 'DRIVER_CANCELLATION',
      );

  Map<String, dynamic> toJson() => {
    'id': id,
    'status': status,
    'reason': reason,
    'amountCents': amountCents,
    'requestType': requestType,
  };
}

class RideCancellationPolicySnapshot {
  const RideCancellationPolicySnapshot({
    required this.movementThresholdM,
    required this.movementFeeCents,
    required this.movementFeePercent,
    required this.stationaryWaitSeconds,
    required this.movingWaitSeconds,
    required this.arrivalFeePercent,
    required this.noShowFeePercent,
  });

  final int movementThresholdM;
  final int movementFeeCents;
  final int movementFeePercent;
  final int stationaryWaitSeconds;
  final int movingWaitSeconds;
  final int arrivalFeePercent;
  final int noShowFeePercent;

  static RideCancellationPolicySnapshot? tryParse(dynamic value) {
    if (value is! String) return null;
    try {
      final decoded = jsonDecode(value);
      if (decoded is! Map<String, dynamic>) return null;
      int? readInteger(String key) {
        final number = decoded[key];
        if (number is int) return number;
        if (number is num &&
            number.isFinite &&
            number == number.roundToDouble()) {
          return number.toInt();
        }
        return null;
      }

      final movementThresholdM = readInteger('movementThresholdM');
      final movementFeeCents = readInteger('movementFeeCents');
      final movementFeePercent = readInteger('movementFeePercent');
      final stationaryWaitSeconds = readInteger('stationaryWaitSeconds');
      final movingWaitSeconds = readInteger('movingWaitSeconds');
      final arrivalFeePercent = readInteger('arrivalFeePercent');
      final noShowFeePercent = readInteger('noShowFeePercent');
      if (movementThresholdM == null ||
          movementThresholdM < 50 ||
          movementThresholdM > 20000 ||
          movementFeeCents == null ||
          movementFeeCents < 0 ||
          movementFeeCents > 100000 ||
          movementFeePercent == null ||
          movementFeePercent < 0 ||
          movementFeePercent > 100 ||
          stationaryWaitSeconds == null ||
          stationaryWaitSeconds < 60 ||
          stationaryWaitSeconds > 3600 ||
          movingWaitSeconds == null ||
          movingWaitSeconds < stationaryWaitSeconds ||
          movingWaitSeconds > 3600 ||
          arrivalFeePercent == null ||
          arrivalFeePercent < 0 ||
          arrivalFeePercent > 100 ||
          noShowFeePercent == null ||
          noShowFeePercent < 0 ||
          noShowFeePercent > 100 ||
          (movementFeePercent > 0 && movementFeeCents > 0)) {
        return null;
      }
      return RideCancellationPolicySnapshot(
        movementThresholdM: movementThresholdM,
        movementFeeCents: movementFeeCents,
        movementFeePercent: movementFeePercent,
        stationaryWaitSeconds: stationaryWaitSeconds,
        movingWaitSeconds: movingWaitSeconds,
        arrivalFeePercent: arrivalFeePercent,
        noShowFeePercent: noShowFeePercent,
      );
    } on FormatException {
      return null;
    }
  }

  Map<String, int> toJson() => {
    'movementThresholdM': movementThresholdM,
    'movementFeeCents': movementFeeCents,
    'movementFeePercent': movementFeePercent,
    'stationaryWaitSeconds': stationaryWaitSeconds,
    'movingWaitSeconds': movingWaitSeconds,
    'arrivalFeePercent': arrivalFeePercent,
    'noShowFeePercent': noShowFeePercent,
  };
}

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
  final String pointTender;
  final String paymentStatus;
  final String? pointCashFallbackStatus;
  final DateTime? paidAt;
  final String status;
  final String? providerId;
  final AssignedDriver? assignedDriver;
  final RideLocationSnapshot? passengerLocation;
  final double? driverDistanceM;
  final DateTime createdAt;
  final DateTime updatedAt;

  /// Valor entregue ao motorista quando o cliente cancela a viagem atribuída.
  final double cancellationFee;
  final String? cancellationReason;
  final RideCancellationPolicySnapshot? cancellationPolicy;
  final RideCancellationProposal? cancellationProposal;
  final DateTime? waitingStartedAt;
  final DateTime? waitingFreeUntil;
  final int? waitingSeconds;
  final double waitingFee;
  final double totalAmount;
  final String? startPin;
  final DateTime? scheduledFor;
  final bool quietRide;
  final bool extraLuggage;
  final List<RideStop> stops;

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
    this.pointTender = 'PIX',
    this.paymentStatus = 'PENDING',
    this.pointCashFallbackStatus,
    this.paidAt,
    required this.status,
    this.providerId,
    this.assignedDriver,
    this.passengerLocation,
    this.driverDistanceM,
    required this.createdAt,
    required this.updatedAt,
    this.cancellationFee = 0.0,
    this.cancellationReason,
    this.cancellationPolicy,
    this.cancellationProposal,
    this.waitingStartedAt,
    this.waitingFreeUntil,
    this.waitingSeconds,
    this.waitingFee = 0.0,
    this.totalAmount = 0.0,
    this.startPin,
    this.scheduledFor,
    this.quietRide = false,
    this.extraLuggage = false,
    this.stops = const [],
    this.paymentIntentClientSecret,
    this.notifiedDrivers = const [],
  });

  bool get canShowStartPin =>
      status == 'ARRIVED' && (startPin?.isNotEmpty ?? false);

  double? get cancellationFeePreview {
    if (!const {'ACCEPTED', 'MISSED_PICKUP', 'ARRIVED'}.contains(status) ||
        paymentStatus == 'PAID') {
      return null;
    }

    final policy = cancellationPolicy;
    final fare = finalAmount > 0
        ? finalAmount
        : suggestedPrice ?? baseFare ?? 0;
    if (policy == null || !fare.isFinite || fare <= 0) return null;

    final fareCents = (fare * 100).round();
    final feeCents = switch (status) {
      'ARRIVED' => (fareCents * policy.arrivalFeePercent / 100).round(),
      'ACCEPTED' || 'MISSED_PICKUP'
          when driverDistanceM != null &&
              driverDistanceM! >= policy.movementThresholdM =>
        policy.movementFeePercent > 0
            ? (fareCents * policy.movementFeePercent / 100).round()
            : policy.movementFeeCents,
      _ => 0,
    };
    return feeCents > 0 ? feeCents / 100 : null;
  }

  String? get cancellationFeeLabel {
    if (paymentStatus == 'PAID') return null;
    final policy = cancellationPolicy;
    if (policy == null) return null;

    if (status == 'ARRIVED') {
      if (policy.arrivalFeePercent <= 0) return 'Cancelamento grátis';
      return cancellationFeePreview == null ? null : 'Taxa de cancelamento';
    }

    if (!const {'ACCEPTED', 'MISSED_PICKUP'}.contains(status)) return null;
    if (policy.movementFeePercent <= 0 && policy.movementFeeCents <= 0) {
      return 'Cancelamento grátis';
    }
    final distance = driverDistanceM;
    if (distance == null) return null;
    if (distance < policy.movementThresholdM) return 'Cancelamento grátis';
    return cancellationFeePreview == null ? null : 'Taxa de cancelamento';
  }

  ({double lat, double lng}) get pickupPhotoLocation {
    final driverLat = assignedDriver?.lat;
    final driverLng = assignedDriver?.lng;
    if (status == 'ARRIVED' && driverLat != null && driverLng != null) {
      return (lat: driverLat, lng: driverLng);
    }
    return (lat: originLat, lng: originLng);
  }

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
    pointTender: json['pointTender'] as String? ?? 'PIX',
    paymentStatus: json['paymentStatus'] as String? ?? 'PENDING',
    pointCashFallbackStatus: json['pointCashFallbackStatus'] as String?,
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
    driverDistanceM: _jsonDouble(json['driverDistanceM']),
    createdAt: _jsonDate(json['createdAt']),
    updatedAt: _jsonDate(json['updatedAt']),
    cancellationFee: _jsonDouble(json['cancellationFee']) ?? 0.0,
    cancellationReason: json['cancellationReason'] as String?,
    cancellationPolicy: RideCancellationPolicySnapshot.tryParse(
      json['cancellationPolicySnapshot'],
    ),
    cancellationProposal: json['cancellationProposal'] is Map<String, dynamic>
        ? RideCancellationProposal.fromJson(
            json['cancellationProposal'] as Map<String, dynamic>,
          )
        : null,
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
    scheduledFor: json['scheduledFor'] is String
        ? DateTime.tryParse(json['scheduledFor'] as String)
        : null,
    quietRide: json['quietRide'] as bool? ?? false,
    extraLuggage: json['extraLuggage'] as bool? ?? false,
    stops: (json['stops'] as List<dynamic>? ?? const [])
        .whereType<Map<String, dynamic>>()
        .map(RideStop.fromJson)
        .toList(growable: false),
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
    'driverDistanceM': driverDistanceM,
    'cancellationFee': cancellationFee,
    'cancellationReason': cancellationReason,
    if (cancellationPolicy != null)
      'cancellationPolicySnapshot': jsonEncode(cancellationPolicy!.toJson()),
    'cancellationProposal': cancellationProposal?.toJson(),
    'scheduledFor': scheduledFor?.toIso8601String(),
    'quietRide': quietRide,
    'extraLuggage': extraLuggage,
    'paymentMethod': paymentMethod,
    'pointTender': pointTender,
    'paymentStatus': paymentStatus,
    'pointCashFallbackStatus': pointCashFallbackStatus,
    'stops': stops.map((stop) => stop.toJson()).toList(growable: false),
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
    String? pointTender,
    String? paymentStatus,
    String? pointCashFallbackStatus,
    DateTime? paidAt,
    String? status,
    String? providerId,
    AssignedDriver? assignedDriver,
    RideLocationSnapshot? passengerLocation,
    double? driverDistanceM,
    DateTime? createdAt,
    DateTime? updatedAt,
    double? cancellationFee,
    String? cancellationReason,
    RideCancellationPolicySnapshot? cancellationPolicy,
    RideCancellationProposal? cancellationProposal,
    DateTime? waitingStartedAt,
    DateTime? waitingFreeUntil,
    int? waitingSeconds,
    double? waitingFee,
    double? totalAmount,
    String? startPin,
    String? paymentIntentClientSecret,
    DateTime? scheduledFor,
    bool? quietRide,
    bool? extraLuggage,
    List<RideStop>? stops,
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
      pointTender: pointTender ?? this.pointTender,
      paymentStatus: paymentStatus ?? this.paymentStatus,
      pointCashFallbackStatus:
          pointCashFallbackStatus ?? this.pointCashFallbackStatus,
      paidAt: paidAt ?? this.paidAt,
      status: status ?? this.status,
      providerId: providerId ?? this.providerId,
      assignedDriver: assignedDriver ?? this.assignedDriver,
      passengerLocation: passengerLocation ?? this.passengerLocation,
      driverDistanceM: driverDistanceM ?? this.driverDistanceM,
      createdAt: createdAt ?? this.createdAt,
      updatedAt: updatedAt ?? this.updatedAt,
      cancellationFee: cancellationFee ?? this.cancellationFee,
      cancellationReason: cancellationReason ?? this.cancellationReason,
      cancellationPolicy: cancellationPolicy ?? this.cancellationPolicy,
      cancellationProposal: cancellationProposal ?? this.cancellationProposal,
      waitingStartedAt: waitingStartedAt ?? this.waitingStartedAt,
      waitingFreeUntil: waitingFreeUntil ?? this.waitingFreeUntil,
      waitingSeconds: waitingSeconds ?? this.waitingSeconds,
      waitingFee: waitingFee ?? this.waitingFee,
      totalAmount: totalAmount ?? this.totalAmount,
      startPin: startPin ?? this.startPin,
      scheduledFor: scheduledFor ?? this.scheduledFor,
      quietRide: quietRide ?? this.quietRide,
      extraLuggage: extraLuggage ?? this.extraLuggage,
      stops: stops ?? this.stops,
      paymentIntentClientSecret:
          paymentIntentClientSecret ?? this.paymentIntentClientSecret,
    );
  }
}

class RideStop {
  const RideStop({
    required this.id,
    required this.sequence,
    required this.address,
    required this.lat,
    required this.lng,
    this.arrivedAt,
    this.completedAt,
  });

  final String id;
  final int sequence;
  final String address;
  final double lat;
  final double lng;
  final DateTime? arrivedAt;
  final DateTime? completedAt;

  bool get isCompleted => completedAt != null;

  factory RideStop.fromJson(Map<String, dynamic> json) => RideStop(
    id: json['id'] as String,
    sequence: _jsonInt(json['sequence']) ?? 0,
    address: json['address'] as String,
    lat: _requiredJsonDouble(json['lat'], 'stop.lat'),
    lng: _requiredJsonDouble(json['lng'], 'stop.lng'),
    arrivedAt: json['arrivedAt'] is String
        ? DateTime.tryParse(json['arrivedAt'] as String)
        : null,
    completedAt: json['completedAt'] is String
        ? DateTime.tryParse(json['completedAt'] as String)
        : null,
  );

  Map<String, dynamic> toJson() => {
    'id': id,
    'sequence': sequence,
    'address': address,
    'lat': lat,
    'lng': lng,
    'arrivedAt': arrivedAt?.toIso8601String(),
    'completedAt': completedAt?.toIso8601String(),
  };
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
  final double? heading;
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
    this.heading,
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
    heading: _jsonDouble(json['heading']),
    speedKmh: _jsonDouble(json['speedKmh']),
    locationUpdatedAt: json['locationUpdatedAt'] is String
        ? DateTime.tryParse(json['locationUpdatedAt'] as String)
        : null,
  );

  AssignedDriver copyWith({
    String? id,
    String? name,
    String? vehicleType,
    String? avatarUrl,
    String? vehicleBrand,
    String? vehicleModel,
    String? vehicleColor,
    String? vehicleYear,
    String? vehiclePlate,
    double? lat,
    double? lng,
    double? heading,
    double? speedKmh,
    DateTime? locationUpdatedAt,
  }) {
    return AssignedDriver(
      id: id ?? this.id,
      name: name ?? this.name,
      vehicleType: vehicleType ?? this.vehicleType,
      avatarUrl: avatarUrl ?? this.avatarUrl,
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
      heading: heading ?? this.heading,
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
/// Não traz telefone nem avaliações: apenas os dados de perfil e veículo
/// necessários para identificar quem está recebendo a notificação.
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
