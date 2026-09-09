import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/foundation.dart' show Factory;
import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';
import 'package:go_router/go_router.dart';
import 'package:google_maps_flutter/google_maps_flutter.dart';
import 'package:provider/provider.dart';

import '../../providers/auth_provider.dart';
import '../../providers/location_provider.dart';
import '../../providers/service_provider.dart';
import '../../models/service_model.dart';
import '../../services/maps_service.dart';
import '../../services/fare_calculator.dart';
import '../../theme/brand_theme.dart';
import '../../widgets/address_autocomplete_field.dart';
import '../../widgets/account_deletion_button.dart';
import '../../widgets/verification_status_bar.dart';

class ClientHomeScreen extends StatefulWidget {
  const ClientHomeScreen({super.key});

  @override
  State<ClientHomeScreen> createState() => _ClientHomeScreenState();
}

class _ClientHomeScreenState extends State<ClientHomeScreen> {
  // The passenger map stays in a clear, traditional 2D view.
  static const double _maximumNavigationTilt = 0;
  final _titleCtrl = TextEditingController(text: 'Corrida VeloDireto');
  final _categoryCtrl = TextEditingController(text: 'carro');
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
  GoogleMapController? _mapController;
  FareEstimate? _fareEstimate;
  int _selectedRide = 0;
  bool _destinationSearchOpen = false;
  bool _pickingDestinationOnMap = false;
  int _routeAnimationSeq = 0;
  Timer? _nearbyDriversTimer;
  Timer? _trackingTimer;
  String? _trackingRequestId;
  List<NearbyDriver> _nearbyDrivers = [];
  BitmapDescriptor? _carMarkerIcon;
  BitmapDescriptor? _motorcycleMarkerIcon;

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
      _loadVehicleMarkerIcons();
      _useCurrentLocation();
    });
  }

  Future<void> _loadVehicleMarkerIcons() async {
    final configuration = createLocalImageConfiguration(
      context,
      size: const Size(30, 30),
    );
    final car = await BitmapDescriptor.asset(
      configuration,
      'assets/map_markers/car.png',
      width: 30,
      height: 30,
    );
    final motorcycle = await BitmapDescriptor.asset(
      configuration,
      'assets/map_markers/motorcycle.png',
      width: 30,
      height: 30,
    );
    if (!mounted) return;
    setState(() {
      _carMarkerIcon = car;
      _motorcycleMarkerIcon = motorcycle;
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
    if (!mounted) return;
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
    await _fitRouteOnMap();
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

  Future<void> _animateRouteCamera() async {
    final controller = _mapController;
    final origin = _origin;
    final destination = _destination;
    if (controller == null || origin == null || destination == null) return;
    final points = _routeCameraPoints();
    if (points.length < 2) return;
    final sequence = ++_routeAnimationSeq;
    final overview = _routeOverview();

    Future<bool> move(CameraPosition position, Duration duration) async {
      if (!mounted || sequence != _routeAnimationSeq) return false;
      try {
        await controller.animateCamera(
          CameraUpdate.newCameraPosition(position),
          duration: duration,
        );
        return mounted && sequence == _routeAnimationSeq;
      } catch (_) {
        return false;
      }
    }

    // Apresenta primeiro o trajeto completo para o passageiro se orientar.
    if (!await move(
      CameraPosition(
        target: overview.center,
        zoom: math.max(overview.zoom - 1.0, 10.5),
        tilt: _maximumNavigationTilt,
      ),
      const Duration(milliseconds: 700),
    )) {
      return;
    }
    await Future<void>.delayed(const Duration(milliseconds: 500));

    // Aproxima na origem e depois acompanha o olhar ate o destino.
    if (!await move(
      CameraPosition(
        target: LatLng(origin.lat, origin.lng),
        zoom: 17.0,
        tilt: _maximumNavigationTilt,
      ),
      const Duration(milliseconds: 900),
    )) {
      return;
    }
    await Future<void>.delayed(const Duration(milliseconds: 400));
    if (!await move(
      CameraPosition(
        target: LatLng(destination.lat, destination.lng),
        zoom: 15.5,
        tilt: _maximumNavigationTilt,
      ),
      const Duration(milliseconds: 2600),
    )) {
      return;
    }
    await Future<void>.delayed(const Duration(milliseconds: 400));

    // Termina com os dois marcadores visiveis, pronto para confirmar a viagem.
    await move(
      CameraPosition(
        target: overview.center,
        zoom: overview.zoom,
        tilt: _maximumNavigationTilt,
      ),
      const Duration(milliseconds: 1000),
    );
  }

  Future<void> _fitRouteOnMap() async {
    final controller = _mapController;
    if (controller == null) return;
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
    try {
      await controller.animateCamera(
        CameraUpdate.newCameraPosition(
          CameraPosition(
            target: LatLng((minLat + maxLat) / 2, (minLng + maxLng) / 2),
            zoom: zoom,
            tilt: _maximumNavigationTilt,
          ),
        ),
      );
    } catch (_) {
      // The platform view may still be measuring on the first frame.
    }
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
      await _mapController?.animateCamera(
        CameraUpdate.newCameraPosition(
          CameraPosition(
            target: LatLng(position.latitude, position.longitude),
            zoom: 15,
            tilt: _maximumNavigationTilt,
          ),
        ),
      );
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
    final drivers = await _maps.getNearbyDrivers(
      lat: current.latitude,
      lng: current.longitude,
    );
    if (mounted) setState(() => _nearbyDrivers = drivers);
  }

  @override
  Widget build(BuildContext context) {
    final auth = context.read<AuthProvider>();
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
          padding: const EdgeInsets.only(bottom: 32),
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
                Transform.translate(
                  offset: const Offset(0, -18),
                  child: Container(
                    decoration: const BoxDecoration(
                      color: BrandColors.surface,
                      borderRadius: BorderRadius.vertical(
                        top: Radius.circular(28),
                      ),
                    ),
                    padding: const EdgeInsets.fromLTRB(20, 10, 20, 28),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        Center(child: _handle()),
                        const SizedBox(height: 20),
                        _buildRouteSummary(),
                        if (_destination != null) ...[
                          const SizedBox(height: 22),
                          _buildRideOptions(),
                          const SizedBox(height: 16),
                          _buildPixCard(),
                          const SizedBox(height: 18),
                          _buildDetailsEditor(),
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
                                  onPressed: () => _submit(service),
                                  icon: const Icon(Icons.arrow_forward_rounded),
                                  label: const Text('Procurar motorista'),
                                  style: ElevatedButton.styleFrom(
                                    backgroundColor: BrandColors.primary,
                                    foregroundColor: Colors.white,
                                    minimumSize: const Size.fromHeight(56),
                                    shape: RoundedRectangleBorder(
                                      borderRadius: BorderRadius.circular(18),
                                    ),
                                  ),
                                ),
                        ],
                        Align(
                          alignment: Alignment.centerRight,
                          child: IconButton(
                            onPressed: auth.logout,
                            tooltip: 'Sair',
                            icon: const Icon(Icons.logout_rounded),
                          ),
                        ),
                        const AccountDeletionButton(),
                      ],
                    ),
                  ),
                )
              else
                _buildTrackingPanel(trackingRequest),
            ],
          ),
        ),
      ),
    );
  }

  Widget _buildMap() {
    final trackedDriver =
        context.read<ServiceProvider>().currentRequest?.id == _trackingRequestId
        ? context.read<ServiceProvider>().currentRequest?.assignedDriver
        : null;
    final markers = <Marker>{
      if (_origin != null)
        Marker(
          markerId: const MarkerId('origin'),
          position: LatLng(_origin!.lat, _origin!.lng),
        ),
      if (_destination != null)
        Marker(
          markerId: const MarkerId('destination'),
          position: LatLng(_destination!.lat, _destination!.lng),
        ),
      if (_trackingRequestId == null)
        ..._nearbyDrivers.map(
          (driver) => Marker(
            markerId: MarkerId('driver-${driver.id}'),
            position: LatLng(driver.lat, driver.lng),
            icon: driver.vehicle == 'moto'
                ? (_motorcycleMarkerIcon ?? BitmapDescriptor.defaultMarker)
                : (_carMarkerIcon ?? BitmapDescriptor.defaultMarker),
            infoWindow: InfoWindow(
              title: driver.vehicle == 'moto'
                  ? 'Moto disponível'
                  : 'Carro disponível',
            ),
          ),
        ),
      if (trackedDriver?.lat != null && trackedDriver?.lng != null)
        Marker(
          markerId: const MarkerId('assigned-driver'),
          position: LatLng(trackedDriver!.lat!, trackedDriver.lng!),
          icon: trackedDriver.vehicleType == 'moto'
              ? (_motorcycleMarkerIcon ?? BitmapDescriptor.defaultMarker)
              : (_carMarkerIcon ?? BitmapDescriptor.defaultMarker),
          infoWindow: InfoWindow(title: trackedDriver.name),
        ),
    };
    final polylines = <Polyline>{
      if (_route.isNotEmpty)
        Polyline(
          polylineId: const PolylineId('route'),
          points: _route.map((point) => LatLng(point.lat, point.lng)).toList(),
          color: BrandColors.secondary,
          width: 5,
        ),
    };

    return SizedBox(
      height: 680,
      child: ClipRRect(
        borderRadius: const BorderRadius.vertical(bottom: Radius.circular(28)),
        child: Stack(
          children: [
            Positioned.fill(
              child: _maps.isConfigured
                  ? GoogleMap(
                      initialCameraPosition: CameraPosition(
                        target:
                            _currentLatLng ?? const LatLng(-5.5058, -47.4537),
                        zoom: 15,
                        tilt: _maximumNavigationTilt,
                      ),
                      onTap: _pickingDestinationOnMap
                          ? _selectDestinationOnMap
                          : null,
                      markers: markers,
                      polylines: polylines,
                      onMapCreated: (controller) {
                        _mapController = controller;
                        _fitRouteOnMap();
                      },
                      myLocationEnabled: _locationReady,
                      myLocationButtonEnabled: false,
                      zoomControlsEnabled: true,
                      zoomGesturesEnabled: true,
                      scrollGesturesEnabled: true,
                      rotateGesturesEnabled: false,
                      tiltGesturesEnabled: false,
                      compassEnabled: true,
                      mapToolbarEnabled: false,
                      gestureRecognizers:
                          <Factory<OneSequenceGestureRecognizer>>{
                            Factory<OneSequenceGestureRecognizer>(
                              () => EagerGestureRecognizer(),
                            ),
                          },
                    )
                  : const ColoredBox(
                      color: Color(0xFFF3F6FA),
                      child: Center(
                        child: Text(
                          'Mapa indisponível: configure a chave do Google Maps.',
                          textAlign: TextAlign.center,
                        ),
                      ),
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

  Widget _buildDestinationHome() => Column(
    crossAxisAlignment: CrossAxisAlignment.start,
    children: [
      const Text(
        'Para onde vamos?',
        style: TextStyle(
          fontSize: 20,
          fontWeight: FontWeight.w900,
          color: BrandColors.ink,
          letterSpacing: -.7,
        ),
      ),

      const SizedBox(height: 16),
      _destinationField(),
    ],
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
            _tripMetricInline(Icons.route_rounded, '${_fareEstimate!.distanceKm.toStringAsFixed(1)} km'),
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

  Widget _buildRideOptions() {
    if (_destination == null) return const SizedBox.shrink();

    final options = [
      ('Carro', 'carro', 'Viagem confortável', Icons.directions_car_rounded),
      ('Moto', 'moto', 'Mais rápido e econômico', Icons.two_wheeler_rounded),
    ];
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Row(
          children: [
            const Text(
              'Escolha como você quer ir',
              style: TextStyle(
                fontWeight: FontWeight.w800,
                color: BrandColors.ink,
              ),
            ),
            const Spacer(),
          ],
        ),
        const SizedBox(height: 12),
        SizedBox(
          height: 122,
          child: ListView.separated(
            scrollDirection: Axis.horizontal,
            itemCount: options.length,
            separatorBuilder: (_, _) => const SizedBox(width: 10),
            itemBuilder: (_, index) {
              final option = options[index];
              final selected = index == _selectedRide;
              return GestureDetector(
                onTap: () => setState(() {
                  _selectedRide = index;
                  _categoryCtrl.text = options[index].$2;
                  if (_origin != null && _destination != null) {
                    _fareEstimate = FareCalculator.calculate(
                      origin: _origin!,
                      destination: _destination!,
                      category: _categoryCtrl.text,
                      route: _route,
                    );
                  }
                }),
                child: Container(
                  width: 146,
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
                            color: selected
                                ? BrandColors.primary
                                : BrandColors.ink,
                          ),
                          const SizedBox(width: 8),
                          Text(
                            option.$1,
                            style: TextStyle(
                              fontWeight: FontWeight.w800,
                              color: selected
                                  ? BrandColors.primary
                                  : BrandColors.ink,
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
            },
          ),
        ),
      ],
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
        Container(
          width: 42,
          height: 42,
          decoration: BoxDecoration(
            color: const Color(0xFF18A66A),
            borderRadius: BorderRadius.circular(14),
          ),
          child: const Icon(Icons.attach_money, color: Colors.white),
        ),
        const SizedBox(width: 12),
        const Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                'pagamento direto com motorista ',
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

  Widget _buildDetailsEditor() => Material(
    color: Colors.transparent,
    child: ExpansionTile(
      tilePadding: EdgeInsets.zero,
      childrenPadding: EdgeInsets.zero,
      title: const Text(
        'Editar detalhes da solicitação',
        style: TextStyle(fontWeight: FontWeight.w700, color: BrandColors.ink),
      ),
      children: [
        TextField(
          controller: _titleCtrl,
          decoration: const InputDecoration(labelText: 'Título do serviço'),
        ),
        const SizedBox(height: 10),
        TextField(
          controller: _priceCtrl,
          decoration: const InputDecoration(
            labelText: 'Preço sugerido (opcional)',
          ),
          keyboardType: TextInputType.number,
        ),
        if (!_maps.isConfigured) ...[
          const SizedBox(height: 10),
          const Text(
            'Para testar sem chave do Maps, informe as coordenadas abaixo.',
            style: TextStyle(fontSize: 12, color: BrandColors.muted),
          ),
          _coordinatesRow(_originLatCtrl, _originLngCtrl, 'Origem'),
          _coordinatesRow(_destLatCtrl, _destLngCtrl, 'Destino'),
        ],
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
                    address: request.destAddress,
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
                  const SizedBox(height: 20),
                  _trackingTimeline(request.status),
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
          'A solicitação será encerrada e os motoristas serão liberados.',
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
