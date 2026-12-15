import 'package:flutter/material.dart';

import '../theme/app_appearance.dart';

Future<bool?> showLogoutConfirmationDialog(BuildContext context) =>
    showDialog<bool>(
      context: context,
      barrierDismissible: false,
      builder: (_) => const LogoutConfirmationDialog(),
    );

class LogoutConfirmationDialog extends StatelessWidget {
  const LogoutConfirmationDialog({super.key});

  @override
  Widget build(BuildContext context) => Dialog.fullscreen(
    backgroundColor: Theme.of(context).scaffoldBackgroundColor,
    child: Scaffold(
      backgroundColor: Theme.of(context).scaffoldBackgroundColor,
      appBar: AppBar(
        backgroundColor: AppAppearance.surface,
        title: const Text('Sair da conta'),
        leading: IconButton(
          tooltip: 'Voltar',
          onPressed: () => Navigator.of(context).pop(false),
          icon: const Icon(Icons.arrow_back_rounded),
        ),
      ),
      body: SafeArea(
        child: Center(
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 480),
            child: Padding(
              padding: const EdgeInsets.all(AppAppearance.spacing24),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Icon(
                    Icons.logout_rounded,
                    size: AppAppearance.layoutSize48,
                    color: Theme.of(context).colorScheme.error,
                  ),
                  const SizedBox(height: AppAppearance.spacing20),
                  Text(
                    'Deseja sair da sua conta?',
                    textAlign: TextAlign.center,
                    style: Theme.of(context).textTheme.headlineSmall?.copyWith(
                      color: Theme.of(context).colorScheme.onSurface,
                      fontWeight: AppAppearance.fontWeightBold,
                    ),
                  ),
                  const SizedBox(height: AppAppearance.spacing8),
                  const Text(
                    'Sua sessão será encerrada neste dispositivo.',
                    textAlign: TextAlign.center,
                  ),
                  const SizedBox(height: AppAppearance.spacing24),
                  FilledButton(
                    onPressed: () => Navigator.of(context).pop(true),
                    style: AppAppearance.filledButtonStyle(
                      backgroundColor: AppAppearance.error,
                      foregroundColor: AppAppearance.paletteWhite,
                    ),
                    child: const Text('Sair da conta'),
                  ),
                  const SizedBox(height: AppAppearance.spacing8),
                  OutlinedButton(
                    onPressed: () => Navigator.of(context).pop(false),
                    child: const Text('Continuar na conta'),
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    ),
  );
}
