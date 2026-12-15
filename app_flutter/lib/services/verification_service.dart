import 'dart:async';
import 'dart:convert';
import 'dart:typed_data';

import 'package:http/http.dart' as http;

import '../constants/api_config.dart';
import '../modules/media/media_upload_service.dart';

typedef TokenProvider = String? Function();

const verificationImageContentTypes = <String>{
  'image/avif',
  'image/bmp',
  'image/gif',
  'image/heic',
  'image/heif',
  'image/jpeg',
  'image/png',
  'image/tiff',
  'image/webp',
};

const verificationPreviewImageContentTypes = <String>{
  'image/bmp',
  'image/gif',
  'image/jpeg',
  'image/png',
  'image/webp',
};

String? detectVerificationAssetContentType(Uint8List bytes) {
  bool startsWith(List<int> signature) =>
      bytes.length >= signature.length &&
      signature.asMap().entries.every(
        (entry) => bytes[entry.key] == entry.value,
      );

  String ascii(int offset, int length) =>
      String.fromCharCodes(bytes.sublist(offset, offset + length));

  if (bytes.length >= 3 &&
      bytes[0] == 0xff &&
      bytes[1] == 0xd8 &&
      bytes[2] == 0xff) {
    return 'image/jpeg';
  }
  if (startsWith(const [0x89, 0x50, 0x4e, 0x47, 0x0d, 0x0a, 0x1a, 0x0a])) {
    return 'image/png';
  }
  if (bytes.length >= 12 && ascii(0, 4) == 'RIFF' && ascii(8, 4) == 'WEBP') {
    return 'image/webp';
  }
  if (bytes.length >= 6 &&
      (ascii(0, 6) == 'GIF87a' || ascii(0, 6) == 'GIF89a')) {
    return 'image/gif';
  }
  if (bytes.length >= 14 && ascii(0, 2) == 'BM') {
    return 'image/bmp';
  }
  if (bytes.length >= 4 &&
      ((ascii(0, 2) == 'II' &&
              (bytes[2] == 0x2a || bytes[2] == 0x2b) &&
              bytes[3] == 0) ||
          (ascii(0, 2) == 'MM' &&
              bytes[2] == 0 &&
              (bytes[3] == 0x2a || bytes[3] == 0x2b)))) {
    return 'image/tiff';
  }
  if (bytes.length >= 12 && ascii(4, 4) == 'ftyp') {
    final brands = <String>{
      for (var offset = 8; offset + 4 <= bytes.length; offset += 4)
        ascii(offset, 4),
    };
    if (brands.any(const {'avif', 'avis'}.contains)) return 'image/avif';
    if (brands.any(const {'heic', 'heix', 'hevc', 'hevx'}.contains)) {
      return 'image/heic';
    }
    if (brands.any(const {'heif', 'heis', 'mif1', 'msf1'}.contains)) {
      return 'image/heif';
    }
  }
  if (bytes.length >= 5 && ascii(0, 5) == '%PDF-') {
    return 'application/pdf';
  }
  return null;
}

/// Status da verificação de identidade/documentos/veículo do usuário.

class VerificationAssetStatus {
  final String id;
  final String type;
  final String? contentType;
  final String reviewStatus;
  final String? reviewReason;
  final DateTime? reviewedAt;
  final DateTime? createdAt;

  const VerificationAssetStatus({
    required this.id,
    required this.type,
    this.contentType,
    this.reviewStatus = 'PENDING',
    this.reviewReason,
    this.reviewedAt,
    this.createdAt,
  });

  factory VerificationAssetStatus.fromJson(Map<String, dynamic> json) {
    return VerificationAssetStatus(
      id: json['id'] as String? ?? json['type'] as String,
      type: json['type'] as String,
      contentType: json['contentType'] as String?,
      reviewStatus: json['reviewStatus'] as String? ?? 'PENDING',
      reviewReason: json['reviewReason'] as String?,
      reviewedAt: json['reviewedAt'] != null
          ? DateTime.tryParse(json['reviewedAt'] as String)
          : null,
      createdAt: json['createdAt'] != null
          ? DateTime.tryParse(json['createdAt'] as String)
          : null,
    );
  }
}

class VerificationStatusInfo {
  final bool configured;
  final String?
  status; // null = nunca iniciada; PENDING/IN_REVIEW/APPROVED/REJECTED
  final DateTime? consentAt;
  final DateTime? reviewedAt;
  final String? rejectionReason;
  final String? vehicleVerificationStatus;
  final DateTime? vehicleVerificationReviewedAt;
  final String? vehicleVerificationRejectionReason;
  final List<String> assetTypes; // tipos já enviados
  final Map<String, String> assetContentTypes;
  final List<VerificationAssetStatus> assets;
  final List<String> requiredAssets; // tipos obrigatórios para prestador

  final Map<String, String>? vehicle;

  const VerificationStatusInfo({
    required this.configured,
    this.status,
    this.consentAt,
    this.reviewedAt,
    this.rejectionReason,
    this.vehicleVerificationStatus,
    this.vehicleVerificationReviewedAt,
    this.vehicleVerificationRejectionReason,
    this.assetTypes = const [],
    this.assetContentTypes = const {},
    this.assets = const [],
    this.requiredAssets = const [],
    this.vehicle,
  });

  factory VerificationStatusInfo.fromJson(Map<String, dynamic> json) {
    final v = json['vehicle'] as Map<String, dynamic>?;
    final assetRows = (json['assets'] as List? ?? [])
        .map((asset) => Map<String, dynamic>.from(asset as Map))
        .toList(growable: false);
    final parsedAssets = assetRows
        .map(VerificationAssetStatus.fromJson)
        .toList(growable: false);
    return VerificationStatusInfo(
      configured: json['configured'] as bool? ?? false,
      status: json['status'] as String?,
      consentAt: json['consentAt'] != null
          ? DateTime.tryParse(json['consentAt'] as String)
          : null,
      reviewedAt: json['reviewedAt'] != null
          ? DateTime.tryParse(json['reviewedAt'] as String)
          : null,
      rejectionReason: json['rejectionReason'] as String?,
      vehicleVerificationStatus: json['vehicleVerificationStatus'] as String?,
      vehicleVerificationReviewedAt:
          json['vehicleVerificationReviewedAt'] != null
          ? DateTime.tryParse(json['vehicleVerificationReviewedAt'] as String)
          : null,
      vehicleVerificationRejectionReason:
          json['vehicleVerificationRejectionReason'] as String?,
      assetTypes: parsedAssets.map((asset) => asset.type).toList(),
      assetContentTypes: {
        for (final asset in parsedAssets)
          if (asset.contentType != null) asset.type: asset.contentType!,
      },
      assets: parsedAssets,
      requiredAssets: (json['requiredAssets'] as List? ?? [])
          .map((e) => e as String)
          .toList(),
      vehicle: v != null
          ? {
              'vehicleType': (v['vehicleType'] as String?) ?? '',
              'vehicleBrand': (v['vehicleBrand'] as String?) ?? '',
              'vehicleModel': (v['vehicleModel'] as String?) ?? '',
              'vehicleColor': (v['vehicleColor'] as String?) ?? '',
              'vehicleYear': (v['vehicleYear'] as String?) ?? '',
              'vehiclePlate': (v['vehiclePlate'] as String?) ?? '',
            }
          : null,
    );
  }

  bool get isApproved => status == 'APPROVED';
  bool get isPending => status == 'PENDING' || status == 'IN_REVIEW';
  bool get isVehicleApproved => vehicleVerificationStatus == 'APPROVED';
  bool get isVehiclePending =>
      vehicleVerificationStatus == 'PENDING' ||
      vehicleVerificationStatus == 'IN_REVIEW';
  bool hasAsset(String type) => assetTypes.contains(type);
}

/// Resultado da sessão de Face Liveness consultado no backend.

class LivenessResult {
  final String status; // APPROVED / REJECTED / PENDING
  final double? confidence;

  const LivenessResult({required this.status, this.confidence});

  factory LivenessResult.fromJson(Map<String, dynamic> json) => LivenessResult(
    status: json['status'] as String,
    confidence: (json['confidence'] as num?)?.toDouble(),
  );
}

/// Credenciais STS temporarias para o SDK nativo de Face Liveness.
/// Nunca devem ser persistidas no dispositivo ou enviadas para logs.
class TemporaryAwsCredentials {
  final String accessKeyId;
  final String secretAccessKey;
  final String sessionToken;
  final String region;
  final DateTime? expiration;

  const TemporaryAwsCredentials({
    required this.accessKeyId,
    required this.secretAccessKey,
    required this.sessionToken,
    required this.region,
    this.expiration,
  });

  factory TemporaryAwsCredentials.fromJson(Map<String, dynamic> json) =>
      TemporaryAwsCredentials(
        accessKeyId: json['accessKeyId'] as String,
        secretAccessKey: json['secretAccessKey'] as String,
        sessionToken: json['sessionToken'] as String,
        region: json['region'] as String,
        expiration: json['expiration'] != null
            ? DateTime.tryParse(json['expiration'] as String)
            : null,
      );
}

/// Resultado do presign de upload direto para o armazenamento privado.

class PresignedUpload {
  final String assetId;
  final String uploadUrl;

  const PresignedUpload({required this.assetId, required this.uploadUrl});
}

/// Serviço do fluxo de verificação (cliente: Face Liveness;
/// prestador: documentos + veículo + vídeo) via backend e Cloudflare R2.
///
/// Nenhuma biometria ou documento transita pelo banco — somente status e
/// referências privadas (s3Key) que nunca saem do servidor.
class VerificationService {
  VerificationService({
    http.Client? client,
    this.tokenProvider,
    this.documentRole = 'provider',
  }) : _client = client ?? http.Client();

  final http.Client _client;
  final TokenProvider? tokenProvider;
  final String documentRole;

  Map<String, String> get _headers {
    final tp = tokenProvider;
    return {
      'Content-Type': 'application/json',
      if (tp != null) 'Authorization': 'Bearer ${tp()}',
    };
  }

  /// Estado atual da verificação do usuário logado.
  Future<VerificationStatusInfo> getStatus() async {
    final resp = await _client.get(
      Uri.parse('${ApiConfig.baseUrl}/verification/me'),
      headers: _headers,
    );
    if (resp.statusCode != 200) {
      throw Exception(_errorBody(resp, 'Falha ao consultar verificação'));
    }
    return VerificationStatusInfo.fromJson(
      jsonDecode(resp.body) as Map<String, dynamic>,
    );
  }

  /// Cliente: inicia sessão de Face Liveness (Rekognition) com consentimento explícito.
  Future<({String verificationId, String sessionId, String status})>
  startClientLiveness({required bool consent}) async {
    final resp = await _client.post(
      Uri.parse('${ApiConfig.baseUrl}/verification/client/liveness/session'),
      headers: _headers,
      body: jsonEncode({'consent': consent}),
    );
    if (resp.statusCode != 201) {
      throw Exception(_errorBody(resp, 'Falha ao iniciar verificação facial'));
    }
    final body = jsonDecode(resp.body) as Map<String, dynamic>;
    return (
      verificationId: body['verificationId'] as String,
      sessionId: body['sessionId'] as String,
      status: body['status'] as String,
    );
  }

  /// Cliente: consulta o resultado da sessão de liveness.
  Future<LivenessResult> getLivenessResult(String sessionId) async {
    final resp = await _client.get(
      Uri.parse('${ApiConfig.baseUrl}/verification/client/liveness/$sessionId'),
      headers: _headers,
    );
    if (resp.statusCode != 200) {
      throw Exception(_errorBody(resp, 'Falha ao consultar resultado'));
    }
    return LivenessResult.fromJson(
      jsonDecode(resp.body) as Map<String, dynamic>,
    );
  }

  /// Obtém credenciais STS de curta duração para o SDK nativo.
  Future<TemporaryAwsCredentials> getLivenessCredentials() async {
    final resp = await _client.get(
      Uri.parse(
        '${ApiConfig.baseUrl}/verification/client/liveness/credentials',
      ),
      headers: _headers,
    );
    if (resp.statusCode != 200) {
      throw Exception(
        _errorBody(resp, 'Falha ao obter credenciais temporarias'),
      );
    }
    return TemporaryAwsCredentials.fromJson(
      jsonDecode(resp.body) as Map<String, dynamic>,
    );
  }

  /// Prestador: gera URL pré-assinada para upload direto ao R2 privado.
  Future<PresignedUpload> presignAsset({
    required String type,
    required String contentType,
    required int sizeBytes,
    String? replaceAssetId,
  }) async {
    final resp = await _client.post(
      Uri.parse(
        '${ApiConfig.baseUrl}/verification/$documentRole/assets/presign',
      ),
      headers: _headers,
      body: jsonEncode({
        'type': type,
        'contentType': contentType,
        'sizeBytes': sizeBytes,
        'replaceAssetId': ?replaceAssetId,
      }),
    );
    if (resp.statusCode != 201) {
      throw Exception(_errorBody(resp, 'Falha ao preparar envio do arquivo'));
    }

    final body = jsonDecode(resp.body) as Map<String, dynamic>;
    return PresignedUpload(
      assetId: body['assetId'] as String,
      uploadUrl: body['uploadUrl'] as String,
    );
  }

  /// Prestador: obtém uma URL temporária para consultar somente o próprio arquivo.
  Future<String> getAssetPreviewUrl(String assetId) async {
    final resp = await _client.get(
      Uri.parse(
        '${ApiConfig.baseUrl}/verification/$documentRole/assets/${Uri.encodeComponent(assetId)}/url',
      ),
      headers: _headers,
    );
    if (resp.statusCode != 200) {
      throw Exception(_errorBody(resp, 'Falha ao abrir o arquivo enviado'));
    }
    final body = jsonDecode(resp.body) as Map<String, dynamic>;
    return body['url'] as String;
  }

  /// Loads a private image preview through the authenticated API.
  Future<Uint8List> getAssetPreviewBytes(String assetId) async {
    final resp = await _client.get(
      Uri.parse(
        '${ApiConfig.baseUrl}/verification/provider/assets/${Uri.encodeComponent(assetId)}/content',
      ),
      headers: _headers,
    );
    if (resp.statusCode != 200) {
      throw Exception(_errorBody(resp, 'Falha ao carregar a imagem enviada'));
    }
    final contentType = resp.headers['content-type']
        ?.split(';')
        .first
        .trim()
        .toLowerCase();
    if (!verificationPreviewImageContentTypes.contains(contentType)) {
      throw const FormatException('O arquivo enviado não é uma imagem.');
    }
    return resp.bodyBytes;
  }

  /// Upload direto do arquivo (stream) para a URL pré-assinada do R2 privado.
  ///
  /// Usa stream para não carregar vídeos grandes (até 100MB) em memória.
  Future<void> uploadToPrivateStorage({
    required String uploadUrl,
    required String contentType,
    required int sizeBytes,
    required Stream<List<int>> bytes,
  }) async {
    final uploadUri = Uri.parse(uploadUrl);
    final token = tokenProvider?.call();
    final headers = <String, String>{
      if (token != null &&
          token.isNotEmpty &&
          uploadUri.origin == Uri.parse(ApiConfig.baseUrl).origin)
        'Authorization': 'Bearer $token',
    };
    await MediaUploadService(_client).put(
      url: uploadUri,
      file: MediaUploadFile(
        contentType: contentType,
        sizeBytes: sizeBytes,
        bytes: bytes,
      ),
      policy: MediaUploadPolicy(
        allowedContentTypes: {contentType},
        maxBytes: sizeBytes,
      ),
      headers: headers,
    );
  }

  /// Prestador: envia os arquivos para análise (entra em IN_REVIEW).
  Future<String> submitDocuments() =>
      _submitDocuments('/verification/$documentRole/submit');

  /// Envia somente os documentos do veículo após uma troca.
  Future<String> submitVehicleDocuments() =>
      _submitDocuments('/verification/provider/vehicle/submit');

  Future<String> _submitDocuments(String path) async {
    final resp = await _client.post(
      Uri.parse('${ApiConfig.baseUrl}$path'),
      headers: _headers,
    );
    if (resp.statusCode != 200) {
      throw Exception(_errorBody(resp, 'Falha ao enviar para análise'));
    }
    final body = jsonDecode(resp.body) as Map<String, dynamic>;
    return body['status'] as String;
  }

  Future<String> submitProvider() => submitDocuments();

  /// Envia identidade à Stripe somente quando ela consta como requisito pendente.
  Future<bool> syncStripeIdentityDocuments() async {
    final resp = await _client.post(
      Uri.parse(
        '${ApiConfig.baseUrl}/verification/provider/sync-stripe-documents',
      ),
      headers: _headers,
    );
    if (resp.statusCode != 200) {
      throw Exception(
        _errorBody(resp, 'Falha ao verificar documentos exigidos pela Stripe'),
      );
    }
    final body = jsonDecode(resp.body) as Map<String, dynamic>;
    return body['submitted'] == true;
  }

  /// Prestador: salva dados do veículo (PUT /providers/me).
  Future<void> updateProviderVehicle({
    String? vehicleType,
    String? vehicleBrand,
    String? vehicleModel,
    String? vehicleColor,
    String? vehicleYear,
    String? vehiclePlate,
  }) async {
    final resp = await _client.put(
      Uri.parse('${ApiConfig.baseUrl}/providers/me'),
      headers: _headers,
      body: jsonEncode({
        if (vehicleType != null && vehicleType.isNotEmpty)
          'vehicleType': vehicleType,
        if (vehicleBrand != null && vehicleBrand.isNotEmpty)
          'vehicleBrand': vehicleBrand,
        if (vehicleModel != null && vehicleModel.isNotEmpty)
          'vehicleModel': vehicleModel,
        if (vehicleColor != null && vehicleColor.isNotEmpty)
          'vehicleColor': vehicleColor,
        if (vehicleYear != null && vehicleYear.isNotEmpty)
          'vehicleYear': vehicleYear,
        if (vehiclePlate != null && vehiclePlate.isNotEmpty)
          'vehiclePlate': vehiclePlate,
      }),
    );
    if (resp.statusCode != 200) {
      throw Exception(_errorBody(resp, 'Falha ao salvar dados do veículo'));
    }
  }

  String _errorBody(http.Response resp, String fallback) {
    try {
      final body = jsonDecode(resp.body) as Map<String, dynamic>;
      return (body['error'] as String?) ?? fallback;
    } catch (_) {
      return fallback;
    }
  }

  void dispose() {
    _client.close();
  }
}
