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
  final String paymentMethod;
  final String paymentStatus;
  final DateTime? paidAt;
  final String status;
  final String? providerId;
  final AssignedDriver? assignedDriver;
  final DateTime createdAt;
  final DateTime updatedAt;
  /// Valor entregue ao motorista quando o cliente cancela a viagem atribuída.
  final double cancellationFee;
  final DateTime? waitingStartedAt;
  final DateTime? waitingFreeUntil;
  final int? waitingSeconds;
  final double waitingFee;
  final double totalAmount;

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
    this.paymentMethod = 'CASH',
    this.paymentStatus = 'PENDING',
    this.paidAt,
    required this.status,
    this.providerId,
    this.assignedDriver,
    required this.createdAt,
    required this.updatedAt,
    this.cancellationFee = 0.0,
    this.waitingStartedAt,
    this.waitingFreeUntil,
    this.waitingSeconds,
    this.waitingFee = 0.0,
    this.totalAmount = 0.0,
  });

  factory ServiceRequest.fromJson(Map<String, dynamic> json) => ServiceRequest(
    id: json['id'] as String,
    clientId: json['clientId'] as String,
    title: json['title'] as String,
    category: json['category'] as String,
    originLat: (json['originLat'] as num).toDouble(),
    originLng: (json['originLng'] as num).toDouble(),
    originAddress: json['originAddress'] as String,
    destLat: (json['destLat'] as num?)?.toDouble(),
    destLng: (json['destLng'] as num?)?.toDouble(),
    destAddress: json['destAddress'] as String?,
    suggestedPrice: json['suggestedPrice'] != null
        ? (json['suggestedPrice'] as num).toDouble()
        : null,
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
    createdAt: DateTime.parse(json['createdAt'] as String),
    updatedAt: DateTime.parse(json['updatedAt'] as String),
    cancellationFee: (json['cancellationFee'] as num?)?.toDouble() ?? 0.0,
    waitingStartedAt: json['waitingStartedAt'] != null ? DateTime.tryParse(json['waitingStartedAt'] as String) : null,
    waitingFreeUntil: json['waitingFreeUntil'] != null ? DateTime.tryParse(json['waitingFreeUntil'] as String) : null,
    waitingSeconds: (json['waitingSeconds'] as num?)?.toInt(),
    waitingFee: (json['waitingFee'] as num?)?.toDouble() ?? 0.0,
    totalAmount: (json['totalAmount'] as num?)?.toDouble() ?? 0.0,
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
    String? paymentMethod,
    String? paymentStatus,
    DateTime? paidAt,
    String? status,
    String? providerId,
    AssignedDriver? assignedDriver,
    DateTime? createdAt,
    DateTime? updatedAt,
    double? cancellationFee,
    DateTime? waitingStartedAt,
    DateTime? waitingFreeUntil,
    int? waitingSeconds,
    double? waitingFee,
    double? totalAmount,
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
      paymentMethod: paymentMethod ?? this.paymentMethod,
      paymentStatus: paymentStatus ?? this.paymentStatus,
      paidAt: paidAt ?? this.paidAt,
      status: status ?? this.status,
      providerId: providerId ?? this.providerId,
      assignedDriver: assignedDriver ?? this.assignedDriver,
      createdAt: createdAt ?? this.createdAt,
      updatedAt: updatedAt ?? this.updatedAt,
      cancellationFee: cancellationFee ?? this.cancellationFee,
      waitingStartedAt: waitingStartedAt ?? this.waitingStartedAt,
      waitingFreeUntil: waitingFreeUntil ?? this.waitingFreeUntil,
      waitingSeconds: waitingSeconds ?? this.waitingSeconds,
      waitingFee: waitingFee ?? this.waitingFee,
      totalAmount: totalAmount ?? this.totalAmount,
    );
  }
}

class AssignedDriver {
  final String id;
  final String name;
  final String vehicleType;
  final String? vehicleModel;
  final String? vehicleColor;
  final String? vehiclePlate;
  final double? lat;
  final double? lng;

  const AssignedDriver({
    required this.id,
    required this.name,
    required this.vehicleType,
    this.vehicleModel,
    this.vehicleColor,
    this.vehiclePlate,
    this.lat,
    this.lng,
  });

  factory AssignedDriver.fromJson(Map<String, dynamic> json) => AssignedDriver(
    id: json['id'] as String,
    name: json['name'] as String? ?? 'Motorista',
    vehicleType: json['vehicleType'] as String? ?? 'carro',
    vehicleModel: json['vehicleModel'] as String?,
    vehicleColor: json['vehicleColor'] as String?,
    vehiclePlate: json['vehiclePlate'] as String?,
    lat: (json['lat'] as num?)?.toDouble(),
    lng: (json['lng'] as num?)?.toDouble(),
  );

  AssignedDriver copyWith({
    String? id,
    String? name,
    String? vehicleType,
    String? vehicleModel,
    String? vehicleColor,
    String? vehiclePlate,
    double? lat,
    double? lng,
  }) {
    return AssignedDriver(
      id: id ?? this.id,
      name: name ?? this.name,
      vehicleType: vehicleType ?? this.vehicleType,
      vehicleModel: vehicleModel ?? this.vehicleModel,
      vehicleColor: vehicleColor ?? this.vehicleColor,
      vehiclePlate: vehiclePlate ?? this.vehiclePlate,
      lat: lat ?? this.lat,
      lng: lng ?? this.lng,
    );
  }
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
    price: (json['price'] as num).toDouble(),
    status: json['status'] as String,
    message: json['message'] as String?,
    createdAt: DateTime.parse(json['createdAt'] as String),
  );
}
