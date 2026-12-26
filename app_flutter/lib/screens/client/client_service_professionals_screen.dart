import 'package:flutter/material.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'dart:async';

import 'package:flowai/theme/app_appearance.dart';
import '../../providers/auth_provider.dart';
import '../../providers/location_provider.dart';
import '../../services/store_service.dart';
import '../../widgets/app_ui/app_status_view.dart';
import '../../widgets/store_service_request_page.dart';
import '../../widgets/client_section_navigation_bar.dart';

class ClientServiceProfessionalsScreen extends StatefulWidget {
  const ClientServiceProfessionalsScreen({
    super.key,
    this.initialProfessionals,
  });

  final List<Map<String, dynamic>>? initialProfessionals;

  @override
  State<ClientServiceProfessionalsScreen> createState() =>
      _ClientServiceProfessionalsScreenState();
}

class _ClientServiceProfessionalsScreenState
    extends State<ClientServiceProfessionalsScreen> {
  late final StoreService _service;
  late final bool _ownsService;
  Future<List<Map<String, dynamic>>>? _professionals;
  String? _locationError;
  final _searchController = TextEditingController();
  Timer? _searchDebounce;
  List<Map<String, dynamic>> _suggestions = const [];
  String? _selectedProfessionCode;

  @override
  void initState() {
    super.initState();
    _ownsService = true;
    _service = StoreService(
      tokenProvider: () => context.read<AuthProvider>().token,
    );
    if (widget.initialProfessionals case final professionals?) {
      _professionals = Future.value(professionals);
    } else {
      _load();
    }
  }

  Future<void> _load() async {
    if (!mounted) return;
    setState(() {
      _locationError = null;
      _professionals = null;
    });

    final location = context.read<LocationProvider>();
    late final CurrentLocationSnapshot snapshot;
    try {
      snapshot = await location.getCurrentLocation();
    } catch (_) {
      if (!mounted) return;
      setState(() {
        _locationError =
            'Ative a localização para encontrar profissionais próximos.';
        _professionals = Future.value(const []);
      });
      return;
    }
    if (!mounted) return;
    final position = snapshot.position;
    setState(() {
      _professionals = _service.discoverNearbyProfessionals(
        latitude: position.latitude,
        longitude: position.longitude,
        professionCode: _selectedProfessionCode,
      );
    });
  }

  @override
  void dispose() {
    _searchDebounce?.cancel();
    _searchController.dispose();
    if (_ownsService) _service.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: const Text('Mão de obra')),
      bottomNavigationBar: const ClientSectionNavigationBar(
        currentLocation: '/client/service-professionals',
      ),
      body: FutureBuilder<List<Map<String, dynamic>>>(
        future: _professionals,
        builder: (context, snapshot) {
          if (_locationError != null) {
            return AppStatusView(
              icon: Icons.location_off_outlined,
              message: _locationError!,
              actionLabel: 'Tentar novamente',
              onAction: _load,
            );
          }
          if (_professionals == null ||
              snapshot.connectionState == ConnectionState.waiting) {
            return const Center(child: CircularProgressIndicator());
          }
          if (snapshot.hasError) {
            final error = snapshot.error;
            return AppStatusView(
              icon: Icons.handyman_outlined,
              message: error is StoreApiException && error.statusCode == 401
                  ? 'Sua sessão expirou. Entre novamente para carregar os profissionais.'
                  : error is StateError
                  ? error.toString().replaceFirst('Bad state: ', '')
                  : 'Não foi possível carregar os profissionais próximos.',
              actionLabel: 'Tentar novamente',
              onAction: _load,
            );
          }
          final professionals = snapshot.data ?? const [];
          if (professionals.isEmpty) {
            return ListView(
              padding: const EdgeInsets.all(AppAppearance.spacing16),
              children: [
                _searchBox(),
                const SizedBox(height: AppAppearance.spacing24),
                AppStatusView(
                  icon: Icons.search_off_rounded,
                  message: 'Ainda não encontramos profissionais nessa região.',
                  actionLabel: 'Pedir propostas',
                  onAction: _openRequest,
                ),
              ],
            );
          }
          return ListView.builder(
            key: const PageStorageKey<String>(
              'client-service-professionals-list',
            ),
            padding: const EdgeInsets.all(AppAppearance.spacing16),
            itemCount: professionals.length + 8,
            itemBuilder: (context, index) {
              if (index == 0) {
                return Text(
                  'Profissionais perto de você',
                  style: Theme.of(context).textTheme.titleLarge,
                );
              }
              if (index == 1) {
                return const SizedBox(height: AppAppearance.spacing4);
              }
              if (index == 2) {
                return Text(
                  'Veja quem atende na sua região e escolha como contratar.',
                  style: Theme.of(
                    context,
                  ).textTheme.bodyMedium?.copyWith(color: AppAppearance.muted),
                );
              }
              if (index == 3) {
                return const SizedBox(height: AppAppearance.spacing16);
              }
              if (index == 4) return _searchBox();
              if (index == 5) {
                return const SizedBox(height: AppAppearance.spacing16);
              }

              final professionalIndex = index - 6;
              if (professionalIndex < professionals.length) {
                return _professionalCard(professionals[professionalIndex]);
              }
              if (professionalIndex == professionals.length) {
                return const SizedBox(height: AppAppearance.spacing8);
              }
              return OutlinedButton.icon(
                onPressed: _openRequest,
                icon: const Icon(Icons.request_quote_outlined),
                label: const Text('Pedir propostas para um serviço'),
              );
            },
          );
        },
      ),
    );
  }

  Widget _searchBox() {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        TextField(
          controller: _searchController,
          onChanged: _onSearchChanged,
          decoration: InputDecoration(
            labelText: 'Buscar serviço ou profissão',
            hintText: 'Ex.: eletricista, instalação, manicure',
            prefixIcon: const Icon(Icons.search_rounded),
            suffixIcon: _searchController.text.isEmpty
                ? null
                : IconButton(
                    tooltip: 'Limpar busca',
                    onPressed: () {
                      _searchController.clear();
                      _selectedProfessionCode = null;
                      setState(() => _suggestions = const []);
                      _load();
                    },
                    icon: const Icon(Icons.close_rounded),
                  ),
          ),
        ),
        if (_suggestions.isNotEmpty)
          Card(
            margin: const EdgeInsets.only(top: 4),
            child: Column(
              children: [
                for (final suggestion in _suggestions.take(6))
                  ListTile(
                    dense: true,
                    leading: const Icon(Icons.handyman_outlined),
                    title: Text(
                      (suggestion['title'] ?? suggestion['name'] ?? '')
                          .toString(),
                    ),
                    subtitle: suggestion['professionTitle'] == null
                        ? null
                        : Text(suggestion['professionTitle'].toString()),
                    onTap: () => _selectSuggestion(suggestion),
                  ),
              ],
            ),
          ),
      ],
    );
  }

  void _onSearchChanged(String value) {
    _searchDebounce?.cancel();
    final query = value.trim();
    if (query.length < 2) {
      setState(() => _suggestions = const []);
      return;
    }
    _searchDebounce = Timer(const Duration(milliseconds: 300), () async {
      try {
        final results = await Future.wait([
          _service.searchServiceProfessions(query, provider: false),
          _service.searchServiceOfferings(query),
        ]);
        if (!mounted || _searchController.text.trim() != query) return;
        setState(() => _suggestions = [...results[0], ...results[1]]);
      } catch (_) {
        if (mounted) setState(() => _suggestions = const []);
      }
    });
  }

  void _selectSuggestion(Map<String, dynamic> suggestion) {
    final code =
        (suggestion['cboCode'] ??
                suggestion['code'] ??
                suggestion['professionCode'])
            ?.toString();
    _searchController.text = (suggestion['title'] ?? suggestion['name'] ?? '')
        .toString();
    _selectedProfessionCode = code;
    setState(() => _suggestions = const []);
    _load();
  }

  Widget _professionalCard(Map<String, dynamic> professional) {
    final name = professional['name'] as String? ?? 'Profissional';
    final profession =
        professional['professionName'] as String? ?? 'Serviços gerais';
    final distance = professional['distanceKm'];
    final status = (professional['verificationStatus'] as String? ?? 'PENDING')
        .toUpperCase();
    final verified = status == 'VERIFIED';
    final avatarUrl = professional['avatarUrl'] as String?;
    final distanceLabel = distance is num
        ? '${distance.toStringAsFixed(1)} km'
        : 'Perto de você';
    return Card(
      margin: const EdgeInsets.only(bottom: AppAppearance.spacing12),
      color: AppAppearance.paletteWhite,
      clipBehavior: Clip.antiAlias,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(AppAppearance.radiusLarge),
      ),
      child: InkWell(
        onTap: () => _showProfile(professional),
        child: Padding(
          padding: const EdgeInsets.all(AppAppearance.spacing10),
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              CircleAvatar(
                radius: AppAppearance.layoutSize42,
                backgroundColor: AppAppearance.primary.withValues(alpha: .1),
                backgroundImage: avatarUrl?.trim().isNotEmpty == true
                    ? NetworkImage(avatarUrl!)
                    : null,
                child: avatarUrl?.trim().isNotEmpty == true
                    ? null
                    : Icon(
                        Icons.handyman_outlined,
                        color: AppAppearance.primary,
                      ),
              ),
              const SizedBox(width: AppAppearance.spacing10),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      name,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: const TextStyle(
                        fontWeight: AppAppearance.fontWeightExtraBold,
                      ),
                    ),
                    const SizedBox(height: AppAppearance.spacing2),
                    Text(
                      profession,
                      style: const TextStyle(color: AppAppearance.muted),
                    ),
                    const SizedBox(height: AppAppearance.spacing4),
                    Text(
                      distanceLabel,
                      style: const TextStyle(color: AppAppearance.muted),
                    ),
                    const SizedBox(height: AppAppearance.spacing6),
                    _VerificationBadge(verified: verified),
                    const SizedBox(height: AppAppearance.spacing6),
                    Row(
                      children: [
                        Expanded(
                          child: TextButton.icon(
                            onPressed: () => _showProfile(professional),
                            icon: const Icon(Icons.info_outline_rounded),
                            label: const Text(
                              'Ver detalhes',
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                            ),
                            style:
                                AppAppearance.clientServiceProfessionalResetButtonStyle(),
                          ),
                        ),
                        const SizedBox(width: AppAppearance.spacing6),
                        Flexible(
                          child: FilledButton.icon(
                            onPressed: _openRequest,
                            icon: const Icon(Icons.request_quote_outlined),
                            label: const Text(
                              'Orçamento',
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                            ),
                            style:
                                AppAppearance.clientServiceProfessionalSubmitButtonStyle(),
                          ),
                        ),
                      ],
                    ),
                  ],
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  void _showProfile(Map<String, dynamic> professional) {
    final name = professional['name'] as String? ?? 'Profissional';
    final bio = professional['bio'] as String?;
    showModalBottomSheet<void>(
      context: context,
      showDragHandle: true,
      builder: (context) => Padding(
        padding: const EdgeInsets.fromLTRB(20, 4, 20, 24),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(name, style: Theme.of(context).textTheme.titleLarge),
            const SizedBox(height: 8),
            Text(
              bio?.trim().isNotEmpty == true ? bio! : 'Perfil em construção.',
            ),
            const SizedBox(height: 16),
            FilledButton.icon(
              onPressed: () {
                Navigator.pop(context);
                _openRequest();
              },
              icon: const Icon(Icons.handyman_outlined),
              label: const Text('Solicitar serviço'),
            ),
          ],
        ),
      ),
    );
  }

  void _openRequest() {
    Navigator.of(context).push<void>(
      MaterialPageRoute<void>(
        builder: (_) => StoreServiceRequestPage(
          storeService: _service,
          businessCategoryId: 'service_professional',
          businessCategoryName: 'Mão de obra',
          requestType: 'QUOTE',
          searchProfession: true,
        ),
      ),
    );
  }
}

class _VerificationBadge extends StatelessWidget {
  const _VerificationBadge({required this.verified});

  final bool verified;

  @override
  Widget build(BuildContext context) {
    final color = verified ? AppAppearance.deliveryAccept : AppAppearance.muted;
    return Text(
      verified ? '✓ Verificado' : '◌ Pendente de verificação',
      style: Theme.of(context).textTheme.labelMedium?.copyWith(color: color),
    );
  }
}
