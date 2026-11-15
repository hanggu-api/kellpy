import 'dart:async';
import 'dart:convert';

import 'package:http/http.dart' as http;

import '../constants/api_config.dart';

typedef TokenProvider = String? Function();

/// Status da verificação de identidade/documentos/veículo do usuário.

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
    this.requiredAssets = const [],
    this.vehicle,
  });

  factory VerificationStatusInfo.fromJson(Map<String, dynamic> json) {
    final v = json['vehicle'] as Map<String, dynamic>?;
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
      assetTypes: (json['assets'] as List? ?? [])
          .map((e) => (e as Map<String, dynamic>)['type'] as String)
          .toList(),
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
  Future<String> getAssetPreviewUrl(String type) async {
    final resp = await _client.get(
      Uri.parse(
        '${ApiConfig.baseUrl}/verification/$documentRole/assets/${Uri.encodeComponent(type)}/url',
      ),
      headers: _headers,
    );
    if (resp.statusCode != 200) {
      throw Exception(_errorBody(resp, 'Falha ao abrir o arquivo enviado'));
    }
    final body = jsonDecode(resp.body) as Map<String, dynamic>;
    return body['url'] as String;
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
    if (sizeBytes <= 0) {
      throw ArgumentError.value(sizeBytes, 'sizeBytes', 'Must be positive');
    }
    final uploadUri = Uri.parse(uploadUrl);
    final request = http.StreamedRequest('PUT', uploadUri);
    request.contentLength = sizeBytes;
    request.headers['Content-Type'] = contentType;
    final token = tokenProvider?.call();
    if (token != null &&
        token.isNotEmpty &&
        uploadUri.origin == Uri.parse(ApiConfig.baseUrl).origin) {
      request.headers['Authorization'] = 'Bearer $token';
    }
    final sink = request.sink;
    final response = _client.send(request);
    await sink.addStream(bytes);
    await sink.close();
    final streamed = await response;
    if (streamed.statusCode < 200 || streamed.statusCode >= 300) {
      throw Exception(
        'Falha no upload ao armazenamento privado (${streamed.statusCode})',
      );
    }
    await streamed.stream.drain();
  }

  /// Prestador: envia os arquivos para análise (entra em IN_REVIEW).
  Future<String> submitDocuments() async {
    final resp = await _client.post(
      Uri.parse('${ApiConfig.baseUrl}/verification/$documentRole/submit'),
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
