import 'dart:async';

import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../../providers/auth_provider.dart';
import '../../services/provider_api.dart';

class ClientFavoriteDriverScreen extends StatefulWidget {
  const ClientFavoriteDriverScreen({super.key, this.api});

  final ProviderApi? api;

  @override
  State<ClientFavoriteDriverScreen> createState() =>
      _ClientFavoriteDriverScreenState();
}

class _ClientFavoriteDriverScreenState
    extends State<ClientFavoriteDriverScreen> {
  late final ProviderApi _api;
  late final bool _ownsApi;
  final _queryController = TextEditingController();
  Map<String, dynamic>? _favorite;
  List<Map<String, dynamic>> _results = const [];
  bool _loading = true;
  bool _searching = false;
  String? _error;

  @override
  void initState() {
    super.initState();
    final auth = context.read<AuthProvider>();
    _api = widget.api ?? ProviderApi(token: () => auth.token);
    _ownsApi = widget.api == null;
    unawaited(_load());
  }

  @override
  void dispose() {
    _queryController.dispose();
    if (_ownsApi) _api.dispose();
    super.dispose();
  }

  Future<void> _load() async {
    setState(() {
      _loading = true;
      _error = null;
    });
    try {
      final response = await _api.request('GET', '/driver-network/favorite');
      if (response is! Map) {
        throw const FormatException('Resposta inválida ao carregar favorito.');
      }
      final favorite = response['favorite'];
      if (!mounted) return;
      setState(() {
        _favorite = favorite is Map
            ? Map<String, dynamic>.from(favorite)
            : null;
        _loading = false;
      });
    } catch (error) {
      if (!mounted) return;
      setState(() {
        _error = _message(error);
        _loading = false;
      });
    }
  }

  Future<void> _search() async {
    final query = _queryController.text.trim();
    if (query.length < 2) {
      setState(() {
        _results = const [];
        _error = 'Digite pelo menos 2 letras para pesquisar.';
      });
      return;
    }
    setState(() {
      _searching = true;
      _error = null;
    });
    try {
      final response = await _api.request(
        'GET',
        '/driver-network/drivers/search?q=${Uri.encodeQueryComponent(query)}',
      );
      if (response is! List) {
        throw const FormatException(
          'Resposta inválida ao pesquisar motoristas.',
        );
      }
      if (!mounted) return;
      setState(() {
        _results = response
            .whereType<Map>()
            .map((driver) => Map<String, dynamic>.from(driver))
            .toList(growable: false);
      });
    } catch (error) {
      if (mounted) setState(() => _error = _message(error));
    } finally {
      if (mounted) setState(() => _searching = false);
    }
  }

  Future<void> _setFavorite(String? providerId) async {
    try {
      await _api.request('PUT', '/driver-network/favorite', {
        'providerId': providerId,
      });
      if (!mounted) return;
      setState(() => _results = const []);
      await _load();
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(
            providerId == null
                ? 'Motorista favorito removido.'
                : 'Motorista favorito atualizado.',
          ),
        ),
      );
    } catch (error) {
      if (mounted) setState(() => _error = _message(error));
    }
  }

  String _message(Object error) =>
      error.toString().replaceFirst('Exception: ', '');

  Widget _driverCard(Map<String, dynamic> driver, {required Widget trailing}) {
    final name = driver['name']?.toString() ?? 'Motorista';
    final vehicle = [
      driver['vehicleType']?.toString(),
      driver['vehicleModel']?.toString(),
    ].whereType<String>().where((value) => value.isNotEmpty).join(' · ');
    final avatarUrl = driver['avatarUrl']?.toString();
    return Card(
      child: ListTile(
        leading: CircleAvatar(
          backgroundImage: avatarUrl == null || avatarUrl.isEmpty
              ? null
              : NetworkImage(avatarUrl),
          child: avatarUrl == null || avatarUrl.isEmpty
              ? const Icon(Icons.person_outline_rounded)
              : null,
        ),
        title: Text(name),
        subtitle: vehicle.isEmpty ? null : Text(vehicle),
        trailing: trailing,
      ),
    );
  }

  @override
  Widget build(BuildContext context) => Scaffold(
    appBar: AppBar(title: const Text('Motorista favorito')),
    body: _loading
        ? const Center(child: CircularProgressIndicator())
        : RefreshIndicator(
            onRefresh: _load,
            child: ListView(
              physics: const AlwaysScrollableScrollPhysics(),
              padding: const EdgeInsets.all(16),
              children: [
                const Text(
                  'Escolha um motorista aprovado para receber suas '
                  'solicitações primeiro.',
                ),
                const SizedBox(height: 12),
                if (_error != null) ...[
                  Text(
                    _error!,
                    style: TextStyle(
                      color: Theme.of(context).colorScheme.error,
                    ),
                  ),
                  Align(
                    alignment: Alignment.centerLeft,
                    child: TextButton(
                      onPressed: _loading ? null : _load,
                      child: const Text('Tentar novamente'),
                    ),
                  ),
                ],
                if (_favorite != null)
                  _driverCard(
                    _favorite!,
                    trailing: TextButton(
                      onPressed: () => _setFavorite(null),
                      child: const Text('Remover'),
                    ),
                  ),
                TextField(
                  controller: _queryController,
                  textInputAction: TextInputAction.search,
                  onSubmitted: (_) => _search(),
                  decoration: InputDecoration(
                    labelText: 'Encontrar motoristas',
                    hintText: 'Nome do motorista',
                    prefixIcon: const Icon(Icons.search),
                    suffixIcon: IconButton(
                      tooltip: 'Pesquisar',
                      onPressed: _searching ? null : _search,
                      icon: const Icon(Icons.arrow_forward_rounded),
                    ),
                  ),
                ),
                if (_searching) ...[
                  const SizedBox(height: 8),
                  const LinearProgressIndicator(),
                ],
                const SizedBox(height: 8),
                ..._results.map(
                  (driver) => _driverCard(
                    driver,
                    trailing: FilledButton(
                      onPressed: () => _setFavorite(driver['id']?.toString()),
                      child: Text(
                        _favorite?['id'] == driver['id']
                            ? 'Selecionado'
                            : 'Favoritar',
                      ),
                    ),
                  ),
                ),
              ],
            ),
          ),
  );
}
