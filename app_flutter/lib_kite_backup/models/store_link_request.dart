class StoreLinkRequest {
  const StoreLinkRequest({
    required this.id,
    required this.storeName,
    required this.storeAddress,
    required this.storePhone,
    required this.status,
    required this.createdAt,
    this.requestType = 'LINK',
    this.sourcePlaceId,
    this.businessCategoryId,
    this.reviewReason,
    this.reviewedAt,
  });

  final String id;
  final String storeName;
  final String storeAddress;
  final String storePhone;
  final String status;
  final String createdAt;
  final String requestType;
  final String? sourcePlaceId;
  final String? businessCategoryId;
  final String? reviewReason;
  final String? reviewedAt;

  factory StoreLinkRequest.fromJson(Map<String, dynamic> json) {
    final id = json['id'];
    final storeName = json['storeName'];
    final storeAddress = json['storeAddress'];
    final storePhone = json['storePhone'];
    final status = json['status'];
    final createdAt = json['createdAt'];
    final requestType = json['requestType'] ?? 'LINK';
    final sourcePlaceId = json['sourcePlaceId'];
    final businessCategoryId = json['businessCategoryId'];
    final reviewReason = json['reviewReason'];
    final reviewedAt = json['reviewedAt'];
    if (id is! String ||
        storeName is! String ||
        storeAddress is! String ||
        storePhone is! String ||
        status is! String ||
        !const {'PENDING', 'APPROVED', 'REJECTED'}.contains(status) ||
        createdAt is! String ||
        !const {'LINK', 'CREATE'}.contains(requestType) ||
        (sourcePlaceId != null && sourcePlaceId is! String) ||
        (businessCategoryId != null && businessCategoryId is! String) ||
        (reviewReason != null && reviewReason is! String) ||
        (reviewedAt != null && reviewedAt is! String)) {
      throw const FormatException(
        'Resposta inválida ao carregar a solicitação de vínculo.',
      );
    }

    return StoreLinkRequest(
      id: id,
      storeName: storeName,
      storeAddress: storeAddress,
      storePhone: storePhone,
      status: status,
      createdAt: createdAt,
      requestType: requestType as String,
      sourcePlaceId: sourcePlaceId as String?,
      businessCategoryId: businessCategoryId as String?,
      reviewReason: reviewReason as String?,
      reviewedAt: reviewedAt as String?,
    );
  }
}
