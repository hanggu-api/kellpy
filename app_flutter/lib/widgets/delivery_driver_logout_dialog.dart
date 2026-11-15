import 'package:flutter/material.dart';

import '../theme/app_appearance.dart';

class DeliveryDriverLogoutDialog extends StatelessWidget {
  const DeliveryDriverLogoutDialog({super.key});

  @override
  Widget build(BuildContext context) => Dialog.fullscreen(
    child: Scaffold(
      appBar: AppBar(
        title: const Text('Sair da conta'),
        leading: IconButton(
          tooltip: 'Voltar',
          onPressed: () => Navigator.of(context).pop(false),
          icon: const Icon(Icons.arrow_back),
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
                    'Sair da conta?',
                    textAlign: TextAlign.center,
                    style: Theme.of(context).textTheme.headlineSmall,
                  ),
                  const SizedBox(height: AppAppearance.spacing8),
                  const Text(
                    'Você será desconectado deste dispositivo.',
                    textAlign: TextAlign.center,
                  ),
                  const SizedBox(height: AppAppearance.spacing24),
                  FilledButton(
                    onPressed: () => Navigator.of(context).pop(true),
                    child: const Text('Sair'),
                  ),
                  const SizedBox(height: AppAppearance.spacing8),
                  TextButton(
                    onPressed: () => Navigator.of(context).pop(false),
                    child: const Text('Cancelar'),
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
