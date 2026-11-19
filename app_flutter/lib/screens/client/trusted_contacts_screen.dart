import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../../providers/auth_provider.dart';
import '../../services/ride_safety_service.dart';
import '../../theme/app_appearance.dart';
import '../../widgets/skeleton.dart';

class TrustedContactsScreen extends StatefulWidget {
  const TrustedContactsScreen({super.key});

  @override
  State<TrustedContactsScreen> createState() => _TrustedContactsScreenState();
}

class _TrustedContactsScreenState extends State<TrustedContactsScreen> {
  List<Map<String, dynamic>> _contacts = const [];
  bool _loading = true;
  bool _saving = false;
  String? _error;

  RideSafetyService get _service =>
      RideSafetyService(token: context.read<AuthProvider>().token);

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    setState(() {
      _loading = true;
      _error = null;
    });
    try {
      final contacts = await _service.loadTrustedContacts();
      if (mounted) setState(() => _contacts = contacts);
    } catch (error) {
      if (mounted) setState(() => _error = error.toString());
    } finally {
      if (mounted) setState(() => _loading = false);
    }
  }

  Future<void> _add() async {
    final name = TextEditingController();
    final phone = TextEditingController();
    final save = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('Adicionar contato'),
        content: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            TextField(
              controller: name,
              textCapitalization: TextCapitalization.words,
              decoration: const InputDecoration(labelText: 'Nome'),
            ),
            const SizedBox(height: AppAppearance.layoutSize12),
            TextField(
              controller: phone,
              keyboardType: TextInputType.phone,
              decoration: const InputDecoration(
                labelText: 'Telefone internacional',
                hintText: '+5511999999999',
                helperText: 'Inclua + e o código do país.',
              ),
            ),
          ],
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context, false),
            child: const CancelActionLabel('Cancelar'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(context, true),
            child: const Text('Salvar'),
          ),
        ],
      ),
    );
    if (save != true || !mounted) return;
    setState(() => _saving = true);
    try {
      await _service.addTrustedContact(
        name: name.text.trim(),
        phone: phone.text.trim(),
      );
      await _load();
    } catch (error) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text(error.toString().replaceFirst('Exception: ', '')),
          ),
        );
      }
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  Future<void> _remove(Map<String, dynamic> contact) async {
    final confirm = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('Remover contato?'),
        content: Text('Remover ${contact['name']} dos contatos de confiança?'),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context, false),
            child: const CancelActionLabel('Cancelar'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(context, true),
            child: const Text('Remover'),
          ),
        ],
      ),
    );
    if (confirm != true || !mounted) return;
    try {
      await _service.deleteTrustedContact(contact['id'] as String);
      await _load();
    } catch (error) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text(error.toString().replaceFirst('Exception: ', '')),
          ),
        );
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: const Text('Contatos de confiança')),
      floatingActionButton: FloatingActionButton.extended(
        onPressed: _saving || _contacts.length >= 5 ? null : _add,
        icon: const Icon(Icons.person_add_alt_1_rounded),
        label: const Text('Adicionar'),
      ),
      body: _loading
          ? const Center(child: ClientListCardSkeletonList(itemCount: 3))
          : _error != null
          ? Center(
              child: Padding(
                padding: const EdgeInsets.all(AppAppearance.spacing24),
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Text(_error!, textAlign: TextAlign.center),
                    const SizedBox(height: AppAppearance.layoutSize16),
                    FilledButton.icon(
                      onPressed: _load,
                      icon: const Icon(Icons.refresh_rounded),
                      label: const Text('Tentar novamente'),
                    ),
                  ],
                ),
              ),
            )
          : Column(
              children: [
                Padding(
                  padding: EdgeInsets.fromLTRB(
                    AppAppearance.pageGutter(context),
                    AppAppearance.spacing16,
                    AppAppearance.pageGutter(context),
                    AppAppearance.spacing8,
                  ),
                  child: const Text(
                    'Ao acionar o SOS durante uma corrida, o Killpy enviará um SMS com um link temporário para acompanhar a localização. Cadastre até 5 pessoas que você confia.',
                  ),
                ),
                Expanded(
                  child: _contacts.isEmpty
                      ? const Center(
                          child: Text('Nenhum contato cadastrado ainda.'),
                        )
                      : ListView.builder(
                          padding: EdgeInsets.fromLTRB(
                            AppAppearance.pageGutter(context),
                            AppAppearance.spacing8,
                            AppAppearance.pageGutter(context),
                            AppAppearance.spacing96,
                          ),
                          itemCount: _contacts.length,
                          itemBuilder: (context, index) {
                            final contact = _contacts[index];
                            return Card(
                              child: ListTile(
                                minVerticalPadding: 12,
                                leading: const CircleAvatar(
                                  child: Icon(Icons.person_outline_rounded),
                                ),
                                title: Text(contact['name'] as String),
                                subtitle: Text(contact['phone'] as String),
                                trailing: IconButton(
                                  tooltip: 'Remover contato',
                                  onPressed: () => _remove(contact),
                                  icon: const Icon(
                                    Icons.delete_outline_rounded,
                                  ),
                                ),
                              ),
                            );
                          },
                        ),
                ),
              ],
            ),
    );
  }
}
