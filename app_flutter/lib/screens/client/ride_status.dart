import 'dart:async';

import 'package:flutter/material.dart';
import '../../widgets/osm_map.dart';
import 'package:provider/provider.dart';
import '../../providers/service_provider.dart';
import '../../models/service_model.dart';
import '../../services/ws_service.dart';
import 'package:go_router/go_router.dart';
import '../../theme/brand_theme.dart';
import '../../providers/auth_provider.dart';
import '../../services/maps_service.dart';
import 'ride_rating.dart';
import '../../constants/api_config.dart';

class RideStatusScreen extends StatefulWidget {
  final String serviceId;
  const RideStatusScreen({super.key, required this.serviceId});

  @override
  State<RideStatusScreen> createState() => _RideStatusScreenState();
}

class _RideStatusScreenState extends State<RideStatusScreen> {
  late WsService _ws;
  Timer? _pollTimer;
  late final MapsService _maps;
  List<LatLng> _driverRoute = const [];
  String? _driverRouteKey;
  /// Garante que o modal de avaliação apareça apenas uma vez por viagem.
  bool _ratingShown = false;

  @override
  void initState() {
    super.initState();
    final auth = context.read<AuthProvider>();
    _maps = MapsService(tokenProvider: () => auth.token);
    _ws = WsService(
      tokenProvider: () => auth.token,
      serviceId: widget.serviceId,
    );
        _ws.connect();
    _ws.listen('service:status', (data) {
      if (data['serviceId'] == widget.serviceId) {
        final status = data['status'] as String? ?? '';
        ScaffoldMessenger.of(
          context,
        ).showSnackBar(SnackBar(content: Text('Status: $status')));
        // Quando a viagem é concluída, o modal de avaliação do motorista
        // aparece automaticamente — sem o usuário precisar tocar em nada.
        if (status == 'COMPLETED' && !_ratingShown && mounted) {
          _ratingShown = true;
          WidgetsBinding.instance.addPostFrameCallback((_) {
            if (mounted) _showRatingModal();
          });
        }
      }
    });
    // Sessão morta (close 1008): limpa credenciais e volta ao login.
    _ws.listen('session:invalid', (_) => _forceLogout());
    _ws.listen('location:update', (data) {
      if (data['serviceId'] == widget.serviceId && mounted) {
        context.read<ServiceProvider>().updateDriverLocationLocally(
          widget.serviceId,
          (data['lat'] as num).toDouble(),
          (data['lng'] as num).toDouble(),
        );
      }
    });
    _ws.listen('service:waiting', (data) {
      if (data['serviceId'] == widget.serviceId && mounted) _refreshRide();
    });
    WidgetsBinding.instance.addPostFrameCallback((_) => _refreshRide());
    _pollTimer = Timer.periodic(
      const Duration(seconds: 3),
      (_) => _refreshRide(),
    );
  }

    Future<void> _refreshRide() async {
    if (!mounted) return;
    try {
      final request = await context.read<ServiceProvider>().refreshService(widget.serviceId);
      if (request != null) await _refreshDriverRoute(request);
      // Se a corrida já estava concluída (ex.: o app foi aberto direto na
      // tela de corrida concluída) ou foi concluída sem o evento WS chegar,
      // mostra o modal de avaliação automaticamente.
      if (request?.status == 'COMPLETED' && !_ratingShown && mounted) {
        _ratingShown = true;
        WidgetsBinding.instance.addPostFrameCallback((_) {
          if (mounted) _showRatingModal();
        });
      }
    } catch (_) {
      // The WebSocket remains available if a temporary poll fails.
    }
  }

  /// Exibe o modal de avaliação do motorista de forma automática.
  /// É chamado quando o status da viagem muda para COMPLETED — seja via
  /// evento WebSocket (`service:status`) ou via polling no [_refreshRide].
  Future<void> _showRatingModal() async {
    if (!mounted) return;
    await showDialog(
      context: context,
      barrierDismissible: true,
      builder: (dialogContext) => AlertDialog(
        content: SizedBox(
          width: double.maxFinite,
          child: RideRatingForm(
            serviceId: widget.serviceId,
            onRatingSubmitted: () {
              Navigator.pop(dialogContext);
              if (mounted) {
                GoRouter.of(context).go('/client/home');
              }
            },
          ),
        ),
      ),
    );
  }

  Future<void> _refreshDriverRoute(ServiceRequest request) async {
    final driver = request.assignedDriver;
    if (driver?.lat == null || driver?.lng == null ||
        !['ACCEPTED', 'ARRIVED'].contains(request.status)) return;
    final key = '${driver!.lat!.toStringAsFixed(4)}:${driver.lng!.toStringAsFixed(4)}:${request.status}';
    if (key == _driverRouteKey) return;
    _driverRouteKey = key;
    final points = await _maps.getRoute(
      originLat: driver.lat!, originLng: driver.lng!,
      destLat: request.originLat, destLng: request.originLng,
    );
    if (!mounted || key != _driverRouteKey) return;
    setState(() => _driverRoute = points.map((point) => LatLng(point.lat, point.lng)).toList());
  }

  /// Chamado quando o servidor fecha o WS com 1008 (sessão inválida):
  /// faz logout local e redireciona para o login.
  Future<void> _forceLogout() async {
    if (!mounted) return;
    await context.read<AuthProvider>().logout();
    if (!mounted) return;
    if (context.mounted) context.go('/login');
  }

  @override
  void dispose() {
    _ws.dispose();
    _pollTimer?.cancel();
    _maps.dispose();
    super.dispose();
  }

  /// Mostra o diálogo de confirmação de cancelamento da viagem.
  Future<void> _showCancelDialog() async {
    final reasonCtrl = TextEditingController();
    final result = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('Cancelar viagem'),
        content: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            const Text(
              'Tem a certeza que quer cancelar esta viagem? '
              'Esta ação pode gerar uma taxa de cancelamento.',
              style: TextStyle(fontSize: 14),
            ),
            const SizedBox(height: 16),
            TextField(
              controller: reasonCtrl,
              decoration: const InputDecoration(
                labelText: 'Motivo (opcional)',
                border: OutlineInputBorder(),
              ),
              maxLength: 300,
              maxLines: 2,
            ),
          ],
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(context).pop(false),
            child: const Text('Manter viagem'),
          ),
          FilledButton(
            onPressed: () => Navigator.of(context).pop(true),
            style: FilledButton.styleFrom(
              backgroundColor: const Color(0xFF9B1C1C),
              foregroundColor: Colors.white,
            ),
            child: const Text('Cancelar viagem'),
          ),
        ],
      ),
    );
    if (result != true) return;
    await _cancelRide(reasonCtrl.text.trim());
  }

  /// Cancela a viagem atual através da API.
  Future<void> _cancelRide([String? reason]) async {
    try {
      await context.read<ServiceProvider>().updateStatus(
            widget.serviceId,
            'CANCELLED',
            reason: reason,
          );
      if (!mounted) return;
      final cancelled = context.read<ServiceProvider>().currentRequest;
      final fee = cancelled?.cancellationFee ?? 0.0;
      final compensationMsg = fee > 0
          ? 'Viagem cancelada. O motorista recebeu R\$ ' + fee.toStringAsFixed(2) + ' como compensacao.'
          : 'Viagem cancelada com sucesso.';
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(compensationMsg),
          backgroundColor: const Color(0xFF15945B),
        ),
      );
    } catch (e) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text('Não foi possível cancelar: ${e.toString()}'),
          backgroundColor: const Color(0xFF9B1C1C),
        ),
      );
    }
  }

  @override
  Widget build(BuildContext context) {
    final service = context.watch<ServiceProvider>();
    final request = service.requests.where((r) => r.id == widget.serviceId).firstOrNull;
    if (request == null) {
      return Scaffold(
        appBar: AppBar(title: const Text('Acompanhamento')),
        body: const Center(child: CircularProgressIndicator()),
      );
    }

    return Scaffold(
      appBar: AppBar(title: const Text('Acompanhamento')),
      body: SingleChildScrollView(
        padding: const EdgeInsets.fromLTRB(20, 8, 20, 28),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            const Text(
              'SUA VIAGEM',
              style: TextStyle(
                fontSize: 11,
                fontWeight: FontWeight.w800,
                letterSpacing: 1.2,
                color: BrandColors.primary,
              ),
            ),
            const SizedBox(height: 8),
            Text(
              request.title,
              style: const TextStyle(
                fontSize: 28,
                fontWeight: FontWeight.w900,
                color: BrandColors.ink,
                letterSpacing: -0.8,
              ),
            ),
            const SizedBox(height: 16),
            SoftCard(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    children: [
                      const Icon(
                        Icons.route_rounded,
                        color: BrandColors.secondary,
                      ),
                      const SizedBox(width: 10),
                      Text(
                        _statusLabel(request.status),
                        style: const TextStyle(
                          fontSize: 18,
                          fontWeight: FontWeight.w800,
                          color: BrandColors.ink,
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 18),
                  _addressRow(
                    Icons.radio_button_checked,
                    'Origem',
                    request.originAddress,
                    BrandColors.primary,
                  ),
                  const Padding(
                    padding: EdgeInsets.only(left: 11),
                    child: SizedBox(
                      height: 20,
                      child: VerticalDivider(color: BrandColors.surfaceHigh),
                    ),
                  ),
                  _addressRow(
                    Icons.location_on,
                    'Destino',
                    request.destAddress,
                    BrandColors.secondary,
                  ),
                  if (request.assignedDriver != null) ...[
                    const SizedBox(height: 18),
                    if (request.assignedDriver!.lat != null &&
                        request.assignedDriver!.lng != null)
                      _driverMap(request, request.assignedDriver!),
                    const SizedBox(height: 14),
                    _driverCard(request.assignedDriver!),
                  ],
                  if (request.suggestedPrice != null) ...[
                    const SizedBox(height: 16),
                    Text(
                      'Preço sugerido',
                      style: TextStyle(
                        fontSize: 11,
                        fontWeight: FontWeight.w800,
                        letterSpacing: 1,
                        color: BrandColors.muted,
                      ),
                    ),
                    Text(
                      'R\$ ${request.suggestedPrice!.toStringAsFixed(2)}',
                      style: const TextStyle(
                        fontSize: 24,
                        fontWeight: FontWeight.w900,
                        color: BrandColors.primary,
                      ),
                    ),
                  ],
                  if (request.status == 'ARRIVED') ...[
                    const SizedBox(height: 16),
                    _pickupPreview(request),
                    const SizedBox(height: 12),
                    _waitingPanel(request),
                  ],
                ],
              ),
            ),
            const SizedBox(height: 24),
            if (request.status != 'COMPLETED' && request.status != 'CANCELLED')
              OutlinedButton.icon(
                onPressed: _showCancelDialog,
                icon: const Icon(Icons.cancel_rounded),
                label: const Text('Cancelar viagem'),
                style: OutlinedButton.styleFrom(
                  foregroundColor: const Color(0xFF9B1C1C),
                  minimumSize: const Size.fromHeight(54),
                  side: const BorderSide(color: Color(0xFF9B1C1C), width: 1.5),
                  shape: RoundedRectangleBorder(
                    borderRadius: BorderRadius.circular(18),
                  ),
                ),
              ),
            if (request.status == 'COMPLETED')
              FilledButton.icon(
                onPressed: () => context.push('/client/rating/${request.id}'),
                icon: const Icon(Icons.star_rounded),
                style: FilledButton.styleFrom(
                  backgroundColor: BrandColors.primary,
                  foregroundColor: Colors.white,
                  minimumSize: const Size.fromHeight(54),
                  shape: RoundedRectangleBorder(
                    borderRadius: BorderRadius.circular(18),
                  ),
                ),
                label: const Text('Avaliar serviço'),
              ),
          ],
        ),
      ),
    );
  }

  Widget _waitingPanel(ServiceRequest request) {
    final remaining = request.waitingFreeUntil == null
        ? Duration.zero
        : request.waitingFreeUntil!.difference(DateTime.now());
    final freeSeconds = remaining.inSeconds.clamp(0, 120);
    final fee = request.waitingFee;
    return Container(
      width: double.infinity,
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(
        color: fee > 0 ? const Color(0xFFFFF4E5) : const Color(0xFFEAF7F0),
        borderRadius: BorderRadius.circular(14),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            fee > 0 ? 'Motorista aguardando com cobrança' : 'Motorista aguardando',
            style: const TextStyle(fontWeight: FontWeight.w800),
          ),
          const SizedBox(height: 6),
          Text(
            freeSeconds > 0
                ? 'Tempo gratuito restante: ${freeSeconds ~/ 60}:${(freeSeconds % 60).toString().padLeft(2, '0')}'
                : 'A espera já começou a ser cobrada.',
          ),
          if (fee > 0)
            Text('Valor da espera: R\$ ${fee.toStringAsFixed(2).replaceAll('.', ',')}'),
        ],
      ),
    );
  }

  Widget _pickupPreview(ServiceRequest request) {
    final token = context.read<AuthProvider>().token;
    final uri = '${ApiConfig.baseUrl}/geo/streetview/photo?lat=${request.originLat}&lng=${request.originLng}&width=640&height=320';
    return ClipRRect(
      borderRadius: BorderRadius.circular(14),
      child: AspectRatio(
        aspectRatio: 2,
        child: Image.network(
          uri,
          fit: BoxFit.cover,
          headers: token == null ? null : {'Authorization': 'Bearer $token'},
          errorBuilder: (_, __, ___) => Container(
            color: const Color(0xFFE8EDF5),
            alignment: Alignment.center,
            child: const Text('Foto do local indisponível; veja o mapa.'),
          ),
        ),
      ),
    );
  }

  String _statusLabel(String status) => switch (status) {
    'PENDING' => 'Notificando motoristas',
    'OFFERED' => 'Aguardando resposta',
    'ACCEPTED' => 'Motorista a caminho',
    'IN_PROGRESS' => 'Em andamento',
    'COMPLETED' => 'Serviço concluído',
    _ => status,
  };

  Widget _driverCard(AssignedDriver driver) {
    final isMoto = driver.vehicleType == 'moto';
    final color = isMoto ? const Color(0xFF15945B) : const Color(0xFFE97917);
    final vehicleLabel = isMoto ? 'Moto' : 'Carro';
    final vehicleDescription = [
      driver.vehicleColor,
      driver.vehicleModel,
    ].whereType<String>().where((value) => value.isNotEmpty).join(' • ');

    return Container(
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(
        color: const Color(0xFFF7F9FD),
        borderRadius: BorderRadius.circular(18),
        border: Border.all(color: const Color(0xFFDCE5F4)),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              CircleAvatar(
                radius: 24,
                backgroundColor: color.withValues(alpha: .14),
                child: Icon(
                  isMoto
                      ? Icons.two_wheeler_rounded
                      : Icons.directions_car_filled_rounded,
                  color: color,
                  size: 25,
                ),
              ),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      driver.name,
                      style: const TextStyle(
                        fontSize: 16,
                        fontWeight: FontWeight.w900,
                      ),
                    ),
                    Text(
                      '$vehicleLabel${vehicleDescription.isEmpty ? '' : ' • $vehicleDescription'}',
                      style: const TextStyle(
                        fontSize: 13,
                        color: BrandColors.muted,
                      ),
                    ),
                  ],
                ),
              ),
              const Icon(Icons.verified_rounded, color: Color(0xFF15945B)),
            ],
          ),
          if (driver.vehiclePlate != null) ...[
            const SizedBox(height: 13),
            Row(
              children: [
                const Icon(
                  Icons.confirmation_number_outlined,
                  size: 19,
                  color: BrandColors.muted,
                ),
                const SizedBox(width: 8),
                const Text(
                  'Placa',
                  style: TextStyle(fontSize: 12, color: BrandColors.muted),
                ),
                const Spacer(),
                Text(
                  driver.vehiclePlate!,
                  style: const TextStyle(
                    fontSize: 14,
                    fontWeight: FontWeight.w900,
                    letterSpacing: 1.2,
                  ),
                ),
              ],
            ),
          ],
        ],
      ),
    );
  }

  Widget _driverMap(ServiceRequest request, AssignedDriver driver) {
    final point = LatLng(driver.lat!, driver.lng!);
    return ClipRRect(
      borderRadius: BorderRadius.circular(18),
      child: SizedBox(
        height: 220,
        child: OsmMap(
          controller: MapController(),
          initialCenter: point,
          initialZoom: 15,
          routePoints: _driverRoute,
          routeColor: BrandColors.primary,
          markers: [
            osmPin(
              point: LatLng(request.originLat, request.originLng),
              icon: Icons.person_pin_circle_rounded,
              color: BrandColors.secondary,
            ),
          ],
          vehicleMarkers: [
            MapboxVehicleMarker(
              id: 'assigned-driver',
              position: point,
              assetPath: driver.vehicleType == 'moto'
                  ? 'assets/map_markers/motorcycle.png'
                  : 'assets/map_markers/car.png',
              title: driver.name,
            ),
          ],
        ),
      ),
    );
  }

  Widget _addressRow(
    IconData icon,
    String label,
    String? address,
    Color color,
  ) {
    return Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Icon(icon, size: 22, color: color),
        const SizedBox(width: 12),
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                label,
                style: const TextStyle(
                  fontSize: 11,
                  fontWeight: FontWeight.w800,
                  letterSpacing: 1,
                  color: BrandColors.muted,
                ),
              ),
              const SizedBox(height: 3),
              Text(
                address ?? 'Não informado',
                style: const TextStyle(
                  fontSize: 15,
                  fontWeight: FontWeight.w700,
                  color: BrandColors.ink,
                ),
              ),
            ],
          ),
        ),
      ],
    );
  }
}
