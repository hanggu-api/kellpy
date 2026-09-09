import 'package:flutter/material.dart';
import 'package:go_router/go_router.dart';
import 'package:provider/provider.dart';

import '../../providers/auth_provider.dart';
import '../../theme/brand_theme.dart';

class LoginScreen extends StatefulWidget {
  const LoginScreen({super.key});
  @override
  State<LoginScreen> createState() => _LoginScreenState();
}

class _LoginScreenState extends State<LoginScreen> {
  final _identifierCtrl = TextEditingController();
  final _passwordCtrl = TextEditingController();

  @override
  void dispose() {
    _identifierCtrl.dispose();
    _passwordCtrl.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final auth = context.watch<AuthProvider>();
    return Scaffold(
      body: SafeArea(
        child: Center(
          child: SingleChildScrollView(
            padding: const EdgeInsets.all(24),
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 440),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  const BrandMark(),
                  const SizedBox(height: 44),
                  const Text(
                    'Entre para seguir em movimento',
                    style: TextStyle(
                      fontSize: 28,
                      height: 1.15,
                      fontWeight: FontWeight.w900,
                      color: BrandColors.ink,
                      letterSpacing: -0.9,
                    ),
                  ),
                  const SizedBox(height: 10),
                  const Text(
                    'Servicos diretos, com autonomia para quem pede e para quem presta.',
                    style: TextStyle(
                      fontSize: 15,
                      height: 1.45,
                      color: BrandColors.muted,
                    ),
                  ),
                  const SizedBox(height: 28),
                  SoftCard(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        if (auth.error != null) ...[
                          _ErrorBanner(message: auth.error!),
                          const SizedBox(height: 14),
                        ],
                        TextField(
                          controller: _identifierCtrl,
                          decoration: const InputDecoration(
                            labelText: 'Telefone ou e-mail',
                            prefixIcon: Icon(Icons.person_outline_rounded),
                          ),
                        ),
                        const SizedBox(height: 14),
                        TextField(
                          controller: _passwordCtrl,
                          obscureText: true,
                          decoration: const InputDecoration(
                            labelText: 'Senha',
                            prefixIcon: Icon(Icons.lock_outline_rounded),
                          ),
                        ),
                        const SizedBox(height: 22),
                        auth.loading
                            ? const Center(child: CircularProgressIndicator())
                            : FilledButton.icon(
                                onPressed: _login,
                                icon: const Icon(Icons.arrow_forward_rounded),
                                label: const Text('Entrar'),
                                style: FilledButton.styleFrom(
                                  backgroundColor: BrandColors.primary,
                                  foregroundColor: Colors.white,
                                  minimumSize: const Size.fromHeight(54),
                                  shape: RoundedRectangleBorder(
                                    borderRadius: BorderRadius.circular(18),
                                  ),
                                ),
                              ),
                      ],
                    ),
                  ),
                  const SizedBox(height: 18),
                  OutlinedButton(
                    onPressed: () => context.push('/register'),
                    style: OutlinedButton.styleFrom(
                      foregroundColor: BrandColors.primary,
                      minimumSize: const Size.fromHeight(52),
                      side: const BorderSide(color: BrandColors.surfaceHigh),
                      shape: RoundedRectangleBorder(
                        borderRadius: BorderRadius.circular(18),
                      ),
                    ),
                    child: const Text('Criar uma conta'),
                  ),
                  const SizedBox(height: 18),
                  const Center(
                    child: Text(
                      'VeloDireto • autonomia • taxa zero',
                      style: TextStyle(
                        fontSize: 11,
                        fontWeight: FontWeight.w800,
                        letterSpacing: 0.8,
                        color: BrandColors.primary,
                      ),
                    ),
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }

  Future<void> _login() async {
    final auth = context.read<AuthProvider>();
    await auth.login(
      identifier: _identifierCtrl.text.trim(),
      password: _passwordCtrl.text,
    );
    if (!mounted || auth.user == null) return;
    context.go(auth.isProvider ? '/provider/home' : '/client/home');
  }
}

class _ErrorBanner extends StatelessWidget {
  const _ErrorBanner({required this.message});
  final String message;
  @override
  Widget build(BuildContext context) => Container(
    padding: const EdgeInsets.all(12),
    decoration: BoxDecoration(
      color: const Color(0xFFFFE5E5),
      borderRadius: BorderRadius.circular(14),
    ),
    child: Text(
      message,
      style: const TextStyle(
        color: Color(0xFF9B1C1C),
        fontSize: 13,
        fontWeight: FontWeight.w600,
      ),
    ),
  );
}
