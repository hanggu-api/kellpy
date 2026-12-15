import 'package:flutter/material.dart';
import 'package:go_router/go_router.dart';
import 'package:provider/provider.dart';

import 'package:flowai/theme/app_appearance.dart';
import '../providers/auth_provider.dart';
import 'app_ui/app_dialog.dart';

class AccountDeletionButton extends StatefulWidget {
  const AccountDeletionButton({super.key});

  @override
  State<AccountDeletionButton> createState() => _AccountDeletionButtonState();
}

class _AccountDeletionButtonState extends State<AccountDeletionButton> {
  bool _loading = false;

  Future<void> _deleteAccount() async {
    final password = await showAppFullscreenModal<String>(
      context: context,
      builder: (dialogContext) => const _DeleteAccountDialog(),
    );
    if (password == null || password.isEmpty || !mounted) return;

    setState(() => _loading = true);
    try {
      await context.read<AuthProvider>().deleteAccount(password);
      if (mounted) context.go('/login');
    } catch (error) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(error.toString().replaceFirst('Exception: ', '')),
        ),
      );
      setState(() => _loading = false);
    }
  }

  @override
  Widget build(BuildContext context) => TextButton.icon(
    onPressed: _loading ? null : _deleteAccount,
    icon: _loading
        ? const SizedBox(
            width: AppAppearance.layoutSize16,
            height: AppAppearance.layoutSize16,
            child: CircularProgressIndicator(
              strokeWidth: AppAppearance.layoutSize2,
            ),
          )
        : const Icon(Icons.delete_outline_rounded),
    label: const Text('Excluir minha conta'),
    style: AppAppearance.textButtonStyle(foregroundColor: AppAppearance.appRed),
  );
}

/// Diálogo de confirmação de exclusão de conta.
///
/// O controller pertence ao ciclo de vida deste widget e só é descartado em
/// [dispose], quando a árvore do diálogo já desmontou — disposições imediatas
/// após `showDialog` retornar disparam `'_dependents.isEmpty': is not true`.
class _DeleteAccountDialog extends StatefulWidget {
  const _DeleteAccountDialog();

  @override
  State<_DeleteAccountDialog> createState() => _DeleteAccountDialogState();
}

class _DeleteAccountDialogState extends State<_DeleteAccountDialog> {
  final _passwordController = TextEditingController();

  @override
  void dispose() {
    _passwordController.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => AlertDialog(
    title: const Text('Excluir conta?'),
    content: Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        const Text(
          'Essa ação exclui sua conta e encerra a sessão. Ela não pode ser '
          'desfeita.',
        ),
        const SizedBox(height: AppAppearance.layoutSize16),
        TextField(
          controller: _passwordController,
          obscureText: true,
          autofocus: true,
          decoration: const InputDecoration(
            labelText: 'Digite sua senha',
            prefixIcon: Icon(Icons.lock_outline_rounded),
          ),
        ),
      ],
    ),
    actions: [
      TextButton(
        onPressed: () => Navigator.of(context).pop(),
        child: const Text('Manter conta'),
      ),
      FilledButton(
        onPressed: () => Navigator.of(context).pop(_passwordController.text),
        style: AppAppearance.filledButtonStyle(
          backgroundColor: AppAppearance.paletteRed,
        ),
        child: const Text('Excluir conta'),
      ),
    ],
  );
}
