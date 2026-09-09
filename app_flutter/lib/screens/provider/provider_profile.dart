import 'package:flutter/material.dart';
import 'package:provider/provider.dart';
import '../../providers/auth_provider.dart';
import '../../constants/api_config.dart';
import 'package:http/http.dart' as http;
import 'dart:convert';
import '../../theme/brand_theme.dart';
import '../../widgets/account_deletion_button.dart';
import '../../widgets/verification_status_bar.dart';

class ProviderProfileScreen extends StatefulWidget {
  const ProviderProfileScreen({super.key});

  @override
  State<ProviderProfileScreen> createState() => _ProviderProfileScreenState();
}

class _ProviderProfileScreenState extends State<ProviderProfileScreen> {
  final _bioCtrl = TextEditingController();
  final _radiusCtrl = TextEditingController();
  bool _loading = false;

  @override
  Widget build(BuildContext context) {
    final auth = context.read<AuthProvider>();
    final token = auth.token;

    return Scaffold(
      appBar: AppBar(title: const Text('Seu perfil')),
      body: SingleChildScrollView(
        padding: const EdgeInsets.fromLTRB(20, 8, 20, 32),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            const Text(
              'SUA PRESENÇA',
              style: TextStyle(
                fontSize: 11,
                fontWeight: FontWeight.w800,
                letterSpacing: 1.2,
                color: BrandColors.primary,
              ),
            ),
            const SizedBox(height: 8),
            const Text(
              'Perfil do prestador',
              style: TextStyle(
                fontSize: 28,
                fontWeight: FontWeight.w900,
                color: BrandColors.ink,
                letterSpacing: -0.8,
              ),
            ),
            const SizedBox(height: 20),
            SoftCard(
              child: Row(
                children: [
                  Container(
                    width: 56,
                    height: 56,
                    decoration: const BoxDecoration(
                      shape: BoxShape.circle,
                      gradient: LinearGradient(
                        colors: [
                          BrandColors.primaryContainer,
                          BrandColors.secondary,
                        ],
                      ),
                    ),
                    child: const Icon(
                      Icons.person_rounded,
                      color: Colors.white,
                      size: 30,
                    ),
                  ),
                  const SizedBox(width: 14),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          auth.user?.name ?? '',
                          style: const TextStyle(
                            fontSize: 18,
                            fontWeight: FontWeight.w800,
                            color: BrandColors.ink,
                          ),
                        ),
                        const SizedBox(height: 3),
                        Text(
                          auth.user?.phone ?? 'Telefone não informado',
                          style: const TextStyle(
                            fontSize: 13,
                            color: BrandColors.muted,
                          ),
                        ),
                      ],
                    ),
                  ),
                ],
              ),
            ),
            const SizedBox(height: 20),
            const VerificationStatusBar(),
            const SizedBox(height: 14),
            const Text(
              'Apresente seu trabalho e sua área de atuação.',
              style: TextStyle(fontSize: 14, color: BrandColors.muted),
            ),
            const SizedBox(height: 14),
            TextField(
              controller: _bioCtrl,
              decoration: const InputDecoration(
                labelText: 'Sobre você',
                hintText: 'Conte um pouco sobre seus serviços',
              ),
              maxLines: 3,
            ),
            const SizedBox(height: 12),
            TextField(
              controller: _radiusCtrl,
              decoration: const InputDecoration(
                labelText: 'Raio de atuação (km)',
                prefixIcon: Icon(Icons.radar_rounded),
              ),
              keyboardType: TextInputType.number,
            ),
            const SizedBox(height: 24),
            _loading
                ? const Center(child: CircularProgressIndicator())
                : ElevatedButton(
                    onPressed: token == null
                        ? null
                        : () async {
                            setState(() => _loading = true);
                            final resp = await http.put(
                              Uri.parse('${ApiConfig.baseUrl}/providers/me'),
                              headers: {
                                'Content-Type': 'application/json',
                                'Authorization': 'Bearer $token',
                              },
                              body: jsonEncode({
                                if (_bioCtrl.text.isNotEmpty)
                                  'bio': _bioCtrl.text,
                                if (_radiusCtrl.text.isNotEmpty)
                                  'serviceAreaRadiusKm': int.parse(
                                    _radiusCtrl.text,
                                  ),
                              }),
                            );
                            if (!context.mounted) return;
                            setState(() => _loading = false);
                            if (resp.statusCode == 200) {
                              ScaffoldMessenger.of(context).showSnackBar(
                                const SnackBar(content: Text('Atualizado!')),
                              );
                            } else {
                              ScaffoldMessenger.of(context).showSnackBar(
                                SnackBar(
                                  content: Text(
                                    jsonDecode(resp.body)['error'] ?? 'Erro',
                                  ),
                                ),
                              );
                            }
                          },
                    style: FilledButton.styleFrom(
                      backgroundColor: BrandColors.primary,
                      foregroundColor: Colors.white,
                      minimumSize: const Size.fromHeight(54),
                      shape: RoundedRectangleBorder(
                        borderRadius: BorderRadius.circular(18),
                      ),
                    ),
                    child: const Text('Salvar'),
                  ),
            const SizedBox(height: 14),
            const AccountDeletionButton(),
          ],
        ),
      ),
    );
  }
}
