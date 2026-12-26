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
import '../../widgets/client_section_navigation_bar.dart';

class BeautyBookingScreen extends StatefulWidget {
  const BeautyBookingScreen({super.key});

  @override
  State<BeautyBookingScreen> createState() => _BeautyBookingScreenState();
}

class _BeautyBookingScreenState extends State<BeautyBookingScreen> {
  late final StoreService _storeService;
  StoreData? _store;
  StoreAvailabilitySlot? _slot;
  int _priceCents = 0;
  String? _error;
  bool _loading = false;
  String? _appointmentStatus;
  final _noteController = TextEditingController();

  @override
  void initState() {
    super.initState();
    final auth = Provider.of<AuthProvider?>(context, listen: false);
    final tokenProvider = () => auth?.token;
    _storeService = StoreService(tokenProvider: tokenProvider);
    final extra = ModalRoute.of(context)?.settings.arguments as Map?;
    if (extra != null) {
      _store = extra['store'] as StoreData?;
      _slot = extra['slot'] as StoreAvailabilitySlot?;
      _priceCents = (extra['priceCents'] as int?) ?? 0;
    }
  }

  @override
  void dispose() {
    _noteController.dispose();
    super.dispose();
  }

  String _formatPrice(int cents) {
    final value = cents / 100;
    return NumberFormat.currency(locale: 'pt_BR', symbol: 'R\$').format(value);
  }

  String _formatDateTime(DateTime? date, String time) {
    if (date == null) return time;
    return '${DateFormat('dd/MM/yyyy', 'pt_BR').format(date)} $time';
  }

  Future<void> _confirmBooking() async {
    if (_store == null || _slot == null) return;
    setState(() {
      _loading = true;
      _error = null;
    });
    try {
      final appointment = await _storeService.requestStoreAppointment(
        slug: _store!.slug,
        slotId: _slot!.id,
        customerNote: _noteController.text.trim().isEmpty
            ? null
            : _noteController.text.trim(),
      );
      if (!{'CONFIRMED', 'PENDING'}.contains(appointment.status)) {
        throw const FormatException('Status de agendamento inválido.');
      }
      if (!mounted) return;
      setState(() {
        _appointmentStatus = appointment.status;
        _loading = false;
      });
    } catch (error, stack) {
      if (!mounted) return;
      setState(() {
        _error = 'Não foi possível agendar. Tente novamente.';
        _loading = false;
      });
      AppLogger.warn(
        'BeautyBookingScreen',
        'Erro ao agendar',
        error: error,
        stack: stack,
      );
    }
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: const Text('Agendar horário'), centerTitle: true),
      body: _appointmentStatus != null
          ? Center(
              child: Column(
                mainAxisAlignment: MainAxisAlignment.center,
                children: [
                  Icon(
                    _appointmentStatus == 'CONFIRMED'
                        ? Icons.check_circle
                        : Icons.hourglass_top_rounded,
                    size: 64,
                    color: _appointmentStatus == 'CONFIRMED'
                        ? AppAppearance.paletteGreen
                        : AppAppearance.paletteAmber,
                  ),
                  const SizedBox(height: 16),
                  Text(
                    _appointmentStatus == 'CONFIRMED'
                        ? 'Agendamento confirmado!'
                        : 'Solicitação enviada!',
                    style: TextStyle(
                      fontSize: AppAppearance.fontSizeHeading,
                      fontWeight: AppAppearance.fontWeightBold,
                    ),
                  ),
                  const SizedBox(height: 8),
                  Text(
                    _appointmentStatus == 'CONFIRMED'
                        ? _store != null
                            ? 'Seu horário no ${_store!.name} foi confirmado.'
                            : 'Agendamento realizado com sucesso.'
                        : 'A loja ainda precisa confirmar seu horário.',
                    textAlign: TextAlign.center,
                    style: const TextStyle(color: AppAppearance.paletteGrey),
                  ),
                  const SizedBox(height: 24),
                  ElevatedButton(
                    onPressed: () {
                      context.pop();
                      context.pop();
                    },
                    child: const Text('Concluir'),
                  ),
                ],
              ),
            )
          : _store == null || _slot == null
          ? const Center(child: CircularProgressIndicator())
          : SingleChildScrollView(
              padding: const EdgeInsets.all(16),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Card(
                    child: Padding(
                      padding: const EdgeInsets.all(16),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Row(
                            children: [
                              const Icon(
                                Icons.store,
                                color: AppAppearance.paletteGrey,
                              ),
                              const SizedBox(width: 8),
                              Expanded(
                                child: Text(
                                  _store!.name,
                                  style: const TextStyle(
                                    fontSize: AppAppearance.fontSizeTitle,
                                    fontWeight: AppAppearance.fontWeightBold,
                                  ),
                                ),
                              ),
                            ],
                          ),
                          const SizedBox(height: 8),
                          Row(
                            children: [
                              const Icon(
                                Icons.access_time,
                                size: 16,
                                color: AppAppearance.paletteGrey,
                              ),
                              const SizedBox(width: 4),
                              Expanded(
                                child: Text(
                                  _formatDateTime(
                                    _slot!.date,
                                    '${_slot!.startTime} - ${_slot!.endTime}',
                                  ),
                                  style: const TextStyle(
                                    color: AppAppearance.paletteGrey,
                                  ),
                                ),
                              ),
                            ],
                          ),
                          if (_slot!.serviceName != null &&
                              _slot!.serviceName!.isNotEmpty) ...[
                            const SizedBox(height: 4),
                            Row(
                              children: [
                                const Icon(
                                  Icons.workspace_premium,
                                  size: 16,
                                  color: AppAppearance.paletteGrey,
                                ),
                                const SizedBox(width: 4),
                                Expanded(
                                  child: Text(
                                    _slot!.serviceName!,
                                    style: const TextStyle(
                                      color: AppAppearance.paletteGrey,
                                    ),
                                  ),
                                ),
                              ],
                            ),
                          ],
                          if (_slot!.professional?.name != null &&
                              _slot!.professional!.name.isNotEmpty) ...[
                            const SizedBox(height: 4),
                            Row(
                              children: [
                                const Icon(
                                  Icons.person,
                                  size: 16,
                                  color: AppAppearance.paletteGrey,
                                ),
                                const SizedBox(width: 4),
                                Expanded(
                                  child: Text(
                                    'com ${_slot!.professional!.name}',
                                    style: const TextStyle(
                                      color: AppAppearance.paletteGrey,
                                    ),
                                  ),
                                ),
                              ],
                            ),
                          ],
                          const Divider(height: 24),
                          Row(
                            mainAxisAlignment: MainAxisAlignment.spaceBetween,
                            children: [
                              const Text(
                                'Valor',
                                style: TextStyle(
                                  fontWeight: AppAppearance.fontWeightMedium,
                                ),
                              ),
                              Text(
                                _formatPrice(_priceCents),
                                style: const TextStyle(
                                  fontWeight: AppAppearance.fontWeightBold,
                                  fontSize: AppAppearance.fontSizeBodyLarge,
                                ),
                              ),
                            ],
                          ),
                        ],
                      ),
                    ),
                  ),
                  const SizedBox(height: 16),
                  const Text(
                    'Observações para o profissional',
                    style: TextStyle(
                      fontWeight: AppAppearance.fontWeightSemiBold,
                    ),
                  ),
                  const SizedBox(height: 8),
                  TextField(
                    controller: _noteController,
                    maxLines: 3,
                    decoration: InputDecoration(
                      hintText:
                          'Ex: Cabelo com luzes, preferência por produto sem amônia',
                      filled: true,
                      fillColor: AppAppearance.paletteGrey.shade100,
                      border: OutlineInputBorder(
                        borderRadius: BorderRadius.circular(
                          AppAppearance.radiusMedium,
                        ),
                        borderSide: BorderSide.none,
                      ),
                      contentPadding: const EdgeInsets.all(12),
                    ),
                  ),
                  const SizedBox(height: 24),
                  if (_error != null)
                    Padding(
                      padding: const EdgeInsets.only(bottom: 12),
                      child: Text(
                        _error!,
                        style: const TextStyle(
                          color: AppAppearance.materialRed,
                        ),
                        textAlign: TextAlign.center,
                      ),
                    ),
                  SizedBox(
                    width: double.infinity,
                    height: 50,
                    child: ElevatedButton(
                      onPressed: _loading ? null : _confirmBooking,
                      child: _loading
                          ? const SizedBox(
                              height: 20,
                              width: 20,
                              child: CircularProgressIndicator(strokeWidth: 2),
                            )
                          : const Text(
                              'Confirmar agendamento',
                              style: TextStyle(
                                fontSize: AppAppearance.fontSizeBodyLarge,
                              ),
                            ),
                    ),
                  ),
                  const SizedBox(height: 16),
                ],
              ),
            ),
      bottomNavigationBar: ClientSectionNavigationBar(
        currentLocation: '/client/beauty/booking',
      ),
    );
  }
}
