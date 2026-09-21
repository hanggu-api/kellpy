import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter_map/flutter_map.dart';
import 'package:go_router/go_router.dart';
import 'package:latlong2/latlong.dart';
import 'package:provider/provider.dart';

import '../../providers/auth_provider.dart';
import '../../providers/location_provider.dart';
import '../../providers/service_provider.dart';
import '../../models/service_model.dart';
import '../../services/maps_service.dart';
import '../../services/fare_calculator.dart';
import '../../theme/brand_theme.dart';
import '../../widgets/address_autocomplete_field.dart';
import '../../widgets/osm_map.dart';
import '../../widgets/verification_status_bar.dart';
import '../../widgets/ride_category_selector.dart';
import '../../widgets/pix_payment_dialog.dart';


class ClientHomeScreen extends StatefulWidget {
  const ClientHomeScreen({super.key});

  @override
  State<ClientHomeScreen> createState() => _ClientHomeScreenState();
}

class _ClientHomeScreenState extends State<ClientHomeScreen> {
  final _titleCtrl = TextEditingController(text: 'Corrida VeloDireto');

  /// Fica vazia até o cliente escolher Carro ou Moto nos cards.
  final _categoryCtrl = TextEditingController();
  final _originCtrl = TextEditingController();
  final _destCtrl = TextEditingController();
  final _priceCtrl = TextEditingController();
  final _originLatCtrl = TextEditingController();
  final _originLngCtrl = TextEditingController();
  final _destLatCtrl = TextEditingController();
  final _destLngCtrl = TextEditingController();
  late final MapsService _maps;
  final LocationProvider _location = LocationProvider();

  PlaceLocation? _origin;
  PlaceLocation? _destination;
  List<MapPoint> _route = [];
  bool _routeLoading = false;
  bool _locationReady = false;
  bool _locationLoading = false;
  LatLng? _currentLatLng;
  final MapController _mapController = MapController();
  FareEstimate? _fareEstimate;

  /// Categoria escolhida nos cards (0 = carro, 1 = moto). Começa nula para que
  /// nenhum card venha selecionado e o botão só libere depois da escolha.
  int? _selectedRide;
  bool _destinationSearchOpen = false;
  bool _pickingDestinationOnMap = false;
  int _routeAnimationSeq = 0;
  Timer? _nearbyDriversTimer;
  Timer? _trackingTimer;
  String? _trackingRequestId;
  List<NearbyDriver> _nearbyDrivers = [];
  bool _nearbyAuthFailed = false;
  int _clientNavIndex = 0;

  @override
  void initState() {
    super.initState();
    _maps = MapsService(
      tokenProvider: () => context.read<AuthProvider>().token,
    );
    _nearbyDriversTimer = Timer.periodic(
      const Duration(seconds: 5),
      (_) => _refreshNearbyDrivers(),
    );
    WidgetsBinding.instance.addPostFrameCallback((_) {
      _useCurrentLocation();
      context.read<ServiceProvider>().loadServices().then((_) {
        if (!mounted) return;
        final active = context.read<ServiceProvider>().requests.where(
          (request) => ['PENDING', 'OFFERED', 'ACCEPTED', 'ARRIVED', 'IN_PROGRESS'].contains(request.status),
        ).firstOrNull;
        if (active != null) _startTracking(active.id);
      }).catchError((_) {
        // A tela continua utilizável se a rede estiver indisponível ao abrir.
      });
    });
  }

  @override
  void dispose() {
    for (final controller in [
      _titleCtrl,
      _categoryCtrl,
      _originCtrl,
      _destCtrl,
      _priceCtrl,
      _originLatCtrl,
      _originLngCtrl,
      _destLatCtrl,
      _destLngCtrl,
    ]) {
      controller.dispose();
    }
    _maps.dispose();
    _nearbyDriversTimer?.cancel();
    _trackingTimer?.cancel();
    super.dispose();
  }

  Future<void> _onOriginSelected(PlaceLocation loc) async {
    setState(() => _origin = loc);
    await _updateRoute();
  }

  Future<void> _onDestinationSelected(PlaceLocation loc) async {
    setState(() {
      _destination = loc;
      _destinationSearchOpen = false;
    });
    await _updateRoute();
  }

  void _cancelRideSelection() {
    FocusManager.instance.primaryFocus?.unfocus();
    setState(() {
      _routeAnimationSeq++;
      _destination = null;
      _destCtrl.clear();
      _destLatCtrl.clear();
      _destLngCtrl.clear();
      _priceCtrl.clear();
      _route = [];
      _routeLoading = false;
      _fareEstimate = null;
      _selectedRide = null;
      _categoryCtrl.text = '';
      _destinationSearchOpen = false;
      _pickingDestinationOnMap = false;
    });
    final origin = _origin;
    if (origin != null) {
      _moveCamera(LatLng(origin.lat, origin.lng), 15);
    }
  }

  void _startMapDestinationPicker() {
    FocusManager.instance.primaryFocus?.unfocus();
    setState(() {
      _destinationSearchOpen = false;
      _pickingDestinationOnMap = true;
    });
  }

  Future<void> _selectDestinationOnMap(LatLng point) async {
    setState(() => _pickingDestinationOnMap = false);
    final address = await _maps.reverseGeocode(point.latitude, point.longitude);
    if (!mounted) return;
    _destCtrl.text = address ?? 'Destino selecionado no mapa';
    await _onDestinationSelected(
      PlaceLocation(
        lat: point.latitude,
        lng: point.longitude,
        formattedAddress: address,
      ),
    );
  }

  Future<void> _updateRoute() async {
    final origin = _origin;
    final destination = _destination;
    if (origin == null || destination == null) return;
    var points = <MapPoint>[];
    if (_maps.isConfigured) {
      setState(() => _routeLoading = true);
      points = await _maps.getRoute(
        originLat: origin.lat,
        originLng: origin.lng,
        destLat: destination.lat,
        destLng: destination.lng,
      );
    }
    if (!mounted || _origin != origin || _destination != destination) return;
    setState(() {
      _route = points;
      _routeLoading = false;
      _fareEstimate = FareCalculator.calculate(
        origin: origin,
        destination: destination,
        category: _categoryCtrl.text,
        route: points,
      );
    });
    _fitRouteOnMap();
    await _animateRouteCamera();
  }

  double _routeZoom(double span) => span > 0.2
      ? 11.0
      : span > 0.08
      ? 12.5
      : span > 0.03
      ? 14.0
      : 15.0;

  List<LatLng> _routeCameraPoints() => [
    if (_origin != null) LatLng(_origin!.lat, _origin!.lng),
    if (_destination != null) LatLng(_destination!.lat, _destination!.lng),
    ..._route.map((point) => LatLng(point.lat, point.lng)),
  ];

  ({LatLng center, double zoom}) _routeOverview() {
    final points = _routeCameraPoints();
    var minLat = points.first.latitude;
    var maxLat = points.first.latitude;
    var minLng = points.first.longitude;
    var maxLng = points.first.longitude;
    for (final point in points.skip(1)) {
      minLat = math.min(minLat, point.latitude);
      maxLat = math.max(maxLat, point.latitude);
      minLng = math.min(minLng, point.longitude);
      maxLng = math.max(maxLng, point.longitude);
    }
    final span = math.max(maxLat - minLat, maxLng - minLng);
    return (
      center: LatLng((minLat + maxLat) / 2, (minLng + maxLng) / 2),
      zoom: _routeZoom(span),
    );
  }

  void _moveCamera(LatLng center, double zoom) {
    try {
      _mapController.move(center, zoom);
    } catch (_) {
      // O mapa ainda pode estar montando no primeiro frame.
    }
  }

  Future<void> _animateRouteCamera() async {
    final origin = _origin;
    final destination = _destination;
    if (origin == null || destination == null) return;
    final points = _routeCameraPoints();
    if (points.length < 2) return;
    final sequence = ++_routeAnimationSeq;
    final overview = _routeOverview();

    Future<bool> move(LatLng center, double zoom, Duration duration) async {
      if (!mounted || sequence != _routeAnimationSeq) return false;
      _moveCamera(center, zoom);
      await Future<void>.delayed(duration);
      return mounted && sequence == _routeAnimationSeq;
    }

    // Apresenta primeiro o trajeto completo para o passageiro se orientar.
    if (!await move(
      overview.center,
      math.max(overview.zoom - 1.0, 10.5),
      const Duration(milliseconds: 700),
    )) {
      return;
    }
    await Future<void>.delayed(const Duration(milliseconds: 500));

    // Aproxima na origem e depois acompanha o olhar ate o destino.
    if (!await move(
      LatLng(origin.lat, origin.lng),
      17.0,
      const Duration(milliseconds: 900),
    )) {
      return;
    }
    await Future<void>.delayed(const Duration(milliseconds: 400));
    if (!await move(
      LatLng(destination.lat, destination.lng),
      15.5,
      const Duration(milliseconds: 2600),
    )) {
      return;
    }
    await Future<void>.delayed(const Duration(milliseconds: 400));

    // Termina com os dois marcadores visiveis, pronto para confirmar a viagem.
    await move(
      overview.center,
      overview.zoom,
      const Duration(milliseconds: 1000),
    );
  }

  void _fitRouteOnMap() {
    final points = _routeCameraPoints();
    if (points.length < 2) return;
    var minLat = points.first.latitude;
    var maxLat = points.first.latitude;
    var minLng = points.first.longitude;
    var maxLng = points.first.longitude;
    for (final point in points.skip(1)) {
      minLat = math.min(minLat, point.latitude);
      maxLat = math.max(maxLat, point.latitude);
      minLng = math.min(minLng, point.longitude);
      maxLng = math.max(maxLng, point.longitude);
    }
    final span = math.max(maxLat - minLat, maxLng - minLng);
    final zoom = _routeZoom(span);
    _moveCamera(LatLng((minLat + maxLat) / 2, (minLng + maxLng) / 2), zoom);
  }

  Future<void> _useCurrentLocation() async {
    if (_locationLoading) return;
    setState(() => _locationLoading = true);
    try {
      final position = await _location.getCurrentPosition();
      if (!mounted) return;
      _originCtrl.text = 'Minha localização atual';
      final location = PlaceLocation(
        lat: position.latitude,
        lng: position.longitude,
        formattedAddress: null,
      );
      setState(() {
        _locationReady = true;
        _locationLoading = false;
        _currentLatLng = LatLng(position.latitude, position.longitude);
      });
      await _refreshNearbyDrivers();
      await _onOriginSelected(location);
      _moveCamera(LatLng(position.latitude, position.longitude), 15);
      final address = await _maps.reverseGeocode(
        position.latitude,
        position.longitude,
      );
      if (!mounted || address == null || address.isEmpty) return;
      _originCtrl.text = address;
      setState(() {
        _origin = PlaceLocation(
          lat: position.latitude,
          lng: position.longitude,
          formattedAddress: address,
        );
      });
    } catch (error) {
      if (!mounted) return;
      setState(() {
        _locationLoading = false;
      });
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text('Não foi possível obter sua localização: $error'),
        ),
      );
    }
  }

  Future<void> _refreshNearbyDrivers() async {
    final current = _currentLatLng;
    if (current == null) return;
    if (_nearbyAuthFailed) return;
    try {
      final drivers = await _maps.getNearbyDrivers(
        lat: current.latitude,
        lng: current.longitude,
      );
      if (mounted) setState(() => _nearbyDrivers = drivers);
    } on NearbyDriversAuthError {
      // Token inválido/expirado: para o polling de 5s e pede login novo,
      // em vez de martelar o backend com 401.
      _nearbyDriversTimer?.cancel();
      if (!mounted) return;
      setState(() => _nearbyAuthFailed = true);
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text('Sessão expirada. Faça login novamente.'),
        ),
      );
    }
  }

  @override
  Widget build(BuildContext context) {
    final service = context.watch<ServiceProvider>();
    ServiceRequest? trackingRequest;
    if (_trackingRequestId != null) {
      trackingRequest = service.currentRequest?.id == _trackingRequestId
          ? service.currentRequest
          : _findRequest(service.requests, _trackingRequestId!);
    }
    final tracking = _trackingRequestId != null;
    return Scaffold(
      backgroundColor: BrandColors.background,
      body: SafeArea(
        bottom: false,
        child: SingleChildScrollView(
          padding: const EdgeInsets.only(bottom: 112),
          child: Column(
            children: [
              if (!_destinationSearchOpen || tracking) ...[
                Padding(
                  padding: const EdgeInsets.fromLTRB(14, 8, 14, 0),
                  child: const VerificationStatusBar(),
                ),
                const SizedBox(height: 4),
              ],
              if (!_destinationSearchOpen || tracking) _buildMap(),
              if (_destinationSearchOpen && !tracking)
                _buildDestinationSearch()
              else if (!tracking)
                Container(
                  decoration: const BoxDecoration(
                    color: BrandColors.surface,
                    borderRadius: BorderRadius.vertical(
                      top: Radius.circular(28),
                    ),
                  ),
                  padding: const EdgeInsets.fromLTRB(20, 0, 20, 16),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      _buildRouteSummary(),
                      const SizedBox(height: 16),
                      _buildExploreSection(),
                      if (_destination != null) ...[
                        const SizedBox(height: 22),
                        _buildRideOptions(),
                        const SizedBox(height: 16),
                        _buildPixCard(),
                      ],
                      if (_destination != null) ...[
                        if (service.error != null) ...[
                          const SizedBox(height: 14),
                          Text(
                            service.error!,
                            style: const TextStyle(color: Color(0xFF9B1C1C)),
                          ),
                        ],
                        const SizedBox(height: 18),
                        service.loading
                            ? const Center(child: CircularProgressIndicator())
                            : ElevatedButton.icon(
                                // Só libera depois que o cliente escolhe
                                // Carro ou Moto nos cards acima.
                                onPressed: _selectedRide == null
                                    ? null
                                    : () => _submit(service),
                                icon: const Icon(Icons.arrow_forward_rounded),
                                label: const Text('Procurar motorista'),
                                style: ElevatedButton.styleFrom(
                                  backgroundColor: BrandColors.primary,
                                  foregroundColor: Colors.white,
                                  disabledBackgroundColor: const Color(
                                    0xFFD8E2F4,
                                  ),
                                  disabledForegroundColor: BrandColors.muted,
                                  minimumSize: const Size.fromHeight(56),
                                  shape: RoundedRectangleBorder(
                                    borderRadius: BorderRadius.circular(18),
                                  ),
                                ),
                              ),
                        if (_selectedRide != null) ...[
                          const SizedBox(height: 12),
                          TextButton.icon(
                            onPressed: service.loading
                                ? null
                                : _cancelRideSelection,
                            icon: const Icon(Icons.close_rounded),
                            label: const Text('Cancelar corrida'),
                            style: TextButton.styleFrom(
                              foregroundColor: const Color(0xFF9B1C1C),
                              minimumSize: const Size.fromHeight(48),
                            ),
                          ),
                        ],
                      ],
                    ],
                  ),
                )
              else
                _buildTrackingPanel(trackingRequest),
            ],
          ),
        ),
      ),
      bottomNavigationBar: _buildClientFooter(),
    );
  }

  Widget _buildClientFooter() => SafeArea(
    minimum: const EdgeInsets.fromLTRB(18, 0, 18, 14),
    child: Container(
      height: 68,
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(24),
        boxShadow: const [
          BoxShadow(
            color: Color(0x24000000),
            blurRadius: 18,
            offset: Offset(0, 6),
          ),
        ],
      ),
      child: Row(
        children: [
          _footerItem(Icons.home_rounded, 'Home', 0),
          _footerItem(Icons.person_rounded, 'Perfil', 1),
          _footerItem(Icons.support_agent_rounded, 'Suporte', 2),
        ],
      ),
    ),
  );

  Widget _footerItem(IconData icon, String label, int index) => Expanded(
    child: InkWell(
      onTap: () {
        setState(() => _clientNavIndex = index);
        if (index == 1) {
          context.push('/client/profile').then((_) {
            if (mounted) setState(() => _clientNavIndex = 0);
          });
        } else if (index == 2) {
          _showClientSupport();
        }
      },
      borderRadius: BorderRadius.circular(24),
      child: Column(
        mainAxisAlignment: MainAxisAlignment.center,
        children: [
          Icon(
            icon,
            size: 23,
            color: _clientNavIndex == index
                ? BrandColors.primary
                : BrandColors.muted,
          ),
          const SizedBox(height: 3),
          Text(
            label,
            style: TextStyle(
              fontSize: 11,
              fontWeight: FontWeight.w800,
              color: _clientNavIndex == index
                  ? BrandColors.primary
                  : BrandColors.muted,
            ),
          ),
        ],
      ),
    ),
  );

  void _showClientSupport() {
    showModalBottomSheet<void>(
      context: context,
      showDragHandle: true,
      builder: (context) => const SafeArea(
        child: Padding(padding: EdgeInsets.all(24), child: Text('Suporte')),
      ),
    );
  }

  Widget _buildMap() {
    final trackedDriver =
        context.read<ServiceProvider>().currentRequest?.id == _trackingRequestId
        ? context.read<ServiceProvider>().currentRequest?.assignedDriver
        : null;
    final markers = <Marker>[
      if (_origin != null)
        osmPin(
          point: LatLng(_origin!.lat, _origin!.lng),
          icon: Icons.trip_origin_rounded,
          color: BrandColors.primary,
        ),
      if (_destination != null)
        osmPin(
          point: LatLng(_destination!.lat, _destination!.lng),
          icon: Icons.place_rounded,
          color: Colors.red,
        ),
    ];
    final routePoints = _route
        .map((point) => LatLng(point.lat, point.lng))
        .toList();
    final vehicleMarkers = <MapboxVehicleMarker>[
      // Ícones de motoristas próximos somem ao traçar a rota (destino
      // escolhido) para não poluir a visualização do trajeto.
      if (_trackingRequestId == null && _destination == null)
        ..._nearbyDrivers.map(
          (driver) => MapboxVehicleMarker(
            id: 'driver-${driver.id}',
            position: LatLng(driver.lat, driver.lng),
            assetPath: driver.vehicle == 'moto'
                ? 'assets/map_markers/motorcycle.png'
                : 'assets/map_markers/car.png',
            title: driver.name,
          ),
        ),
      if (trackedDriver?.lat != null && trackedDriver?.lng != null)
        MapboxVehicleMarker(
          id: 'assigned-driver',
          position: LatLng(trackedDriver!.lat!, trackedDriver.lng!),
          assetPath: trackedDriver.vehicleType == 'moto'
              ? 'assets/map_markers/motorcycle.png'
              : 'assets/map_markers/car.png',
          title: trackedDriver.name,
        ),
    ];

    return SizedBox(
      // A Home abre com o painel de busca 200 px mais acima,
      // deixando os atalhos visíveis sem cobrir o rodapé.
      height: 580,
      child: ClipRRect(
        borderRadius: const BorderRadius.vertical(bottom: Radius.circular(28)),
        child: Stack(
          children: [
            Positioned.fill(
              child: OsmMap(
                controller: _mapController,
                initialCenter:
                    _currentLatLng ?? const LatLng(-5.5058, -47.4537),
                initialZoom: 15,
                markers: markers,
                vehicleMarkers: vehicleMarkers,
                routePoints: routePoints,
                routeColor: BrandColors.secondary,
                onTap: _pickingDestinationOnMap
                    ? _selectDestinationOnMap
                    : null,
                myLocationEnabled: _locationReady,
                myLocation: _currentLatLng,
              ),
            ),
            Positioned(
              top: 68,
              left: 18,
              child: Container(
                padding: const EdgeInsets.symmetric(
                  horizontal: 16,
                  vertical: 12,
                ),
                decoration: BoxDecoration(
                  color: Colors.white.withValues(alpha: .94),
                  borderRadius: BorderRadius.circular(18),
                ),
              ),
            ),
            Positioned(
              right: 16,
              bottom: 16,
              child: FloatingActionButton.small(
                heroTag: 'recenter',
                onPressed: _locationLoading ? null : _useCurrentLocation,
                backgroundColor: Colors.white,
                foregroundColor: BrandColors.primary,
                child: _locationLoading
                    ? const SizedBox(
                        width: 18,
                        height: 18,
                        child: CircularProgressIndicator(strokeWidth: 2),
                      )
                    : const Icon(Icons.my_location_rounded),
              ),
            ),
            if (_pickingDestinationOnMap)
              Positioned(
                top: 18,
                left: 18,
                right: 18,
                child: Material(
                  color: Colors.white,
                  borderRadius: BorderRadius.circular(16),
                  elevation: 3,
                  child: const Padding(
                    padding: EdgeInsets.symmetric(horizontal: 16, vertical: 13),
                    child: Text(
                      'Toque no mapa para escolher o destino',
                      textAlign: TextAlign.center,
                      style: TextStyle(fontWeight: FontWeight.w800),
                    ),
                  ),
                ),
              ),
            if (_routeLoading) const Center(child: CircularProgressIndicator()),
          ],
        ),
      ),
    );
  }

  Widget _buildRouteSummary() {
    if (_destinationSearchOpen) return _buildDestinationSearch();
    if (_destination != null) return _buildTripSummary();
    return _buildDestinationHome();
  }

  Widget _buildExploreSection() => Container(
    padding: const EdgeInsets.symmetric(vertical: 4),
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        const Text(
          'Explore',
          style: TextStyle(
            fontSize: 16,
            fontWeight: FontWeight.w900,
            color: BrandColors.ink,
            letterSpacing: -.5,
          ),
        ),
        const SizedBox(height: 10),
        SizedBox(
          height: 90,
          child: ListView(
            scrollDirection: Axis.horizontal,
            physics: const BouncingScrollPhysics(),
            padding: const EdgeInsets.only(right: 14),
            children: [
              _exploreCard(
                icon: Icons.restaurant_rounded,
                iconColor: const Color(0xFFE65100),
                label: 'Comer',
                sublabel: 'Restaurantes & lanchonetes',
                route: '/client/food',
              ),
              _exploreCard(
                icon: Icons.local_pharmacy_rounded,
                iconColor: BrandColors.primary,
                label: 'Farmácias',
                sublabel: 'Remédios & saúde',
                route: '/client/pharmacies',
              ),
              _exploreCard(
                icon: Icons.shopping_bag_rounded,
                iconColor: const Color(0xFF1565C0),
                label: 'Compras',
                sublabel: 'Supermercados & mais',
                route: '/client/food',
              ),
            ],
          ),
        ),
      ],
    ),
  );

  Widget _exploreCard({
    required IconData icon,
    required Color iconColor,
    required String label,
    required String sublabel,
    required String route,
  }) => GestureDetector(
    onTap: () => context.push(route),
    child: Container(
      width: 180,
      margin: const EdgeInsets.only(right: 10),
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(18),
        border: Border.all(color: const Color(0xFFE8ECF4)),
        boxShadow: const [
          BoxShadow(
            color: Color(0x0A000000),
            blurRadius: 8,
            offset: Offset(0, 3),
          ),
        ],
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        mainAxisAlignment: MainAxisAlignment.center,
        children: [
          CircleAvatar(
            radius: 18,
            backgroundColor: iconColor.withValues(alpha: .12),
            child: Icon(icon, color: iconColor, size: 22),
          ),
          const SizedBox(height: 10),
          Text(
            label,
            style: const TextStyle(
              fontSize: 14,
              fontWeight: FontWeight.w800,
              color: BrandColors.ink,
            ),
          ),
          const SizedBox(height: 2),
          Text(
            sublabel,
            style: const TextStyle(
              fontSize: 10,
              color: BrandColors.muted,
            ),
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
          ),
        ],
      ),
    ),
  );

  Widget _buildDestinationHome() => Column(
    crossAxisAlignment: CrossAxisAlignment.start,
    children: [
      const Text(
        'O que você precisa?',
        style: TextStyle(
          fontSize: 20,
          fontWeight: FontWeight.w900,
          color: BrandColors.ink,
          letterSpacing: -.7,
        ),
      ),

      const SizedBox(height: 12),
      _destinationField(),
      const SizedBox(height: 12),
      Row(
        children: [
          const SizedBox(width: 8),
                  _homeShortcut(Icons.shopping_bag_rounded, 'Compras', 'compras', route: '/client/food'),
                  const SizedBox(width: 8),
                  _homeShortcut(Icons.restaurant_rounded, 'Comer', 'restaurante', route: '/client/food'),
                  const SizedBox(width: 8),
                  _homeShortcut(Icons.medication_rounded, 'Farmácias', 'farmácia', route: '/client/pharmacies'),
        ],
      ),
    ],
  );

  /// Mesmo comportamento do grid "Encontre um lugar perto de você":
  /// preenche o campo de destino com o termo e abre a tela de busca.
  Widget _homeShortcut(IconData icon, String label, String query, {String? route}) => Expanded(
    child: InkWell(
      onTap: () {
        if (route != null) {
          context.push(route);
          return;
        }
        _destCtrl.text = query;
        setState(() => _destinationSearchOpen = true);
      },
      borderRadius: BorderRadius.circular(14),
      child: Container(
        height: 40,
        decoration: BoxDecoration(
          color: BrandColors.surfaceHigh,
          borderRadius: BorderRadius.circular(14),
        ),
        child: Row(
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            Icon(icon, size: 15, color: BrandColors.primary),
            const SizedBox(width: 4),
            Flexible(
              child: Text(
                label,
                overflow: TextOverflow.ellipsis,
                style: const TextStyle(
                  fontSize: 11,
                  fontWeight: FontWeight.w800,
                ),
              ),
            ),
          ],
        ),
      ),
    ),
  );

  Widget _destinationField({bool autofocus = false}) =>
      AddressAutocompleteField(
        label: 'Destino',
        hint: 'Digite rua, número ou local',
        controller: _destCtrl,
        autofocus: autofocus,
        tokenProvider: () => context.read<AuthProvider>().token,
        biasLat: _currentLatLng?.latitude,
        biasLng: _currentLatLng?.longitude,
        onTap: () => setState(() => _destinationSearchOpen = true),
        onChanged: (_) {
          if (mounted) setState(() {});
        },
        onLocateOnMap: _startMapDestinationPicker,
        onPlaceSelected: _onDestinationSelected,
      );

  Widget _buildDestinationSearch() => Container(
    color: BrandColors.surface,
    constraints: const BoxConstraints(minHeight: 620),
    padding: const EdgeInsets.fromLTRB(20, 28, 20, 32),
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Row(
          children: [
            IconButton(
              onPressed: () => setState(() => _destinationSearchOpen = false),
              icon: const Icon(Icons.arrow_back_rounded),
            ),
            const Expanded(
              child: Text(
                'Escolha o destino',
                style: TextStyle(
                  fontSize: 22,
                  fontWeight: FontWeight.w900,
                  color: BrandColors.ink,
                ),
              ),
            ),
          ],
        ),
        const SizedBox(height: 12),
        _destinationField(autofocus: true),
        if (_destCtrl.text.trim().length < 3) ...[
          const SizedBox(height: 22),
          const Text(
            'Encontre um lugar perto de você',
            style: TextStyle(
              fontWeight: FontWeight.w800,
              color: BrandColors.ink,
            ),
          ),
          const SizedBox(height: 12),
          Wrap(
            spacing: 10,
            runSpacing: 10,
            children: [
              _placeShortcut(
                Icons.local_pharmacy_rounded,
                'Farmácias',
                'farmácia',
              ),
              _placeShortcut(
                Icons.local_hospital_rounded,
                'Hospitais',
                'hospital',
              ),
              _placeShortcut(
                Icons.local_grocery_store_rounded,
                'Mercados',
                'supermercado',
              ),
              _placeShortcut(
                Icons.restaurant_rounded,
                'Restaurantes',
                'restaurante',
              ),
              _placeShortcut(Icons.storefront_rounded, 'Comércios', 'comércio'),
              _placeShortcut(
                Icons.local_gas_station_rounded,
                'Postos',
                'posto',
              ),
            ],
          ),
        ],
      ],
    ),
  );

  Widget _placeShortcut(IconData icon, String label, String searchTerm) =>
      InkWell(
        borderRadius: BorderRadius.circular(16),
        onTap: () {
          _destCtrl.text = searchTerm;
          setState(() => _destinationSearchOpen = true);
        },
        child: Container(
          width: 104,
          padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 12),
          decoration: BoxDecoration(
            color: Colors.white,
            borderRadius: BorderRadius.circular(16),
            border: Border.all(color: const Color(0xFFD8E2F4)),
          ),
          child: Column(
            children: [
              Icon(icon, size: 23, color: BrandColors.primary),
              const SizedBox(height: 6),
              Text(
                label,
                textAlign: TextAlign.center,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: const TextStyle(
                  fontSize: 11,
                  fontWeight: FontWeight.w700,
                ),
              ),
            ],
          ),
        ),
      );

  Widget _buildTripSummary() => Column(
    crossAxisAlignment: CrossAxisAlignment.start,
    children: [
      Row(
        children: [
          const Expanded(
            child: Text(
              'Confirme sua viagem',
              style: TextStyle(
                fontSize: 16,
                fontWeight: FontWeight.w900,
                color: BrandColors.ink,
                letterSpacing: -.7,
              ),
            ),
          ),
          if (_fareEstimate != null) ...[
            _tripMetricInline(
              Icons.route_rounded,
              '${_fareEstimate!.distanceKm.toStringAsFixed(1)} km',
            ),
            const SizedBox(width: 12),
            _tripMetricInline(Icons.schedule_rounded, '${_tripMinutes()} min'),
          ],
        ],
      ),
      const SizedBox(height: 5),
      _routeAddressTile(
        icon: Icons.my_location_rounded,
        label: 'Origem',
        address: _originCtrl.text.isEmpty
            ? 'Obtendo sua localização...'
            : _originCtrl.text,
      ),
      const SizedBox(height: 10),
      _routeAddressTile(
        icon: Icons.location_on_rounded,
        label: 'Destino',
        address: _destCtrl.text,
        onTap: () => setState(() => _destinationSearchOpen = true),
      ),
    ],
  );

  Widget _routeAddressTile({
    required IconData icon,
    required String label,
    required String address,
    VoidCallback? onTap,
  }) => InkWell(
    onTap: onTap,
    borderRadius: BorderRadius.circular(16),
    child: Padding(
      padding: const EdgeInsets.symmetric(vertical: 3),
      child: Row(
        children: [
          Icon(icon, size: 21, color: BrandColors.primary),
          const SizedBox(width: 9),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  label,
                  style: const TextStyle(
                    fontSize: 11,
                    color: BrandColors.muted,
                  ),
                ),
                Text(
                  address,
                  maxLines: 2,
                  overflow: TextOverflow.ellipsis,
                  style: const TextStyle(fontSize: 13),
                ),
              ],
            ),
          ),
        ],
      ),
    ),
  );

  Widget _tripMetricInline(IconData icon, String text) => Row(
    mainAxisSize: MainAxisSize.min,
    children: [
      Icon(icon, size: 15, color: BrandColors.primary),
      const SizedBox(width: 4),
      Text(
        text,
        style: const TextStyle(
          fontSize: 11,
          fontWeight: FontWeight.w800,
          color: BrandColors.ink,
        ),
      ),
    ],
  );

  int _tripMinutes() {
    final km = _fareEstimate?.distanceKm ?? 0;
    final speed = _categoryCtrl.text == 'moto' ? 35 : 28;
    return math.max(1, (km / speed * 60).ceil());
  }

  /// Cards de categoria. Nenhum vem selecionado: o cliente precisa tocar em
  /// Carro ou Moto para habilitar o botão de buscar motorista.
  Widget _buildRideOptions() {
    if (_destination == null) return const SizedBox.shrink();

    final options = [
      ('Carro', 'carro', 'Viagem confortável', Icons.directions_car_rounded),
      ('Moto', 'moto', 'Mais rápido e econômico', Icons.two_wheeler_rounded),
    ];

    Widget optionCard(int index) {
      final option = options[index];
      final selected = _selectedRide == index;
      return GestureDetector(
        onTap: () => _chooseRide(index, option.$2),
        child: Container(
          padding: const EdgeInsets.all(13),
          decoration: BoxDecoration(
            color: selected
                ? BrandColors.surfaceHigh
                : BrandColors.background,
            borderRadius: BorderRadius.circular(18),
            border: Border.all(
              color: selected
                  ? BrandColors.primary
                  : const Color(0xFFD8E2F4),
              width: selected ? 1.6 : 1,
            ),
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                children: [
                  Icon(
                    option.$4,
                    size: 24,
                    color: selected ? BrandColors.primary : BrandColors.ink,
                  ),
                  const SizedBox(width: 8),
                  Text(
                    option.$1,
                    style: TextStyle(
                      fontWeight: FontWeight.w800,
                      color: selected ? BrandColors.primary : BrandColors.ink,
                    ),
                  ),
                ],
              ),
              const Spacer(),
              Text(
                _fareLabel(option.$2),
                style: const TextStyle(
                  fontSize: 12,
                  fontWeight: FontWeight.w700,
                  color: BrandColors.ink,
                ),
              ),
              Text(
                option.$3,
                style: const TextStyle(
                  fontSize: 12,
                  color: BrandColors.muted,
                ),
              ),
            ],
          ),
        ),
      );
    }

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        const Text(
          'Escolha como você quer ir',
          style: TextStyle(
            fontWeight: FontWeight.w800,
            color: BrandColors.ink,
          ),
        ),
        const SizedBox(height: 12),
        SizedBox(
          height: 122,
          child: LayoutBuilder(
            builder: (context, constraints) {
              // Cada card ocupa 45% da largura, lado a lado, com 10% de respiro
              // entre eles (somam 100%: não sobra espaço nem rolagem lateral).
              final cardWidth = constraints.maxWidth * 0.45;
              final gap = constraints.maxWidth * 0.10;
              return Row(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  SizedBox(width: cardWidth, child: optionCard(0)),
                  SizedBox(width: gap),
                  SizedBox(width: cardWidth, child: optionCard(1)),
                ],
              );
            },
          ),
        ),
      ],
    );
  }

  void _chooseRide(int index, String category) {
    setState(() {
      _selectedRide = index;
      _categoryCtrl.text = category;
      if (_origin != null && _destination != null) {
        _fareEstimate = FareCalculator.calculate(
          origin: _origin!,
          destination: _destination!,
          category: category,
          route: _route,
        );
      }
    });
  }

  String _fareLabel(String category) {
    final estimate = _estimateFor(category);
    if (estimate == null) return 'Preço após rota';
    return 'R\$ ${estimate.price.toStringAsFixed(2).replaceAll('.', ',')}';
  }

  FareEstimate? _estimateFor(String category) {
    final origin = _origin;
    final destination = _destination;
    if (origin == null || destination == null) return null;
    return FareCalculator.calculate(
      origin: origin,
      destination: destination,
      category: category,
      route: _route,
    );
  }

  Widget _buildPixCard() => Container(
    padding: const EdgeInsets.all(16),
    decoration: BoxDecoration(
      color: const Color(0xFFEFF8F4),
      borderRadius: BorderRadius.circular(20),
      border: Border.all(color: const Color(0xFFC8E8D8)),
    ),
    child: Row(
      children: [
        const Icon(Icons.pix_rounded, color: Color(0xFF32BCAD), size: 28),
        const SizedBox(width: 12),
        const Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                'pagamento direto com motorista',
                style: TextStyle(
                  fontWeight: FontWeight.w800,
                  color: BrandColors.ink,
                ),
              ),
            ],
          ),
        ),
        const Icon(Icons.check_circle_rounded, color: Color(0xFF18A66A)),
      ],
    ),
  );

  Widget _coordinatesRow(
    TextEditingController lat,
    TextEditingController lng,
    String label,
  ) => Row(
    children: [
      Expanded(
        child: TextField(
          controller: lat,
          decoration: InputDecoration(labelText: 'Lat $label'),
          keyboardType: TextInputType.number,
        ),
      ),
      const SizedBox(width: 8),
      Expanded(
        child: TextField(
          controller: lng,
          decoration: InputDecoration(labelText: 'Lng $label'),
          keyboardType: TextInputType.number,
        ),
      ),
    ],
  );

  Widget _handle() => Container(
    width: 42,
    height: 4,
    decoration: BoxDecoration(
      color: const Color(0xFFD1D7E3),
      borderRadius: BorderRadius.circular(4),
    ),
  );

  ServiceRequest? _findRequest(List<ServiceRequest> requests, String id) {
    for (final request in requests) {
      if (request.id == id) return request;
    }
    return null;
  }

  void _startTracking(String requestId) {
    _trackingTimer?.cancel();
    _trackingRequestId = requestId;
    _trackingTimer = Timer.periodic(
      const Duration(seconds: 3),
      (_) => context.read<ServiceProvider>().refreshService(requestId),
    );
    setState(() {});
  }

  Widget _buildTrackingPanel(ServiceRequest? request) {
    if (request == null) {
      return const Padding(
        padding: EdgeInsets.all(24),
        child: CircularProgressIndicator(),
      );
    }
    final driver = request.assignedDriver;
    final status = switch (request.status) {
      'PENDING' => 'Notificando motoristas',
      'OFFERED' => 'Aguardando resposta',
      'ACCEPTED' => 'Motorista a caminho',
      'ARRIVED' => 'Motorista chegou',
      'IN_PROGRESS' => 'Viagem em andamento',
      'COMPLETED' => 'Viagem concluída',
      _ => 'Acompanhando viagem',
    };
    return Transform.translate(
      offset: const Offset(0, -18),
      child: Container(
        width: double.infinity,
        padding: const EdgeInsets.fromLTRB(20, 22, 20, 30),
        decoration: const BoxDecoration(
          color: BrandColors.surface,
          borderRadius: BorderRadius.vertical(top: Radius.circular(28)),
        ),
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
            const Text(
              'Acompanhamento',
              style: TextStyle(
                fontSize: 25,
                fontWeight: FontWeight.w900,
                color: BrandColors.ink,
              ),
            ),
            const SizedBox(height: 16),
            Container(
              width: double.infinity,
              padding: const EdgeInsets.all(18),
              decoration: BoxDecoration(
                color: Colors.white,
                borderRadius: BorderRadius.circular(24),
              ),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    children: [
                      Icon(
                        driver == null
                            ? Icons.radar_rounded
                            : Icons.directions_car_filled_rounded,
                        color: driver == null
                            ? BrandColors.secondary
                            : BrandColors.primary,
                      ),
                      const SizedBox(width: 10),
                      Expanded(
                        child: Text(
                          status,
                          style: const TextStyle(
                            fontSize: 18,
                            fontWeight: FontWeight.w800,
                            color: BrandColors.ink,
                          ),
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 18),
                  _routeAddressTile(
                    icon: Icons.radio_button_checked,
                    label: 'Origem',
                    address: request.originAddress,
                  ),
                  const SizedBox(height: 10),
                  _routeAddressTile(
                    icon: Icons.location_on_rounded,
                    label: 'Destino',
                    address: request.destAddress ?? 'Destino não informado',
                  ),
                  if (driver != null) ...[
                    const Divider(height: 28),
                    Row(
                      children: [
                        CircleAvatar(
                          radius: 23,
                          backgroundColor: const Color(0xFFEAF0FF),
                          child: Icon(
                            driver.vehicleType == 'moto'
                                ? Icons.two_wheeler_rounded
                                : Icons.directions_car_filled_rounded,
                            color: BrandColors.primary,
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
                                  fontWeight: FontWeight.w800,
                                  fontSize: 16,
                                ),
                              ),
                              Text(
                                '${driver.vehicleColor ?? 'Veículo'} ${driver.vehicleModel ?? ''}',
                                style: const TextStyle(
                                  color: BrandColors.muted,
                                ),
                              ),
                            ],
                          ),
                        ),
                        if (driver.vehiclePlate != null)
                          Text(
                            driver.vehiclePlate!,
                            style: const TextStyle(fontWeight: FontWeight.w900),
                          ),
                      ],
                    ),
                  ],
                  if (request.suggestedPrice != null) ...[
                    const SizedBox(height: 18),
                    Text(
                      'Preço estimado  R\$ ${request.suggestedPrice!.toStringAsFixed(2).replaceAll('.', ',')}',
                      style: const TextStyle(
                        fontWeight: FontWeight.w900,
                        color: BrandColors.primary,
                      ),
                    ),
                  ],
                  if (request.paymentStatus == 'PAID') ...[
                    const SizedBox(height: 10),
                    const Row(
                      children: [
                        Icon(Icons.payments_rounded, color: Color(0xFF168A55)),
                        SizedBox(width: 8),
                        Text(
                          'Pagamento em dinheiro recebido',
                          style: TextStyle(
                            fontWeight: FontWeight.w800,
                            color: Color(0xFF168A55),
                          ),
                        ),
                      ],
                    ),
                  ],
                  if (request.status == 'ARRIVED') ...[
                    const SizedBox(height: 14),
                    Container(
                      clipBehavior: Clip.antiAlias,
                      decoration: BoxDecoration(
                        borderRadius: BorderRadius.circular(16),
                        border: Border.all(color: Colors.green.shade400, width: 2),
                        color: Colors.green.shade50,
                      ),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          AspectRatio(
                            aspectRatio: 16 / 9,
                            child: Image.network(
                              'https://staticmap.openstreetmap.de/staticmap.php?center=${request.originLat},${request.originLng}&zoom=17&size=600x300&markers=${request.originLat},${request.originLng},red-pushpin',
                              fit: BoxFit.cover,
                              errorBuilder: (_, __, ___) => Container(
                                color: Colors.grey.shade200,
                                alignment: Alignment.center,
                                child: const Icon(Icons.location_on_rounded, size: 40, color: Colors.red),
                              ),
                            ),
                          ),
                          Padding(
                            padding: const EdgeInsets.all(12),
                            child: Row(
                              children: [
                                const Icon(Icons.check_circle_rounded, color: Colors.green, size: 22),
                                const SizedBox(width: 8),
                                const Expanded(
                                  child: Text(
                                    'Motorista no local de embarque! Foto do ponto no mapa.',
                                    style: TextStyle(
                                      fontWeight: FontWeight.bold,
                                      fontSize: 13,
                                      color: Colors.green,
                                    ),
                                  ),
                                ),
                              ],
                            ),
                          ),
                        ],
                      ),
                    ),
                  ],
                  const SizedBox(height: 16),
                  _trackingProgressBar(request.status),
                ],
              ),
            ),
            if ([
              'PENDING',
              'OFFERED',
              'ACCEPTED',
            ].contains(request.status)) ...[
              const SizedBox(height: 12),
              OutlinedButton.icon(
                onPressed: () => _cancelTracking(request.id),
                icon: const Icon(Icons.close_rounded),
                label: const Text('Cancelar corrida'),
                style: OutlinedButton.styleFrom(
                  minimumSize: const Size.fromHeight(48),
                  foregroundColor: const Color(0xFFB42318),
                  side: const BorderSide(color: Color(0xFFF0B5B0)),
                ),
              ),
            ],
            if (request.status == 'COMPLETED') ...[
              const SizedBox(height: 18),
              ElevatedButton.icon(
                onPressed: () => context.push('/client/rating/${request.id}'),
                icon: const Icon(Icons.star_rounded),
                label: const Text('Avaliar viagem'),
                style: ElevatedButton.styleFrom(
                  minimumSize: const Size.fromHeight(54),
                  backgroundColor: BrandColors.primary,
                  foregroundColor: Colors.white,
                ),
              ),
            ],
          ],
        ),
      ),
    );
  }

  Widget _trackingProgressBar(String status) {
    final progress = switch (status) {
      'PENDING' || 'OFFERED' => 0.25,
      'ACCEPTED' => 0.50,
      'ARRIVED' => 0.75,
      'IN_PROGRESS' => 0.90,
      'COMPLETED' => 1.0,
      _ => 0.1,
    };
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Row(
          mainAxisAlignment: MainAxisAlignment.spaceBetween,
          children: [
            Text(
              'Progresso da corrida',
              style: TextStyle(
                fontSize: 12,
                fontWeight: FontWeight.bold,
                color: Colors.grey.shade700,
              ),
            ),
            Text(
              '${(progress * 100).toInt()}%',
              style: const TextStyle(
                fontSize: 12,
                fontWeight: FontWeight.w900,
                color: BrandColors.primary,
              ),
            ),
          ],
        ),
        const SizedBox(height: 6),
        ClipRRect(
          borderRadius: BorderRadius.circular(8),
          child: LinearProgressIndicator(
            value: progress,
            minHeight: 8,
            backgroundColor: Colors.grey.shade200,
            valueColor: const AlwaysStoppedAnimation<Color>(BrandColors.primary),
          ),
        ),
      ],
    );
  }

  Widget _trackingTimeline(String status) {
    const steps = [
      ('PENDING', 'Solicitação enviada'),
      ('ACCEPTED', 'Motorista encontrado'),
      ('IN_PROGRESS', 'Viagem em andamento'),
      ('COMPLETED', 'Viagem concluída'),
    ];
    final currentIndex = switch (status) {
      'PENDING' || 'OFFERED' => 0,
      'ACCEPTED' || 'ARRIVED' => 1,
      'IN_PROGRESS' => 2,
      'COMPLETED' => 3,
      _ => 0,
    };
    return Column(
      children: [
        for (var index = 0; index < steps.length; index++) ...[
          Row(
            children: [
              Icon(
                index <= currentIndex
                    ? Icons.check_circle_rounded
                    : Icons.radio_button_unchecked_rounded,
                size: 18,
                color: index <= currentIndex
                    ? BrandColors.primary
                    : const Color(0xFFB8C1D1),
              ),
              const SizedBox(width: 10),
              Text(
                steps[index].$2,
                style: TextStyle(
                  fontSize: 13,
                  fontWeight: index == currentIndex
                      ? FontWeight.w800
                      : FontWeight.w600,
                  color: index <= currentIndex
                      ? BrandColors.ink
                      : BrandColors.muted,
                ),
              ),
            ],
          ),
          if (index < steps.length - 1)
            Padding(
              padding: const EdgeInsets.only(left: 8),
              child: Align(
                alignment: Alignment.centerLeft,
                child: Container(
                  width: 2,
                  height: 12,
                  color: index < currentIndex
                      ? BrandColors.primary
                      : const Color(0xFFD8E0EC),
                ),
              ),
            ),
        ],
      ],
    );
  }

  Future<void> _cancelTracking(String requestId) async {
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('Cancelar corrida?'),
        content: const Text(
          'Se o motorista ainda não saiu, você não paga nada. Após a partida, '
          'a taxa é proporcional ao tempo, distância e valor da corrida e entra '
          'na sua próxima viagem. Se o motorista cancelar, você não paga.',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context, false),
            child: const Text('Voltar'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(context, true),
            child: const Text('Cancelar corrida'),
          ),
        ],
      ),
    );
    if (confirmed != true || !mounted) return;
    try {
      await context.read<ServiceProvider>().updateStatus(
        requestId,
        'CANCELLED',
        reason: 'Cancelamento solicitado pelo passageiro',
      );
      _trackingTimer?.cancel();
      if (mounted) setState(() => _trackingRequestId = null);
    } catch (error) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text('Não foi possível cancelar: $error')),
        );
      }
    }
  }

  Future<void> _submit(ServiceProvider service) async {
    var origin = _origin;
    var destination = _destination;
    if (!_maps.isConfigured) {
      origin ??= _manualLocation(_originLatCtrl, _originLngCtrl, _originCtrl);
      destination ??= _manualLocation(_destLatCtrl, _destLngCtrl, _destCtrl);
    }
    if (origin == null || destination == null) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text(
            'Selecione origem e destino ou informe as coordenadas nos detalhes.',
          ),
        ),
      );
      return;
    }
    if (_categoryCtrl.text.trim().isEmpty) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Escolha Carro ou Moto para continuar.')),
      );
      return;
    }
    try {
      final request = await service.createService(
        title: _titleCtrl.text.trim(),
        category: _categoryCtrl.text.trim(),
        originAddress: origin.formattedAddress ?? _originCtrl.text,
        originLat: origin.lat,
        originLng: origin.lng,
        destAddress: destination.formattedAddress ?? _destCtrl.text,
        destLat: destination.lat,
        destLng: destination.lng,
        suggestedPrice: _priceCtrl.text.trim().isEmpty
            ? _fareEstimate?.price
            : double.tryParse(_priceCtrl.text.replaceAll(',', '.')),
      );
      if (mounted) _startTracking(request.id);
    } catch (error) {
      if (mounted) {
        ScaffoldMessenger.of(
          context,
        ).showSnackBar(SnackBar(content: Text(error.toString())));
      }
    }
  }

  PlaceLocation? _manualLocation(
    TextEditingController lat,
    TextEditingController lng,
    TextEditingController address,
  ) {
    final latitude = double.tryParse(lat.text.replaceAll(',', '.'));
    final longitude = double.tryParse(lng.text.replaceAll(',', '.'));
    if (latitude == null ||
        longitude == null ||
        latitude == 0 ||
        longitude == 0) {
      return null;
    }
    return PlaceLocation(
      lat: latitude,
      lng: longitude,
      formattedAddress: address.text,
    );
  }
}
