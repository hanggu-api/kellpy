class PharmacyPrescriptionRequest {
  const PharmacyPrescriptionRequest({
    required this.id,
    required this.storeId,
    required this.contentType,
    required this.sizeBytes,
    required this.status,
    required this.createdAt,
    this.storeName,
    this.customerId,
    this.reviewNote,
    this.reviewedAt,
  });

  final String id;
  final String storeId;
  final String contentType;
  final int sizeBytes;
  final String status;
  final String createdAt;
  final String? storeName;
  final String? customerId;
  final String? reviewNote;
  final String? reviewedAt;

  factory PharmacyPrescriptionRequest.fromJson(Map<String, dynamic> json) {
    final id = json['id'];
    final storeId = json['storeId'];
    final contentType = json['contentType'];
    final sizeBytes = json['sizeBytes'];
    final status = json['status'];
    final createdAt = json['createdAt'];
    if (id is! String ||
        storeId is! String ||
        contentType is! String ||
        sizeBytes is! num ||
        status is! String ||
        createdAt is! String) {
      throw const FormatException('Uma solicitação de receita está inválida.');
    }

    String? optionalText(String key) {
      final value = json[key];
      if (value == null) return null;
      if (value is! String) {
        throw const FormatException(
          'Uma solicitação de receita está inválida.',
        );
      }
      return value;
    }

    return PharmacyPrescriptionRequest(
      id: id,
      storeId: storeId,
      contentType: contentType,
      sizeBytes: sizeBytes.toInt(),
      status: status,
      createdAt: createdAt,
      storeName: optionalText('storeName'),
      customerId: optionalText('customerId'),
      reviewNote: optionalText('reviewNote'),
      reviewedAt: optionalText('reviewedAt'),
    );
  }
}
