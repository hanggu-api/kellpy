import 'package:flutter/material.dart';

import '../models/store_link_request.dart';
import '../services/store_service.dart';
import '../theme/app_appearance.dart';

typedef SubmitStoreLinkRequest =
    Future<StoreLinkRequest> Function({
      required String storeName,
      required String storeAddress,
      required String storePhone,
    });

Future<StoreLinkRequest?> showStoreLinkRequestSheet(
  BuildContext context, {
  required SubmitStoreLinkRequest onSubmit,
}) {
  return showModalBottomSheet<StoreLinkRequest>(
    context: context,
    isScrollControlled: true,
    useSafeArea: true,
    builder: (_) => StoreLinkRequestSheet(onSubmit: onSubmit),
  );
}

class StoreLinkRequestSheet extends StatefulWidget {
  const StoreLinkRequestSheet({super.key, required this.onSubmit});

  final SubmitStoreLinkRequest onSubmit;

  @override
  State<StoreLinkRequestSheet> createState() => _StoreLinkRequestSheetState();
}

class _StoreLinkRequestSheetState extends State<StoreLinkRequestSheet> {
  final _formKey = GlobalKey<FormState>();
  final _nameController = TextEditingController();
  final _addressController = TextEditingController();
  final _phoneController = TextEditingController();
  bool _submitting = false;
  String? _error;

  @override
  void dispose() {
    _nameController.dispose();
    _addressController.dispose();
    _phoneController.dispose();
    super.dispose();
  }

  Future<void> _submit() async {
    if (_submitting || !_formKey.currentState!.validate()) return;
    setState(() {
      _submitting = true;
      _error = null;
    });
    try {
      final result = await widget.onSubmit(
        storeName: _nameController.text,
        storeAddress: _addressController.text,
        storePhone: _phoneController.text,
      );
      if (mounted) Navigator.of(context).pop(result);
    } catch (error) {
      if (!mounted) return;
      setState(() {
        _error = error is StoreApiException
            ? error.message
            : 'Não foi possível enviar a solicitação: $error';
      });
    } finally {
      if (mounted) setState(() => _submitting = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final bottomInset = MediaQuery.viewInsetsOf(context).bottom;
    return Padding(
      padding: EdgeInsets.fromLTRB(
        AppAppearance.spacing20,
        AppAppearance.spacing16,
        AppAppearance.spacing20,
        AppAppearance.spacing20 + bottomInset,
      ),
      child: SingleChildScrollView(
        child: Form(
          key: _formKey,
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Row(
                children: [
                  const Expanded(
                    child: Text(
                      'Solicitar vínculo da loja',
                      style: TextStyle(
                        fontSize: AppAppearance.fontSizeTitleLarge,
                        fontWeight: AppAppearance.fontWeightBold,
                      ),
                    ),
                  ),
                  IconButton(
                    tooltip: 'Fechar',
                    onPressed: _submitting
                        ? null
                        : () => Navigator.of(context).pop(),
                    icon: const Icon(Icons.close),
                  ),
                ],
              ),
              const SizedBox(height: AppAppearance.spacing8),
              const Text(
                'Informe os dados do estabelecimento. A equipe vai conferir '
                'as informações e aprovar o acesso antes de liberar o painel.',
              ),
              const SizedBox(height: AppAppearance.spacing16),
              TextFormField(
                controller: _nameController,
                textCapitalization: TextCapitalization.words,
                decoration: const InputDecoration(
                  labelText: 'Nome da loja',
                  border: OutlineInputBorder(),
                ),
                validator: (value) {
                  final text = value?.trim() ?? '';
                  if (text.length < 2 || text.length > 120) {
                    return 'Informe o nome da loja.';
                  }
                  return null;
                },
              ),
              const SizedBox(height: AppAppearance.spacing12),
              TextFormField(
                controller: _addressController,
                textCapitalization: TextCapitalization.sentences,
                decoration: const InputDecoration(
                  labelText: 'Endereço completo',
                  border: OutlineInputBorder(),
                ),
                validator: (value) {
                  final text = value?.trim() ?? '';
                  if (text.length < 5 || text.length > 240) {
                    return 'Informe o endereço completo.';
                  }
                  return null;
                },
              ),
              const SizedBox(height: AppAppearance.spacing12),
              TextFormField(
                controller: _phoneController,
                keyboardType: TextInputType.phone,
                decoration: const InputDecoration(
                  labelText: 'Telefone da loja com DDD',
                  border: OutlineInputBorder(),
                ),
                validator: (value) {
                  final digits = (value ?? '').replaceAll(RegExp(r'\D'), '');
                  if (digits.length < 8 || digits.length > 20) {
                    return 'Informe um telefone válido com DDD.';
                  }
                  return null;
                },
              ),
              if (_error != null) ...[
                const SizedBox(height: AppAppearance.spacing12),
                Text(
                  _error!,
                  style: TextStyle(color: Theme.of(context).colorScheme.error),
                ),
              ],
              const SizedBox(height: AppAppearance.spacing16),
              FilledButton(
                onPressed: _submitting ? null : _submit,
                style: AppAppearance.filledButtonStyle(
                  minimumSize: const Size.fromHeight(52),
                ),
                child: _submitting
                    ? const SizedBox(
                        width: 22,
                        height: 22,
                        child: CircularProgressIndicator(strokeWidth: 2),
                      )
                    : const Text('Enviar para análise'),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
