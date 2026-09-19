import 'package:flutter/material.dart';
import 'package:provider/provider.dart';
import '../../providers/auth_provider.dart';
import '../../services/provider_api.dart';
import '../../widgets/account_deletion_button.dart';

class ProviderProfileScreen extends StatefulWidget {
  final ProviderApi? api;
  const ProviderProfileScreen({super.key, this.api});
  @override
  State<ProviderProfileScreen> createState() => _ProviderProfileScreenState();
}

class _ProviderProfileScreenState extends State<ProviderProfileScreen> {
  final _form = GlobalKey<FormState>();
  final _bio = TextEditingController();
  final _radius = TextEditingController();
  final _model = TextEditingController();
  final _color = TextEditingController();
  final _plate = TextEditingController();
  late final ProviderApi _api;
  String? _vehicle, _error;
  bool _loading = true, _saving = false;

  @override
  void initState() {
    super.initState();
    final auth = context.read<AuthProvider>();
    _api = widget.api ?? ProviderApi(token: () => auth.token);
    _load();
  }

  Future<void> _load() async {
    setState(() { _loading = true; _error = null; });
    try {
      final profile = await _api.request('GET', '/providers/me') as Map;
      if (!mounted) return;
      _bio.text = profile['bio'] as String? ?? '';
      _radius.text = '${profile['serviceAreaRadiusKm'] ?? 20}';
      _model.text = profile['vehicleModel'] as String? ?? '';
      _color.text = profile['vehicleColor'] as String? ?? '';
      _plate.text = profile['vehiclePlate'] as String? ?? '';
      _vehicle = ['carro', 'moto'].contains(profile['vehicleType']) ? profile['vehicleType'] as String : null;
    } catch (e) {
      if (mounted) _error = e.toString().replaceFirst('Exception: ', '');
    } finally {
      if (mounted) setState(() => _loading = false);
    }
  }

  Future<void> _save() async {
    if (_saving || !_form.currentState!.validate()) return;
    setState(() => _saving = true);
    try {
      await _api.request('PUT', '/providers/me', {
        'bio': _bio.text.trim(), 'serviceAreaRadiusKm': double.parse(_radius.text.replaceAll(',', '.')),
        'vehicleType': _vehicle, 'vehicleModel': _model.text.trim(),
        'vehicleColor': _color.text.trim(), 'vehiclePlate': _plate.text.trim().toUpperCase(),
      });
      if (mounted) ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content: Text('Perfil e veículo salvos.')));
    } catch (e) {
      if (mounted) ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(e.toString().replaceFirst('Exception: ', ''))));
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  @override
  void dispose() {
    for (final controller in [_bio, _radius, _model, _color, _plate]) { controller.dispose(); }
    _api.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final auth = context.watch<AuthProvider>();
    return Scaffold(appBar: AppBar(title: const Text('Perfil e veículo')),
      body: _loading ? const Center(child: CircularProgressIndicator()) : _error != null
        ? Center(child: Column(mainAxisSize: MainAxisSize.min, children: [Text(_error!), TextButton(onPressed: _load, child: const Text('Tentar novamente'))]))
        : Form(key: _form, child: ListView(padding: const EdgeInsets.all(20), children: [
          Text(auth.user?.name ?? 'Motorista', style: Theme.of(context).textTheme.headlineSmall),
          const SizedBox(height: 8), Text(auth.user?.phone ?? auth.user?.email ?? ''),
          const SizedBox(height: 24), const Text('Seu veículo determina quais viagens você recebe.'),
          const SizedBox(height: 16),
          DropdownButtonFormField<String>(initialValue: _vehicle, decoration: const InputDecoration(labelText: 'Tipo de veículo'),
            items: const [DropdownMenuItem(value: 'carro', child: Text('Carro')), DropdownMenuItem(value: 'moto', child: Text('Moto'))],
            onChanged: _saving ? null : (value) => setState(() => _vehicle = value),
            validator: (v) => v == null ? 'Selecione carro ou moto' : null),
          const SizedBox(height: 16),
          TextFormField(controller: _model, maxLength: 80, decoration: const InputDecoration(labelText: 'Modelo do veículo'),
            validator: (v) => (v?.trim().length ?? 0) < 2 ? 'Informe o modelo' : null),
          const SizedBox(height: 8),
          TextFormField(controller: _color, maxLength: 40, decoration: const InputDecoration(labelText: 'Cor'),
            validator: (v) => (v?.trim().length ?? 0) < 2 ? 'Informe a cor' : null),
          const SizedBox(height: 8),
          TextFormField(controller: _plate, maxLength: 10, textCapitalization: TextCapitalization.characters,
            decoration: const InputDecoration(labelText: 'Placa'),
            validator: (v) => RegExp(r'^[A-Za-z0-9-]{4,10}$').hasMatch(v?.trim() ?? '') ? null : 'Informe uma placa válida'),
          const SizedBox(height: 8),
          TextFormField(controller: _radius, keyboardType: const TextInputType.numberWithOptions(decimal: true),
            decoration: const InputDecoration(labelText: 'Raio de atendimento (km)'), validator: (v) {
              final n = double.tryParse((v ?? '').replaceAll(',', '.'));
              return n == null || !n.isFinite || n < 1 || n > 500 ? 'Informe um raio entre 1 e 500 km' : null;
            }),
          const SizedBox(height: 16),
          TextFormField(controller: _bio, maxLength: 500, maxLines: 3, decoration: const InputDecoration(labelText: 'Sobre você')),
          const SizedBox(height: 16),
          FilledButton(onPressed: _saving ? null : _save, child: Text(_saving ? 'Salvando…' : 'Salvar perfil e veículo')),
          const SizedBox(height: 24), const AccountDeletionButton(),
        ])),
    );
  }
}
