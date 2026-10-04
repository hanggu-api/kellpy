import 'package:flutter/material.dart';
import 'package:go_router/go_router.dart';
import 'package:http/http.dart' as http;
import 'package:provider/provider.dart';

import '../../providers/auth_provider.dart';
import '../../theme/brand_theme.dart';
import '../../widgets/screen_layout_body.dart';

class LoginScreen extends StatefulWidget {
  const LoginScreen({super.key, this.layoutClient});

  final http.Client? layoutClient;

  @override
  State<LoginScreen> createState() => _LoginScreenState();
}

class _LoginScreenState extends State<LoginScreen> {
  final _identifierCtrl = TextEditingController();
  final _passwordCtrl = TextEditingController();

  // Controla a visibilidade da senha no campo de login.
  // Inicia como `true` (obscurecido) para privacidade por padrão.
  bool _obscurePassword = true;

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
      backgroundColor: Colors.white,
      body: ScreenLayoutBody(
        screenKey: 'login',
        client: widget.layoutClient,
        // O titulo da tela ("Entrar na sua conta") e' renderizado pelo bloco
        // `screen_title` do layout server-driven. Aqui a tela ja tem o logo e o
        // formulario fixos, entao o titulo e' omitido.
        renderScreenTitle: false,
        tokenProvider: () => context.read<AuthProvider>().token,
        controllers: {'identifier': _identifierCtrl, 'password': _passwordCtrl},
        validators: {
          'identifier': (value) => value == null || value.trim().isEmpty
              ? 'Informe telefone ou e-mail'
              : null,
          'password': (value) =>
              value == null || value.isEmpty ? 'Informe sua senha' : null,
        },
        actions: {
          'auth.login': (_) => _login(),
          'auth.login.google': (_) => _loginSocial('GOOGLE'),
          'auth.login.apple': (_) => _loginSocial('APPLE'),
          'navigation.register': (_) async {
            context.push('/register');
          },
        },
        child: SafeArea(
          // Reserva 30% da altura segura para a imagem e o restante para o formulário.
          child: Column(
            children: [
              Expanded(
                flex: 4,
                child: ClipRect(
                  child: Transform.translate(
                    offset: const Offset(0, 40),
                    child: Stack(
                      fit: StackFit.expand,
                      children: [
                      // RepaintBoundary isola a pintura da imagem: as rebuilds dos
                      // campos nao repintam a foto.
                      Image.asset(
                        'assets/login/embarque.avif',
                        fit: BoxFit.cover,
                        // O asset nativo e' quadrado (740x740). Pedir mais que
                        // isso faria o Flutter interpolar para cima sem ganhar
                        // nitidez: decodifica na largura real da tela, com um
                        // piso para telas de alta densidade.
                        cacheWidth:
                            (MediaQuery.sizeOf(context).width *
                                    MediaQuery.devicePixelRatioOf(context))
                                .round()
                                .clamp(720, 1440),
                        // Sem isto, qualquer falha de asset deixa um retangulo
                        // quebrado no lugar da foto.
                        errorBuilder: (context, error, stackTrace) =>
                            const ColoredBox(color: Colors.white),
                      ),

                      ],
                    ),
                  ),
                ),
              ),
              Expanded(
                flex: 7,
                child: LayoutBuilder(
                  builder: (context, constraints) => SingleChildScrollView(
                    child: ConstrainedBox(
                      constraints: BoxConstraints(
                        minHeight: constraints.maxHeight,
                      ),
                      // Sem IntrinsicHeight: ele forca um segundo passe de layout
                      // em toda rebuild (e a cada ajuste do teclado, causa do
                      // "viewport flapping"). O ConstrainedBox ja garante a altura
                      // minima e o Column alinha o conteudo ao fundo.
                      child: Padding(
                        // Margem lateral de 2% da largura visivel: o bloco de
                        // login (campos, botoes e link de cadastro) ocupa
                        // praticamente toda a tela.
                        padding: EdgeInsets.fromLTRB(
                          constraints.maxWidth * 0.02,
                          8,
                          constraints.maxWidth * 0.02,
                          51,
                        ),
                        child: Column(
                          mainAxisAlignment: MainAxisAlignment.end,
                          children: [
                            // O logo "Flawai" saiu daqui: a imagem quadrada do topo
                            // ja ocupa esse papel, e sobrava um circulo branco sobre
                            // a foto.
                            if (auth.error != null) ...[
                              _ErrorBanner(message: auth.error!),
                              const SizedBox(height: 14),
                            ],
                            // O card dos inputs e' mais largo que os botoes: recebe a largura
                            // total da tela, e o Column (centralizado) centraliza
                            // o card estendendo-o alem da margem de 2%.
                            SizedBox(
                              width: constraints.maxWidth,
                              child: Container(
                                decoration: BoxDecoration(
                                  color: Colors.white,
                                  borderRadius: BorderRadius.circular(24),
                                  border: Border.all(
                                    color: const Color(0xFFE8EAF1),
                                  ),
                                  boxShadow: [
                                    BoxShadow(
                                      color: Colors.black.withValues(
                                        alpha: 0.04,
                                      ),
                                      blurRadius: 18,
                                      offset: const Offset(0, 8),
                                    ),
                                  ],
                                ),
                                padding: const EdgeInsets.fromLTRB(
                                  18,
                                  18,
                                  18,
                                  18,
                                ),
                                child: Column(
                                  children: [
                                    TextField(
                                      controller: _identifierCtrl,
                                      style: const TextStyle(
                                        color: Color(0xFF1D1B2A),
                                      ),
                                      decoration: InputDecoration(
                                        hintText: 'Telefone ou e-mail',
                                        hintStyle: TextStyle(
                                          color: Colors.black.withValues(
                                            alpha: 0.45,
                                          ),
                                        ),
                                        prefixIcon: const Icon(
                                          Icons.person_outline_rounded,
                                          color: BrandColors.primary,
                                        ),
                                        fillColor: BrandColors.inputBackground,
                                        filled: true,
                                        enabledBorder: OutlineInputBorder(
                                          borderRadius: BorderRadius.circular(
                                            BrandColors.radiusInput,
                                          ),
                                          borderSide: BorderSide(
                                            color: BrandColors.primary
                                                .withValues(alpha: 0.18),
                                          ),
                                        ),
                                        focusedBorder: OutlineInputBorder(
                                          borderRadius: BorderRadius.circular(
                                            BrandColors.radiusInput,
                                          ),
                                          borderSide: const BorderSide(
                                            color: BrandColors.primary,
                                            width: 2,
                                          ),
                                        ),
                                      ),
                                    ),
                                    const SizedBox(height: 12),
                                    TextField(
                                      controller: _passwordCtrl,
                                      obscureText: _obscurePassword,
                                      style: const TextStyle(
                                        color: Color(0xFF1D1B2A),
                                      ),
                                      decoration: InputDecoration(
                                        hintText: 'Senha',
                                        hintStyle: TextStyle(
                                          color: Colors.black.withValues(
                                            alpha: 0.45,
                                          ),
                                        ),
                                        prefixIcon: const Icon(
                                          Icons.lock_outline_rounded,
                                          color: BrandColors.primary,
                                        ),
                                        suffixIcon: IconButton(
                                          icon: Icon(
                                            _obscurePassword
                                                ? Icons.visibility_off_outlined
                                                : Icons.visibility_outlined,
                                            color: BrandColors.primary
                                                .withValues(alpha: 0.8),
                                          ),
                                          onPressed: () {
                                            setState(() {
                                              _obscurePassword =
                                                  !_obscurePassword;
                                            });
                                          },
                                        ),
                                        fillColor: BrandColors.inputBackground,
                                        filled: true,
                                        enabledBorder: OutlineInputBorder(
                                          borderRadius: BorderRadius.circular(
                                            BrandColors.radiusInput,
                                          ),
                                          borderSide: BorderSide(
                                            color: BrandColors.primary
                                                .withValues(alpha: 0.18),
                                          ),
                                        ),
                                        focusedBorder: OutlineInputBorder(
                                          borderRadius: BorderRadius.circular(
                                            BrandColors.radiusInput,
                                          ),
                                          borderSide: const BorderSide(
                                            color: BrandColors.primary,
                                            width: 2,
                                          ),
                                        ),
                                      ),
                                    ),
                                  ],
                                ),
                              ),
                            ),
                            const SizedBox(height: 18),
                            auth.loading
                                ? const CircularProgressIndicator(
                                    color: BrandColors.primary,
                                  )
                                : ElevatedButton(
                                    onPressed: _login,
                                    style: ElevatedButton.styleFrom(
                                      backgroundColor: BrandColors.primary,
                                      foregroundColor: Colors.white,
                                      minimumSize: const Size.fromHeight(
                                        BrandColors.buttonHeight,
                                      ),
                                      shape: RoundedRectangleBorder(
                                        borderRadius: BorderRadius.circular(
                                          BrandColors.radiusButton,
                                        ),
                                      ),
                                      elevation: 0,
                                      side: BorderSide(
                                        color: BrandColors.primary.withValues(
                                          alpha: 0.2,
                                        ),
                                      ),
                                    ),
                                    child: const Row(
                                      mainAxisAlignment:
                                          MainAxisAlignment.center,
                                      children: [
                                        Icon(
                                          Icons.login_rounded,
                                          color: Colors.white,
                                        ),
                                        SizedBox(width: 8),
                                        Text(
                                          'Entrar',
                                          style: TextStyle(
                                            fontSize: 14,
                                            fontWeight: FontWeight.w800,
                                            color: Colors.white,
                                          ),
                                        ),
                                      ],
                                    ),
                                  ),
                            const SizedBox(height: 14),
                            Row(
                              children: [
                                Expanded(
                                  child: SizedBox(
                                    height: 46,
                                    child: ElevatedButton(
                                      onPressed: () => _loginSocial('GOOGLE'),
                                      style: ElevatedButton.styleFrom(
                                        backgroundColor: Colors.white,
                                        foregroundColor: BrandColors.ink,
                                        // Icone e texto alinhados a esquerda: o
                                        // padding lateral do botao substitui o
                                        // `mainAxisAlignment: center`.
                                        padding: const EdgeInsets.symmetric(
                                          horizontal: 16,
                                        ),
                                        shape: RoundedRectangleBorder(
                                          borderRadius: BorderRadius.circular(
                                            BrandColors.radiusButton,
                                          ),
                                          side: const BorderSide(
                                            color: Colors.black,
                                            width: 1.2,
                                          ),
                                        ),
                                        elevation: 0,
                                      ),
                                      child: Row(
                                        mainAxisAlignment:
                                            MainAxisAlignment.start,
                                        children: const [
                                          Icon(
                                            Icons.g_mobiledata_rounded,
                                            size: BrandColors.iconMedium,
                                            color: BrandColors.socialGoogle,
                                          ),
                                          SizedBox(width: 6),
                                          Text(
                                            'Google',
                                            style: TextStyle(
                                              fontSize: 13,
                                              fontWeight: FontWeight.w800,
                                              color: BrandColors.ink,
                                            ),
                                          ),
                                        ],
                                      ),
                                    ),
                                  ),
                                ),
                                const SizedBox(width: 10),
                                Expanded(
                                  child: SizedBox(
                                    height: 46,
                                    child: ElevatedButton(
                                      onPressed: () => _loginSocial('APPLE'),
                                      style: ElevatedButton.styleFrom(
                                        backgroundColor: Colors.white,
                                        foregroundColor: BrandColors.ink,
                                        // Mesmo estilo do botao Google.
                                        padding: const EdgeInsets.symmetric(
                                          horizontal: 16,
                                        ),
                                        shape: RoundedRectangleBorder(
                                          borderRadius: BorderRadius.circular(
                                            BrandColors.radiusButton,
                                          ),
                                          side: const BorderSide(
                                            color: Colors.black,
                                            width: 1.2,
                                          ),
                                        ),
                                        elevation: 0,
                                      ),
                                      child: Row(
                                        mainAxisAlignment:
                                            MainAxisAlignment.start,
                                        children: const [
                                          Icon(
                                            Icons.apple,
                                            size: BrandColors.iconSmall,
                                            color: BrandColors.ink,
                                          ),
                                          SizedBox(width: 6),
                                          Text(
                                            'Apple',
                                            style: TextStyle(
                                              fontSize: 13,
                                              fontWeight: FontWeight.w800,
                                              color: BrandColors.ink,
                                            ),
                                          ),
                                        ],
                                      ),
                                    ),
                                  ),
                                ),
                              ],
                            ),
                            const SizedBox(height: 16),
                            Row(
                              children: [
                                Expanded(
                                  child: Divider(
                                    color: BrandColors.primary.withValues(
                                      alpha: 0.25,
                                    ),
                                  ),
                                ),
                                Padding(
                                  padding: const EdgeInsets.symmetric(
                                    horizontal: 10,
                                  ),
                                  child: Text(
                                    'ou use email/senha',
                                    style: TextStyle(
                                      fontSize: 12,
                                      color: BrandColors.primary.withValues(
                                        alpha: 0.8,
                                      ),
                                    ),
                                  ),
                                ),
                                Expanded(
                                  child: Divider(
                                    color: BrandColors.primary.withValues(
                                      alpha: 0.25,
                                    ),
                                  ),
                                ),
                              ],
                            ),
                            const SizedBox(height: 16),
                            const SizedBox(height: 10),
                            ElevatedButton(
                              onPressed: () => context.push('/register'),
                              style: ElevatedButton.styleFrom(
                                backgroundColor: Colors.white,
                                foregroundColor: BrandColors.primary,
                                minimumSize: const Size.fromHeight(
                                  BrandColors.buttonHeight,
                                ),
                                shape: RoundedRectangleBorder(
                                  borderRadius: BorderRadius.circular(
                                    BrandColors.radiusButton,
                                  ),
                                  side: const BorderSide(
                                    color: BrandColors.primary,
                                    width: 1.2,
                                  ),
                                ),
                                elevation: 0,
                              ),
                              child: const Text(
                                'Criar conta',
                                style: TextStyle(
                                  fontSize: 13,
                                  fontWeight: FontWeight.w700,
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
              ),
            ],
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

  Future<void> _loginSocial(String provider) async {
    final providerName = provider == 'GOOGLE' ? 'Google' : 'Apple';
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Text(
          'Login com $providerName está temporariamente indisponível.',
        ),
      ),
    );
  }
}

class _ErrorBanner extends StatelessWidget {
  const _ErrorBanner({required this.message});
  final String message;
  @override
  Widget build(BuildContext context) => Container(
    padding: const EdgeInsets.all(12),
    decoration: BoxDecoration(
      color: BrandColors.errorSurface,
      borderRadius: BorderRadius.circular(BrandColors.radiusButton),
    ),
    child: Text(
      message,
      style: const TextStyle(
        color: BrandColors.error,
        fontSize: 13,
        fontWeight: FontWeight.w600,
      ),
    ),
  );
}
