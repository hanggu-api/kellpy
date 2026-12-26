import 'dart:async';

import 'package:flutter/material.dart';
import 'package:go_router/go_router.dart';
import 'package:intl/intl.dart';
import 'package:provider/provider.dart';

import '../../models/store.dart';
import '../../providers/auth_provider.dart';
import '../../services/store_service.dart';
import '../../theme/app_appearance.dart';
import '../../utils/app_logger.dart';
import '../../utils/avatar_image.dart';
import '../../widgets/client_section_navigation_bar.dart';
import '../../widgets/optimized_network_image.dart';

class BeautyServiceDetailScreen extends StatefulWidget {
  const BeautyServiceDetailScreen({
    super.key,
    required this.slug,
    this.storeService,
  });

  final String slug;
  final StoreService? storeService;

  @override
  State<BeautyServiceDetailScreen> createState() =>
      _BeautyServiceDetailScreenState();
}

class _BeautyServiceDetailScreenState extends State<BeautyServiceDetailScreen> {
  late final StoreService _storeService;
  StoreData? _store;
  String? _error;
  bool _loading = true;
  DateTime _selectedDate = DateTime.now();
  List<StoreAvailabilitySlot> _slots = const [];
  Map<String, List<StoreAvailabilitySlot>> _slotsByDate = {};

  @override
  void initState() {
    super.initState();
    final auth = Provider.of<AuthProvider?>(context, listen: false);
    final tokenProvider = () => auth?.token;
    _storeService =
        widget.storeService ?? StoreService(tokenProvider: tokenProvider);
    unawaited(_loadStore());
  }

  Future<void> _loadStore() async {
    try {
      final store = await _storeService.getStore(widget.slug);
      if (!mounted) return;
      setState(() {
        _store = store;
        _loading = false;
      });
      unawaited(_loadSlots());
    } catch (error, stack) {
      if (!mounted) return;
      setState(() {
        _error = 'Não foi possível carregar os detalhes do salão.';
        _loading = false;
      });
      AppLogger.warn(
        'BeautyServiceDetailScreen',
        'Erro ao carregar loja',
        error: error,
        stack: stack,
      );
    }
  }

  Future<void> _loadSlots() async {
    if (_store == null) return;
    try {
      final slots = await _storeService.getAvailability(
        widget.slug,
        date: _selectedDate,
      );
      if (!mounted) return;
      setState(() {
        _slots = slots
            .where((s) => s.status == 'AVAILABLE')
            .toList(growable: false);
        _slotsByDate = {};
        for (final slot in _slots) {
          final key = DateFormat(
            'yyyy-MM-dd',
          ).format(slot.date ?? _selectedDate);
          _slotsByDate.putIfAbsent(key, () => []).add(slot);
        }
      });
    } catch (error) {
      if (!mounted) return;
      AppLogger.warn(
        'BeautyServiceDetailScreen',
        'Erro ao carregar horários',
        error: error,
      );
    }
  }

  Future<void> _pickDate(BuildContext context) async {
    final picked = await showDatePicker(
      context: context,
      initialDate: _selectedDate,
      firstDate: DateTime.now(),
      lastDate: DateTime.now().add(const Duration(days: 30)),
    );
    if (picked != null && picked != _selectedDate) {
      setState(() {
        _selectedDate = picked;
        _slots = const [];
        _slotsByDate = {};
      });
      await _loadSlots();
    }
  }

  void _bookSlot(StoreAvailabilitySlot slot) {
    final service = _store?.services.firstWhere(
      (s) => s.id == slot.serviceId,
      orElse: () => StoreOffering(
        id: slot.serviceId ?? '',
        name: slot.serviceName ?? 'Serviço',
        priceCents: 0,
        description: '',
      ),
    );
    context.pushNamed(
      'beauty_booking',
      extra: {
        'store': _store,
        'slot': slot,
        'priceCents': service?.priceCents ?? 0,
      },
    );
  }

  String _formatPrice(int cents) {
    final value = cents / 100;
    return NumberFormat.currency(locale: 'pt_BR', symbol: 'R\$').format(value);
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        title: _store != null ? Text(_store!.name) : const Text('Salão'),
        centerTitle: true,
      ),
      body: _loading && _store == null
          ? const Center(child: CircularProgressIndicator())
          : _error != null && _store == null
          ? Center(
              child: Column(
                mainAxisAlignment: MainAxisAlignment.center,
                children: [
                  const Icon(
                    Icons.error_outline,
                    size: 48,
                    color: AppAppearance.paletteGrey,
                  ),
                  const SizedBox(height: 12),
                  Text(
                    _error!,
                    textAlign: TextAlign.center,
                    style: const TextStyle(color: AppAppearance.paletteGrey),
                  ),
                  const SizedBox(height: 16),
                  ElevatedButton(
                    onPressed: () {
                      setState(() => _loading = true);
                      unawaited(_loadStore());
                    },
                    child: const Text('Tentar novamente'),
                  ),
                ],
              ),
            )
          : CustomScrollView(
              slivers: [
                SliverToBoxAdapter(child: _buildStoreHeader()),
                SliverToBoxAdapter(child: _buildDatePicker()),
                SliverToBoxAdapter(child: _buildServicesSection()),
                SliverToBoxAdapter(child: _buildSlotsSection()),
              ],
            ),
      bottomNavigationBar: ClientSectionNavigationBar(
        currentLocation: '/client/beauty/${widget.slug}',
      ),
    );
  }

  Widget _buildStoreHeader() {
    if (_store == null) return const SizedBox.shrink();
    final store = _store!;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        if (store.heroImage != null || store.logoImage != null)
          SizedBox(
            height: 200,
            width: double.infinity,
            child: OptimizedNetworkImage.network(
              store.heroImage ?? store.logoImage!,
              fit: BoxFit.cover,
              errorBuilder: (_, _, _) => Container(
                height: 200,
                color: AppAppearance.paletteGrey.shade200,
                child: const Icon(
                  Icons.store,
                  size: 64,
                  color: AppAppearance.paletteGrey,
                ),
              ),
            ),
          ),
        Padding(
          padding: const EdgeInsets.all(16),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                children: [
                  Expanded(
                    child: Text(
                      store.name,
                      style: const TextStyle(
                        fontSize: AppAppearance.fontSizeDisplay,
                        fontWeight: AppAppearance.fontWeightBold,
                      ),
                    ),
                  ),
                  if (store.ratingAvg != null)
                    Row(
                      children: [
                        const Icon(
                          Icons.star,
                          color: AppAppearance.paletteAmber,
                          size: 20,
                        ),
                        const SizedBox(width: 4),
                        Text(
                          '${store.ratingAvg!.toStringAsFixed(1)}',
                          style: const TextStyle(
                            fontWeight: AppAppearance.fontWeightBold,
                          ),
                        ),
                        Text(
                          ' (${store.ratingCount})',
                          style: const TextStyle(
                            color: AppAppearance.paletteGrey,
                          ),
                        ),
                      ],
                    ),
                ],
              ),
              const SizedBox(height: 8),
              Row(
                children: [
                  const Icon(
                    Icons.location_on,
                    size: 16,
                    color: AppAppearance.paletteGrey,
                  ),
                  const SizedBox(width: 4),
                  Expanded(
                    child: Text(
                      [
                            store.location.address,
                            store.location.neighborhood,
                            store.location.city,
                            store.location.state,
                          ]
                          .whereType<String>()
                          .where((p) => p.trim().isNotEmpty)
                          .join(', '),
                      style: const TextStyle(color: AppAppearance.paletteGrey),
                    ),
                  ),
                ],
              ),
              if (store.bookingEnabled) ...[
                const SizedBox(height: 8),
                Row(
                  children: [
                    const Icon(
                      Icons.access_time,
                      size: 16,
                      color: AppAppearance.paletteGreen,
                    ),
                    const SizedBox(width: 4),
                    const Text(
                      'Agendamento disponível',
                      style: TextStyle(
                        color: AppAppearance.paletteGreen,
                        fontWeight: AppAppearance.fontWeightMedium,
                      ),
                    ),
                  ],
                ),
              ],
              if (store.description != null &&
                  store.description!.isNotEmpty) ...[
                const SizedBox(height: 12),
                Text(
                  store.description!,
                  style: const TextStyle(color: AppAppearance.paletteGrey),
                ),
              ],
            ],
          ),
        ),
        const Divider(height: 1),
      ],
    );
  }

  Widget _buildDatePicker() {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 8),
      child: Row(
        children: [
          const Icon(
            Icons.calendar_today,
            size: 20,
            color: AppAppearance.paletteGrey,
          ),
          const SizedBox(width: 8),
          Text(
            DateFormat('EEEE, dd/MM/yyyy', 'pt_BR').format(_selectedDate),
            style: const TextStyle(
              fontSize: AppAppearance.fontSizeBodyLarge,
              fontWeight: AppAppearance.fontWeightSemiBold,
            ),
          ),
          const Spacer(),
          TextButton(
            onPressed: () => _pickDate(context),
            child: const Text('Escolher data'),
          ),
        ],
      ),
    );
  }

  Widget _buildServicesSection() {
    if (_store == null || _store!.services.isEmpty)
      return const SizedBox.shrink();
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(16, 16, 16, 8),
          child: Row(
            children: [
              const Icon(
                Icons.workspace_premium,
                size: 20,
                color: AppAppearance.paletteGrey,
              ),
              const SizedBox(width: 8),
              const Text(
                'Serviços',
                style: TextStyle(
                  fontSize: AppAppearance.fontSizeTitle,
                  fontWeight: AppAppearance.fontWeightBold,
                ),
              ),
            ],
          ),
        ),
        Padding(
          padding: const EdgeInsets.symmetric(horizontal: 16),
          child: Wrap(
            spacing: 8,
            runSpacing: 8,
            children: _store!.services
                .map((service) {
                  return ChoiceChip(
                    label: Text(
                      '${service.name} • ${_formatPrice(service.priceCents)}',
                    ),
                    selected: false,
                    onSelected: (_) {},
                    backgroundColor: AppAppearance.paletteGrey.shade100,
                    selectedColor: AppAppearance.primary.withValues(
                      alpha: 0.15,
                    ),
                  );
                })
                .toList(growable: false),
          ),
        ),
        if (_store!.professionals.isNotEmpty) ...[
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 16, 16, 8),
            child: Row(
              children: [
                const Icon(
                  Icons.person,
                  size: 20,
                  color: AppAppearance.paletteGrey,
                ),
                const SizedBox(width: 8),
                const Text(
                  'Profissionais',
                  style: TextStyle(
                    fontSize: AppAppearance.fontSizeTitle,
                    fontWeight: AppAppearance.fontWeightBold,
                  ),
                ),
              ],
            ),
          ),
          SizedBox(
            height: 110,
            child: ListView.builder(
              scrollDirection: Axis.horizontal,
              padding: const EdgeInsets.symmetric(horizontal: 16),
              itemCount: _store!.professionals.length,
              itemBuilder: (context, index) {
                final prof = _store!.professionals[index];
                return Container(
                  width: 100,
                  margin: const EdgeInsets.only(right: 12),
                  child: Column(
                    children: [
                      CircleAvatar(
                        radius: AppAppearance.radiusExtraLarge,
                        backgroundImage: avatarImageProvider(prof.photoUrl),
                        child: prof.photoUrl == null
                            ? const Icon(Icons.person, size: 32)
                            : null,
                      ),
                      const SizedBox(height: 6),
                      Text(
                        prof.name,
                        style: const TextStyle(
                          fontWeight: AppAppearance.fontWeightSemiBold,
                        ),
                        textAlign: TextAlign.center,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                      ),
                      Text(
                        prof.role,
                        style: const TextStyle(
                          fontSize: AppAppearance.fontSizeCaption,
                          color: AppAppearance.paletteGrey,
                        ),
                        textAlign: TextAlign.center,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                      ),
                    ],
                  ),
                );
              },
            ),
          ),
        ],
        const Divider(height: 1),
      ],
    );
  }

  Widget _buildSlotsSection() {
    if (_store == null) return const SizedBox.shrink();
    final key = DateFormat('yyyy-MM-dd').format(_selectedDate);
    final slots = _slotsByDate[key] ?? const [];

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(16, 16, 16, 8),
          child: Row(
            children: [
              const Icon(
                Icons.access_time,
                size: 20,
                color: AppAppearance.paletteGrey,
              ),
              const SizedBox(width: 8),
              Text(
                'Horários disponíveis para ${DateFormat('dd/MM', 'pt_BR').format(_selectedDate)}',
                style: const TextStyle(
                  fontSize: AppAppearance.fontSizeTitle,
                  fontWeight: AppAppearance.fontWeightBold,
                ),
              ),
            ],
          ),
        ),
        if (slots.isEmpty)
          Padding(
            padding: const EdgeInsets.all(16),
            child: Center(
              child: Column(
                children: [
                  const Icon(
                    Icons.event_busy,
                    size: 48,
                    color: AppAppearance.paletteGrey,
                  ),
                  const SizedBox(height: 8),
                  const Text('Não há horários disponíveis nesta data.'),
                ],
              ),
            ),
          )
        else
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 16),
            child: Wrap(
              spacing: 8,
              runSpacing: 8,
              children: slots
                  .map((slot) {
                    final serviceName = slot.serviceName ?? 'Serviço';
                    final profName = slot.professional?.name ?? '';
                    return ActionChip(
                      label: Column(
                        mainAxisSize: MainAxisSize.min,
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            '${slot.startTime} - ${slot.endTime}',
                            style: const TextStyle(
                              fontWeight: AppAppearance.fontWeightSemiBold,
                            ),
                          ),
                          if (serviceName.isNotEmpty)
                            Text(
                              serviceName,
                              style: const TextStyle(
                                fontSize: AppAppearance.fontSizeCaption,
                                color: AppAppearance.paletteGrey,
                              ),
                            ),
                          if (profName.isNotEmpty)
                            Text(
                              'com $profName',
                              style: const TextStyle(
                                fontSize: AppAppearance.fontSizeCaption,
                                color: AppAppearance.paletteGrey,
                              ),
                            ),
                        ],
                      ),
                      onPressed: () => _bookSlot(slot),
                    );
                  })
                  .toList(growable: false),
            ),
          ),
        const SizedBox(height: 80),
      ],
    );
  }
}
