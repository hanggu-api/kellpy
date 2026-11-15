import 'dart:convert';
import 'package:http/http.dart' as http;
import '../constants/api_config.dart';

class SupportService {
  final String? Function() tokenProvider;
  SupportService(this.tokenProvider);

  Future<void> createTicket({
    required String subject,
    required String message,
    String? serviceRequestId,
  }) async {
    final response = await http.post(
      Uri.parse('${ApiConfig.baseUrl}/support/tickets'),
      headers: {
        'Content-Type': 'application/json',
        if ((tokenProvider() ?? '').isNotEmpty)
          'Authorization': 'Bearer ${tokenProvider()}',
      },
      body: jsonEncode({
        'subject': subject,
        'message': message,
        'serviceRequestId': ?serviceRequestId,
      }),
    );
    if (response.statusCode != 201) {
      final body = response.body.isEmpty
          ? <String, dynamic>{}
          : jsonDecode(response.body);
      throw Exception(body['error'] ?? 'Não foi possível enviar a solicitação');
    }
  }
}
