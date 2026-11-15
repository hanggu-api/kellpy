import 'package:flutter/material.dart';
import '../../theme/app_appearance.dart';
import 'package:go_router/go_router.dart';
import 'package:http/http.dart' as http;
import 'package:provider/provider.dart';

import '../../providers/auth_provider.dart';
import '../../theme/brand_theme.dart';
import '../../widgets/screen_layout_body.dart';

class LoginScreen extends StatefulWidget {
  const LoginScreen({super.key, this.layoutClient, this.returnTo});

  final http.Client? layoutClient;
  final String? returnTo;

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
      backgroundColor: AppAppearance.paletteWhite,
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
                child: const Center(child: RepaintBoundary(child: BrandMark())),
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
                          constraints.maxWidth * AppAppearance.spacingPoint02,
                          AppAppearance.spacing8,
                          constraints.maxWidth * AppAppearance.spacingPoint02,
                          AppAppearance.spacing51,
                        ),
                        child: Column(
                          mainAxisAlignment: MainAxisAlignment.end,
                          children: [
                            if (auth.error != null) ...[
                              _ErrorBanner(message: auth.error!),
                              const SizedBox(
                                height: AppAppearance.layoutSize14,
                              ),
                            ],
                            // O card dos inputs e' mais largo que os botoes: recebe a largura
                            // total da tela, e o Column (centralizado) centraliza
                            // o card estendendo-o alem da margem de 2%.
                            SizedBox(
                              width: constraints.maxWidth,
                              child: Container(
                                decoration: BoxDecoration(
                                  color: AppAppearance.paletteWhite,
                                  borderRadius: BorderRadius.circular(
                                    AppAppearance.radiusDialog,
                                  ),
                                  border: Border.all(
                                    color: AppAppearance.colorFFE8EAF1,
                                  ),
                                  boxShadow: [AppAppearance.subtlePanelShadow],
                                ),
                                padding: const EdgeInsets.fromLTRB(
                                  AppAppearance.spacing18,
                                  AppAppearance.spacing18,
                                  AppAppearance.spacing18,
                                  AppAppearance.spacing18,
                                ),
                                child: Column(
                                  children: [
                                    TextField(
                                      controller: _identifierCtrl,
                                      style: const TextStyle(
                                        color: AppAppearance.socialApple,
                                      ),
                                      decoration: InputDecoration(
                                        hintText: 'Telefone ou e-mail',
                                        hintStyle: TextStyle(
                                          color: AppAppearance.paletteBlack
                                              .withValues(alpha: 0.45),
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
                                            width: AppAppearance.layoutSize2,
                                          ),
                                        ),
                                      ),
                                    ),
                                    const SizedBox(
                                      height: AppAppearance.layoutSize12,
                                    ),
                                    TextField(
                                      controller: _passwordCtrl,
                                      obscureText: _obscurePassword,
                                      style: const TextStyle(
                                        color: AppAppearance.socialApple,
                                      ),
                                      decoration: InputDecoration(
                                        hintText: 'Senha',
                                        hintStyle: TextStyle(
                                          color: AppAppearance.paletteBlack
                                              .withValues(alpha: 0.45),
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
                                            width: AppAppearance.layoutSize2,
                                          ),
                                        ),
                                      ),
                                    ),
                                  ],
                                ),
                              ),
                            ),
                            const SizedBox(height: AppAppearance.layoutSize18),
                            auth.loading
                                ? const CircularProgressIndicator(
                                    color: BrandColors.primary,
                                  )
                                : ElevatedButton(
                                    onPressed: _login,
                                    style: AppAppearance.elevatedButtonStyle(
                                      backgroundColor: BrandColors.primary,
                                      foregroundColor:
                                          AppAppearance.paletteWhite,
                                      minimumSize: const Size.fromHeight(
                                        BrandColors.buttonHeight,
                                      ),
                                      shape: RoundedRectangleBorder(
                                        borderRadius: BorderRadius.circular(
                                          BrandColors.radiusButton,
                                        ),
                                      ),
                                      elevation: AppAppearance.layoutSize0,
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
                                          color: AppAppearance.paletteWhite,
                                        ),
                                        SizedBox(
                                          width: AppAppearance.layoutSize8,
                                        ),
                                        Text(
                                          'Entrar',
                                          style: TextStyle(
                                            fontSize:
                                                AppAppearance.fontSizeBody,
                                            fontWeight: AppAppearance
                                                .fontWeightExtraBold,
                                            color: AppAppearance.paletteWhite,
                                          ),
                                        ),
                                      ],
                                    ),
                                  ),
                            const SizedBox(height: AppAppearance.layoutSize14),
                            Row(
                              children: [
                                Expanded(
                                  child: SizedBox(
                                    height: AppAppearance.layoutSize46,
                                    child: ElevatedButton(
                                      onPressed: () => _loginSocial('GOOGLE'),
                                      style: AppAppearance.elevatedButtonStyle(
                                        backgroundColor:
                                            AppAppearance.paletteWhite,
                                        foregroundColor: BrandColors.ink,
                                        // Icone e texto alinhados a esquerda: o
                                        // padding lateral do botao substitui o
                                        // `mainAxisAlignment: center`.
                                        padding: const EdgeInsets.symmetric(
                                          horizontal: AppAppearance.spacing16,
                                        ),
                                        shape: RoundedRectangleBorder(
                                          borderRadius: BorderRadius.circular(
                                            BrandColors.radiusButton,
                                          ),
                                          side: const BorderSide(
                                            color: AppAppearance.paletteBlack,
                                            width: AppAppearance.layoutSize1_2,
                                          ),
                                        ),
                                        elevation: AppAppearance.layoutSize0,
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
                                          SizedBox(
                                            width: AppAppearance.layoutSize6,
                                          ),
                                          Text(
                                            'Google',
                                            style: TextStyle(
                                              fontSize:
                                                  AppAppearance.fontSizeSmall,
                                              fontWeight: AppAppearance
                                                  .fontWeightExtraBold,
                                              color: BrandColors.ink,
                                            ),
                                          ),
                                        ],
                                      ),
                                    ),
                                  ),
                                ),
                                const SizedBox(
                                  width: AppAppearance.layoutSize10,
                                ),
                                Expanded(
                                  child: SizedBox(
                                    height: AppAppearance.layoutSize46,
                                    child: ElevatedButton(
                                      onPressed: () => _loginSocial('APPLE'),
                                      style: AppAppearance.elevatedButtonStyle(
                                        backgroundColor:
                                            AppAppearance.paletteWhite,
                                        foregroundColor: BrandColors.ink,
                                        // Mesmo estilo do botao Google.
                                        padding: const EdgeInsets.symmetric(
                                          horizontal: AppAppearance.spacing16,
                                        ),
                                        shape: RoundedRectangleBorder(
                                          borderRadius: BorderRadius.circular(
                                            BrandColors.radiusButton,
                                          ),
                                          side: const BorderSide(
                                            color: AppAppearance.paletteBlack,
                                            width: AppAppearance.layoutSize1_2,
                                          ),
                                        ),
                                        elevation: AppAppearance.layoutSize0,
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
                                          SizedBox(
                                            width: AppAppearance.layoutSize6,
                                          ),
                                          Text(
                                            'Apple',
                                            style: TextStyle(
                                              fontSize:
                                                  AppAppearance.fontSizeSmall,
                                              fontWeight: AppAppearance
                                                  .fontWeightExtraBold,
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
                            const SizedBox(height: AppAppearance.layoutSize16),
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
                                    horizontal: AppAppearance.spacing10,
                                  ),
                                  child: Text(
                                    'ou use email/senha',
                                    style: TextStyle(
                                      fontSize: AppAppearance.fontSizeCaption,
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
                            const SizedBox(height: AppAppearance.layoutSize16),
                            const SizedBox(height: AppAppearance.layoutSize10),
                            ElevatedButton(
                              onPressed: () => context.push('/register'),
                              style: AppAppearance.elevatedButtonStyle(
                                backgroundColor: AppAppearance.paletteWhite,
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
                                    width: AppAppearance.layoutSize1_2,
                                  ),
                                ),
                                elevation: AppAppearance.layoutSize0,
                              ),
                              child: const Text(
                                'Criar conta',
                                style: TextStyle(
                                  fontSize: AppAppearance.fontSizeSmall,
                                  fontWeight: AppAppearance.fontWeightBold,
                                  color: BrandColors.primary,
                                ),
                              ),
                            ),
                            const SizedBox(height: AppAppearance.layoutSize8),
                            TextButton(
                              onPressed: () => context.go('/client/home'),
                              style: AppAppearance.textButtonStyle(
                                minimumSize: const Size.fromHeight(
                                  AppAppearance.layoutSize48,
                                ),
                                foregroundColor: BrandColors.ink,
                              ),
                              child: const Text('Continuar como visitante'),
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
    final returnTo = _validReturnTo(widget.returnTo);
    if (returnTo != null && !auth.isProvider) {
      context.go(returnTo);
      return;
    }
    context.go(auth.isProvider ? '/provider/home' : '/client/home');
  }

  String? _validReturnTo(String? value) {
    if (value == null) return null;
    final uri = Uri.tryParse(value);
    if (uri == null || uri.hasScheme || uri.hasAuthority) return null;
    if (uri.path == '/cart' && uri.queryParameters.isEmpty) return '/cart';
    const rideParameters = {
      'rideRequest',
      'rideLat',
      'rideLng',
      'rideAddress',
      'rideName',
    };
    if (uri.path == '/client/home' &&
        uri.queryParameters.keys.every(rideParameters.contains)) {
      return uri.toString();
    }
    return null;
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
    padding: const EdgeInsets.all(AppAppearance.spacing12),
    decoration: BoxDecoration(
      color: BrandColors.errorSurface,
      borderRadius: BorderRadius.circular(BrandColors.radiusButton),
    ),
    child: Text(
      message,
      style: const TextStyle(
        color: BrandColors.error,
        fontSize: AppAppearance.fontSizeSmall,
        fontWeight: AppAppearance.fontWeightSemiBold,
      ),
    ),
  );
}
