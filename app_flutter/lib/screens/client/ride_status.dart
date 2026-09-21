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
        ScaffoldMessenger.of(
          context,
        ).showSnackBar(SnackBar(content: Text('Status: ${data['status']}')));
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
    } catch (_) {
      // The WebSocket remains available if a temporary poll fails.
    }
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

  @override
  Widget build(BuildContext context) {
    final service = context.watch<ServiceProvider>();
    final request =
        service.currentRequest ??
        service.requests.firstWhere(
          (r) => r.id == widget.serviceId,
          orElse: () => throw Exception(),
        );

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
                ],
              ),
            ),
            const SizedBox(height: 24),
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
