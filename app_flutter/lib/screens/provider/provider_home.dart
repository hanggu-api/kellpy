import 'dart:async';
import 'dart:math' as math;
import 'package:flutter/material.dart';
import 'package:flutter/foundation.dart' show kDebugMode;
import 'package:flutter/services.dart';

import 'package:go_router/go_router.dart';
import 'package:provider/provider.dart';
import '../../providers/auth_provider.dart';
import '../../providers/location_provider.dart';
import '../../services/provider_api.dart';
import '../../services/maps_service.dart';
import '../../services/navigation_service.dart';
import '../../services/ws_service.dart';
import '../../widgets/osm_map.dart';
import '../../theme/brand_theme.dart';
import '../client/ride_rating.dart';

class ProviderHomeScreen extends StatefulWidget {
  final int tab;
  final ProviderApi? api;
  const ProviderHomeScreen({super.key, this.tab = 0, this.api});
  @override
  State<ProviderHomeScreen> createState() => _ProviderHomeScreenState();
}

class _ProviderHomeScreenState extends State<ProviderHomeScreen> {
  late final ProviderApi _api;
  late final LocationProvider _location;
  late final MapsService _maps;
  final _mapController = MapController();
  WsService? _ws;
  Timer? _timer;
  bool _loading = true, _refreshing = false, _busy = false, _locating = false;
  String? _error, _locationError;
  Map<String, dynamic>? _profile;
  Map<String, dynamic> _earnings = {};
  List<Map<String, dynamic>> _offers = [], _history = [];
  LatLng? _position;
  List<LatLng> _route = [];
  List<LatLng> _modalRouteToPassenger = [];
  List<LatLng> _modalRouteTrip = [];
  String? _modalOfferIdLoaded;
  String? _routeKey;
  bool _simulatingGps = false;
  Timer? _simTimer;
  double _simBearing = 0.0;      // direção atual do veículo (graus)
  final NavigationService _navigation = NavigationService();
  final Set<String> _providerRatingShown = <String>{};
  final Set<String> _providerRatingSubmitted = <String>{};

  /// Inicia o simulador GPS seguindo a rota OSRM real a ~35 km/h.
  /// Calcula o bearing entre pontos para rotacionar o mapa como um GPS real.
  Future<void> _startGpsSimulation(
    double targetLat,
    double targetLng,
    String tripId,
    String? nextStatus,
  ) async {
    if (_position == null) return;
    _simTimer?.cancel();
    setState(() => _simulatingGps = true);

    // 1. Busca rota OSRM real (ou cria lista linear como fallback)
    List<LatLng> route;
    if (_maps.isConfigured) {
      try {
        final pts = await _maps.getRoute(
          originLat: _position!.latitude,
          originLng: _position!.longitude,
          destLat: targetLat,
          destLng: targetLng,
        );
        route = pts.map((p) => LatLng(p.lat, p.lng)).toList();
      } catch (_) {
        route = [];
      }
    } else {
      route = [];
    }

    // Fallback: rota linear direta
    if (route.length < 2) {
      route = [
        _position!,
        LatLng(targetLat, targetLng),
      ];
    }

    if (!mounted) return;

    // 2. Percorre a rota ponto a ponto
    // 35 km/h = ~9.72 m/s → com intervalo de 300ms avança ~2.9 m por tick
    const speedKmH = 35.0;
    const intervalMs = 300;
    const speedMs = speedKmH / 3.6; // m/s
    const advanceM = speedMs * (intervalMs / 1000.0); // metros por tick

    int segIdx = 0;          // índice do segmento atual
    double traveled = 0.0;   // metros percorridos no segmento atual

    _simTimer = Timer.periodic(const Duration(milliseconds: intervalMs), (timer) async {
      if (!mounted) { timer.cancel(); return; }
      if (segIdx >= route.length - 1) {
        // Chegou ao destino
        timer.cancel();
        if (mounted) setState(() { _simulatingGps = false; });
        if (nextStatus != null) {
          _action(() async {
            await _api.request('POST', '/services/$tripId/status', {'status': nextStatus});
          });
        }
        return;
      }

      final from = route[segIdx];
      final to   = route[segIdx + 1];
      final segLen = _haversineDistance(
        from.latitude, from.longitude, to.latitude, to.longitude,
      ) * 1000.0; // em metros

      traveled += advanceM;

      // Avança de segmento enquanto tiver excesso de distância
      double excess = traveled - segLen;
      while (excess >= 0 && segIdx < route.length - 2) {
        segIdx++;
        traveled = excess;
        final next = route[segIdx + 1];
        final nextLen = _haversineDistance(
          route[segIdx].latitude, route[segIdx].longitude,
          next.latitude, next.longitude,
        ) * 1000.0;
        excess = traveled - nextLen;
      }

      // Interpola posição dentro do segmento atual
      final curFrom = route[segIdx];
      final curTo   = (segIdx + 1 < route.length) ? route[segIdx + 1] : route.last;
      final curSegLen = _haversineDistance(
        curFrom.latitude, curFrom.longitude, curTo.latitude, curTo.longitude,
      ) * 1000.0;
      final t = curSegLen > 0 ? (traveled / curSegLen).clamp(0.0, 1.0) : 1.0;
      final lat = curFrom.latitude  + (curTo.latitude  - curFrom.latitude)  * t;
      final lng = curFrom.longitude + (curTo.longitude - curFrom.longitude) * t;

      // Calcula bearing (direção) para rotacionar o mapa
      final bearing = _bearingBetween(
        curFrom.latitude, curFrom.longitude, curTo.latitude, curTo.longitude,
      );

      setState(() {
        _position    = LatLng(lat, lng);
        _simBearing  = bearing;
      });

      // Move e rotaciona o mapa estilo GPS
      try {
        _mapController.moveAndRotate(LatLng(lat, lng), 16.5, -bearing);
      } catch (_) {}

      // Envia posição para o backend
      try { await _location.updateLocation(lat, lng); } catch (_) {}
    });
  }

  /// Calcula o azimute/bearing de (lat1,lng1) → (lat2,lng2) em graus [0..360).
  double _bearingBetween(double lat1, double lng1, double lat2, double lng2) {
    final dLng = (lng2 - lng1) * math.pi / 180.0;
    final phi1 = lat1 * math.pi / 180.0;
    final phi2 = lat2 * math.pi / 180.0;
    final y = math.sin(dLng) * math.cos(phi2);
    final x = math.cos(phi1) * math.sin(phi2) -
               math.sin(phi1) * math.cos(phi2) * math.cos(dLng);
    return (math.atan2(y, x) * 180.0 / math.pi + 360.0) % 360.0;
  }

  bool get _available => _profile?['available'] == true;
  Map<String, dynamic>? get _pendingOffer {
    final list = _offers.where((o) => o['status'] == 'PENDING').toList();
    return list.isNotEmpty ? list.first : null;
  }

  List<Map<String, dynamic>> get _acceptedOffers =>
      _offers.where((o) => o['status'] != 'PENDING').toList();

  static const _paths = [
    '/provider/home',
    '/provider/wallet',
    '/provider/activity',
    '/provider/settings',
  ];
  static const _titles = [
    'Radar do motorista',
    'Carteira',
    'Atividade',
    'Ajustes',
  ];

  @override
  void initState() {
    super.initState();
    final auth = context.read<AuthProvider>();
    _api = widget.api ?? ProviderApi(token: () => auth.token);
    _location = LocationProvider(tokenProvider: () => auth.token);
    _maps = MapsService(tokenProvider: () => auth.token);
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      _refresh();
      if (widget.api == null) {
        _ws = WsService(tokenProvider: () => auth.token)..connect();
        for (final event in [
          'service:dispatch',
          'service:accepted',
          'service:status',
          'service:payment',
        ]) {
          _ws!.listen(event, (_) => _refresh());
        }
        // Sessão morta (close 1008): limpa credenciais e volta ao login.
        _ws!.listen('session:invalid', (_) => _forceLogout());
      }
    });
    _timer = Timer.periodic(const Duration(seconds: 15), (_) {
      _refresh();
      if (_available) _updateLocation();
    });
  }

  @override
  void dispose() {
    _timer?.cancel();
    _ws?.dispose();
    _api.dispose();
    _location.dispose();
    _maps.dispose();
    _mapController.dispose();
    super.dispose();
  }

  List<Map<String, dynamic>> _list(dynamic value) =>
      (value as List).map((e) => Map<String, dynamic>.from(e as Map)).toList();

  Future<void> _refresh() async {
    if (!mounted || _refreshing) return;
    _refreshing = true;
    try {
      final values = await Future.wait([
        _api.request('GET', '/providers/me'),
        _api.request('GET', '/providers/active-requests'),
        if (widget.tab == 1) _api.request('GET', '/providers/earnings'),
        if (widget.tab == 2) _api.request('GET', '/providers/history'),
      ]);
      if (!mounted) return;
      setState(() {
        _profile = Map<String, dynamic>.from(values[0] as Map);
        _offers = _list(values[1]);
        final loc = _profile?['locations'];
        if (_position == null && loc is Map) {
          _position = LatLng(
            (loc['lat'] as num).toDouble(),
            (loc['lng'] as num).toDouble(),
          );
        }
        if (widget.tab == 1)
          _earnings = Map<String, dynamic>.from(values[2] as Map);
        if (widget.tab == 2) _history = _list(values[2]);
        _error = null;
      });
      await _updateRoute();
      await _updateModalRoutes();
      _showPendingProviderRating();
    } catch (e) {
      if (mounted) setState(() => _error = _message(e));
    } finally {
      _refreshing = false;
      if (mounted) setState(() => _loading = false);
    }
  }

  void _showPendingProviderRating() {
    if (!mounted) return;
    Map<String, dynamic>? completed;
    for (final offer in _acceptedOffers) {
      final service = Map<String, dynamic>.from(offer['service'] as Map);
      if (service['status'] == 'COMPLETED' &&
          !_providerRatingShown.contains(service['id']) &&
          !_providerRatingSubmitted.contains(service['id'])) {
        completed = service;
        break;
      }
    }
    if (completed == null) return;
    final serviceId = completed['id'] as String;
    _providerRatingShown.add(serviceId);
    WidgetsBinding.instance.addPostFrameCallback((_) async {
      if (!mounted) return;
      await showDialog<void>(
        context: context,
        barrierDismissible: true,
        builder: (dialogContext) => AlertDialog(
          content: SizedBox(
            width: double.maxFinite,
            child: RideRatingForm(
              serviceId: serviceId,
              forPassenger: true,
              onRatingSubmitted: () {
                _providerRatingSubmitted.add(serviceId);
                Navigator.pop(dialogContext);
              },
            ),
          ),
        ),
      );
      if (!_providerRatingSubmitted.contains(serviceId)) {
        _providerRatingShown.remove(serviceId);
      }
    });
  }

  String _message(Object e) => e.toString().replaceFirst('Exception: ', '');

  /// Chamado quando o servidor fecha o WS com 1008 (sessão inválida):
  /// faz logout local e redireciona para o login.
  Future<void> _forceLogout() async {
    if (!mounted) return;
    await context.read<AuthProvider>().logout();
    if (!mounted) return;
    if (context.mounted) context.go('/login');
  }

  String _money(dynamic value) =>
      'R\$ ${(num.tryParse('$value') ?? 0).toStringAsFixed(2).replaceAll('.', ',')}';
  String _status(dynamic value) =>
      const {
        'PENDING': 'Aguardando motorista',
        'OFFERED': 'Procurando motorista',
        'ACCEPTED': 'A caminho do passageiro',
        'ARRIVED': 'Aguardando embarque',
        'IN_PROGRESS': 'Viagem em andamento',
        'COMPLETED': 'Viagem concluída',
        'CANCELLED': 'Viagem cancelada',
      }[value] ??
      '$value';

  Future<void> _action(Future<void> Function() run) async {
    if (_busy) return;
    setState(() => _busy = true);
    try {
      await run();
      await _refresh();
    } catch (e) {
      if (mounted)
        ScaffoldMessenger.of(
          context,
        ).showSnackBar(SnackBar(content: Text(_message(e))));
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _navigateTo({
    required double latitude,
    required double longitude,
    required String label,
  }) async {
    var selected = await _navigation.preference();
    if (!mounted) return;
    if (selected == NavigationApp.inApp) {
      await _updateRoute();
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(content: Text('Navegação no mapa do app ativada.')),
        );
      }
      return;
    }
    final opened = await _navigation.navigate(
      app: selected, latitude: latitude, longitude: longitude, label: label,
    );
    if (!opened && mounted) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Não foi possível abrir o aplicativo de navegação.')),
      );
    }
  }

  Future<void> _chooseNavigationApp() async {
    final current = await _navigation.preference();
    if (!mounted) return;
    final chosen = await showModalBottomSheet<NavigationApp>(
      context: context,
      builder: (context) => SafeArea(
        child: Column(mainAxisSize: MainAxisSize.min, children: [
          const ListTile(title: Text('Como navegar?', style: TextStyle(fontWeight: FontWeight.w800))),
          for (final app in NavigationApp.values)
            RadioListTile<NavigationApp>(
              value: app, groupValue: current,
              title: Text(switch (app) {
                NavigationApp.inApp => 'Mapa do VeloDireto',
                NavigationApp.googleMaps => 'Google Maps',
                NavigationApp.waze => 'Waze',
                NavigationApp.system => 'Outro app instalado',
              }),
              onChanged: (value) => Navigator.pop(context, value),
            ),
        ]),
      ),
    );
    if (chosen != null) await _navigation.savePreference(chosen);
  }

  Future<void> _setAvailable(bool value) => _action(() async {
    if (value) {
      if (_profile?['vehicleType'] == null) {
        throw Exception(
          'Cadastre seu veículo em Ajustes antes de ficar online.',
        );
      }
      if (!await _updateLocation())
        throw Exception(
          _locationError ?? 'Atualize sua localização para ficar online.',
        );
    }
    await _api.request('PATCH', '/providers/availability', {
      'available': value,
    });
  });

  Future<bool> _updateLocation() async {
    if (_locating || !mounted) return false;
    setState(() => _locating = true);
    try {
      final position = await _location.getCurrentPosition();
      await _api.request('POST', '/providers/location', {
        'lat': position.latitude,
        'lng': position.longitude,
        if (position.heading.isFinite) 'heading': position.heading,
        if (position.speed.isFinite)
          'speedKmh': position.speed < 0 ? 0 : position.speed * 3.6,
      });
      if (!mounted) return false;
      setState(() {
        _position = LatLng(position.latitude, position.longitude);
        _locationError = null;
      });
      if (position.speed.isFinite && position.speed > 1 && position.heading.isFinite) {
        _mapController.moveAndRotate(
          LatLng(position.latitude, position.longitude),
          _activeTrip == null ? 15.5 : 16.5,
          -position.heading,
        );
      } else {
        _mapController.move(
          LatLng(position.latitude, position.longitude),
          _activeTrip == null ? 15.5 : 16.5,
        );
      }
      return true;
    } catch (e) {
      if (mounted) setState(() => _locationError = _message(e));
      return false;
    } finally {
      if (mounted) setState(() => _locating = false);
    }
  }

  Map<String, dynamic>? get _activeTrip {
    for (final offer in _offers) {
      final service = Map<String, dynamic>.from(offer['service'] as Map);
      if (['ACCEPTED', 'ARRIVED', 'IN_PROGRESS'].contains(service['status']))
        return service;
    }
    return null;
  }

  Future<void> _updateRoute() async {
    final trip = _activeTrip;
    final position = _position;
    if (trip == null || position == null || widget.tab != 0) {
      if (mounted && _route.isNotEmpty)
        setState(() {
          _route = [];
          _routeKey = null;
        });
      return;
    }
    final inTrip = trip['status'] == 'IN_PROGRESS';
    final lat = trip[inTrip ? 'destLat' : 'originLat'] as num?;
    final lng = trip[inTrip ? 'destLng' : 'originLng'] as num?;
    if (lat == null || lng == null) return;
    final key = '${trip['id']}:${trip['status']}';
    if (_routeKey == key) return;
    _routeKey = key;
    final route = await _maps.getRoute(
      originLat: position.latitude,
      originLng: position.longitude,
      destLat: lat.toDouble(),
      destLng: lng.toDouble(),
    );
    if (!mounted || _routeKey != key) return;
    setState(() => _route = route.map((p) => LatLng(p.lat, p.lng)).toList());
    if (route.isEmpty) _routeKey = null;
  }

  Future<void> _updateModalRoutes() async {
    final offer = _pendingOffer;
    if (offer == null) {
      if (mounted &&
          (_modalRouteToPassenger.isNotEmpty || _modalRouteTrip.isNotEmpty)) {
        setState(() {
          _modalRouteToPassenger = [];
          _modalRouteTrip = [];
          _modalOfferIdLoaded = null;
        });
      }
      return;
    }

    final offerId = offer['offerId'] as String?;
    if (offerId == _modalOfferIdLoaded) return;
    _modalOfferIdLoaded = offerId;
    HapticFeedback.vibrate();
    SystemSound.play(SystemSoundType.click);

    final trip = Map<String, dynamic>.from(offer['service'] as Map);
    final originLat = (trip['originLat'] as num).toDouble();
    final originLng = (trip['originLng'] as num).toDouble();
    final destLat = trip['destLat'] != null
        ? (trip['destLat'] as num).toDouble()
        : null;
    final destLng = trip['destLng'] != null
        ? (trip['destLng'] as num).toDouble()
        : null;

    List<LatLng> routeToPass = [];
    List<LatLng> routeTr = [];

    if (_position != null && _maps.isConfigured) {
      final p1 = await _maps.getRoute(
        originLat: _position!.latitude,
        originLng: _position!.longitude,
        destLat: originLat,
        destLng: originLng,
      );
      routeToPass = p1.map((p) => LatLng(p.lat, p.lng)).toList();
    }

    if (destLat != null && destLng != null && _maps.isConfigured) {
      final p2 = await _maps.getRoute(
        originLat: originLat,
        originLng: originLng,
        destLat: destLat,
        destLng: destLng,
      );
      routeTr = p2.map((p) => LatLng(p.lat, p.lng)).toList();
    }

    if (!mounted) return;
    setState(() {
      _modalRouteToPassenger = routeToPass;
      _modalRouteTrip = routeTr;
    });
  }

  @override
  Widget build(BuildContext context) {
    // Para as abas 1, 2, 3 usamos o AppBar padrão. Para a Home (Radar - tab 0), tudo é flutuante sobre o Mapa!
    final showAppBar = widget.tab != 0 && _pendingOffer == null;

    return Scaffold(
      appBar: showAppBar
          ? AppBar(
              title: Text(_titles[widget.tab]),
              actions: [
                IconButton(
                  tooltip: 'Atualizar',
                  onPressed: _refreshing ? null : _refresh,
                  icon: const Icon(Icons.refresh),
                ),
                IconButton(
                  tooltip: 'Perfil',
                  onPressed: () =>
                      context.push('/provider/profile').then((_) => _refresh()),
                  icon: const Icon(Icons.person_outline),
                ),
              ],
            )
          : null,
      body: Stack(
        children: [
          _loading
              ? const Center(child: CircularProgressIndicator())
              : (widget.tab == 0
                    ? _buildRadarMapView()
                    : RefreshIndicator(
                        onRefresh: _refresh,
                        child: ListView(
                          padding: const EdgeInsets.all(20),
                          physics: const AlwaysScrollableScrollPhysics(),
                          children: [
                            if (_error != null) _errorCard(_error!, _refresh),
                            if (_profile != null)
                              ...switch (widget.tab) {
                                1 => _wallet(),
                                2 => _activity(),
                                3 => _settings(),
                                _ => const [],
                              },
                          ],
                        ),
                      )),

          // Oferta como painel inferior: o motorista mantém contexto do mapa.
          if (_pendingOffer != null)
            Positioned(
              left: 0,
              right: 0,
              bottom: 0,
              child: SafeArea(
                top: false,
                child: Material(
                  elevation: 16,
                  borderRadius: const BorderRadius.vertical(top: Radius.circular(24)),
                  clipBehavior: Clip.antiAlias,
                  child: ConstrainedBox(
                    constraints: BoxConstraints(
                      maxHeight: MediaQuery.sizeOf(context).height * .62,
                    ),
                    child: SingleChildScrollView(child: _showOfferModalOverlay(_pendingOffer!)),
                  ),
                ),
              ),
            ),
        ],
      ),
      bottomNavigationBar: _activeTrip != null ? null : NavigationBar(
        selectedIndex: widget.tab,
        onDestinationSelected: (index) {
          if (index != widget.tab) context.go(_paths[index]);
        },
        destinations: const [
          NavigationDestination(icon: Icon(Icons.radar), label: 'Radar'),
          NavigationDestination(
            icon: Icon(Icons.account_balance_wallet_outlined),
            label: 'Carteira',
          ),
          NavigationDestination(icon: Icon(Icons.history), label: 'Atividade'),
          NavigationDestination(icon: Icon(Icons.tune), label: 'Ajustes'),
        ],
      ),
    );
  }

  Widget _errorCard(String text, VoidCallback retry) => Card(
    child: Padding(
      padding: const EdgeInsets.all(12),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(text),
          TextButton(onPressed: retry, child: const Text('Tentar novamente')),
        ],
      ),
    ),
  );

  // Home (Radar) - Fullscreen Map with floating controls
  Widget _buildRadarMapView() {
    final defaultPoint =
        _position ?? const LatLng(-5.526, -47.477); // Imperatriz MA default

    return Stack(
      children: [
        // 1. Mapa ocupando 100% da tela de fundo
        Positioned.fill(
          child: OsmMap(
            controller: _mapController,
            initialCenter: defaultPoint,
            initialZoom: 15,
            myLocationEnabled: true,
            myLocation: _position,
            // routePoints vazio — usamos extraPolylines para controlar a cor
            routePoints: const [],
            extraPolylines: [
              if (_route.isNotEmpty)
                Polyline(
                  points: _route,
                  strokeWidth: 5.5,
                  // Verde vibrante ao se dirigir ao passageiro,
                  // roxo suave durante a viagem (IN_PROGRESS)
                  color: (_activeTrip?['status'] == 'IN_PROGRESS')
                      ? const Color(0xFF9C27B0).withValues(alpha: 0.38)
                      : const Color(0xFF27AE60),
                  borderColor: Colors.white.withValues(alpha: 0.4),
                  borderStrokeWidth: 2,
                ),
            ],
            markers: [
              if (_activeTrip != null) ..._tripMarkers(_activeTrip!),
              // Marcador de veículo rotacionado durante simulação GPS
              if (_simulatingGps && _position != null)
                Marker(
                  point: _position!,
                  width: 48,
                  height: 48,
                  child: Transform.rotate(
                    angle: _simBearing * math.pi / 180.0,
                    child: Container(
                      decoration: BoxDecoration(
                        color: Colors.black87,
                        shape: BoxShape.circle,
                        boxShadow: [
                          BoxShadow(
                            color: Colors.black.withValues(alpha: 0.4),
                            blurRadius: 8,
                          ),
                        ],
                      ),
                      child: const Icon(
                        Icons.navigation,
                        color: Colors.white,
                        size: 28,
                      ),
                    ),
                  ),
                ),
            ],
          ),
        ),

        // 2. Barra Superior Flutuante: Ícone Perfil na Esquerda + Botão Retangular Grande no Centro Topo
        Positioned(
          top: 0,
          left: 0,
          right: 0,
          child: SafeArea(
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 8),
              child: Row(
                children: [
                  // Ícone do Perfil no lado esquerdo superior
                  Material(
                    elevation: 6,
                    shape: const CircleBorder(),
                    color: Colors.white,
                    child: InkWell(
                      customBorder: const CircleBorder(),
                      onTap: () => context
                          .push('/provider/profile')
                          .then((_) => _refresh()),
                      child: const Padding(
                        padding: EdgeInsets.all(12),
                        child: Icon(
                          Icons.person,
                          color: BrandColors.primaryContainer,
                          size: 28,
                        ),
                      ),
                    ),
                  ),
                  const SizedBox(width: 12),

                  // Botão Retangular Grande no Centro Topo (Você está Online / Offline)
                  Expanded(
                    child: Material(
                      elevation: 6,
                      borderRadius: BorderRadius.circular(30),
                      color: _available
                          ? Colors.green.shade600
                          : Colors.blueGrey.shade800,
                      child: InkWell(
                        borderRadius: BorderRadius.circular(30),
                        onTap: _busy ? null : () => _setAvailable(!_available),
                        child: Container(
                          height: 54,
                          padding: const EdgeInsets.symmetric(horizontal: 16),
                          alignment: Alignment.center,
                          child: Row(
                            mainAxisAlignment: MainAxisAlignment.center,
                            children: [
                              Container(
                                width: 12,
                                height: 12,
                                decoration: BoxDecoration(
                                  shape: BoxShape.circle,
                                  color: _available
                                      ? Colors.lightGreenAccent
                                      : Colors.grey,
                                ),
                              ),
                              const SizedBox(width: 10),
                              FittedBox(
                                fit: BoxFit.scaleDown,
                                child: Text(
                                  _available
                                      ? 'VOCÊ ESTÁ ONLINE'
                                      : 'VOCÊ ESTÁ OFFLINE',
                                  style: const TextStyle(
                                    color: Colors.white,
                                    fontSize: 16,
                                    fontWeight: FontWeight.w900,
                                    letterSpacing: 0.8,
                                  ),
                                ),
                              ),
                            ],
                          ),
                        ),
                      ),
                    ),
                  ),
                  const SizedBox(width: 12),

                  // Botão de Atualizar GPS Flutuante
                  Material(
                    elevation: 6,
                    shape: const CircleBorder(),
                    color: Colors.white,
                    child: InkWell(
                      customBorder: const CircleBorder(),
                      onTap: _locating
                          ? null
                          : () async {
                              if (await _updateLocation() &&
                                  mounted &&
                                  _position != null) {
                                _mapController.move(_position!, 15);
                              }
                            },
                      child: Padding(
                        padding: const EdgeInsets.all(12),
                        child: _locating
                            ? const SizedBox(
                                width: 24,
                                height: 24,
                                child: CircularProgressIndicator(
                                  strokeWidth: 2,
                                ),
                              )
                            : const Icon(
                                Icons.my_location,
                                color: Colors.blueAccent,
                                size: 26,
                              ),
                      ),
                    ),
                  ),
                ],
              ),
            ),
          ),
        ),

        // 3. Status Bar / Alertas de Veículo & Corridas em Andamento Flutuantes no Rodapé
        Positioned(
          left: 16,
          right: 16,
          bottom: 16,
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              if (_busy) const LinearProgressIndicator(),
              if (_error != null) ...[
                _errorCard(_error!, _refresh),
                const SizedBox(height: 8),
              ],
              if (_profile?['vehicleType'] == null)
                Card(
                  elevation: 6,
                  shape: RoundedRectangleBorder(
                    borderRadius: BorderRadius.circular(16),
                  ),
                  child: ListTile(
                    leading: const Icon(
                      Icons.directions_car,
                      color: Colors.amber,
                    ),
                    title: const Text(
                      'Cadastre seu veículo',
                      style: TextStyle(fontWeight: FontWeight.bold),
                    ),
                    subtitle: const Text(
                      'Informe carro ou moto para receber chamadas.',
                    ),
                    trailing: const Icon(Icons.chevron_right),
                    onTap: () => context
                        .push('/provider/profile')
                        .then((_) => _refresh()),
                  ),
                ),
              if (_acceptedOffers.isNotEmpty) ...[
                ..._acceptedOffers.map(_tripCard),
              ] else if (_available && _profile?['vehicleType'] != null) ...[
                Container(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 20,
                    vertical: 14,
                  ),
                  decoration: BoxDecoration(
                    color: Colors.white.withValues(alpha: 0.92),
                    borderRadius: BorderRadius.circular(24),
                    boxShadow: const [
                      BoxShadow(
                        color: Colors.black12,
                        blurRadius: 10,
                        offset: Offset(0, 4),
                      ),
                    ],
                  ),
                  child: const Row(
                    children: [
                      Icon(Icons.radar, color: Colors.green),
                      SizedBox(width: 12),
                      Expanded(
                        child: Text(
                          'Procurando corridas na sua área…',
                          style: TextStyle(
                            fontWeight: FontWeight.w700,
                            fontSize: 14,
                            color: Colors.black87,
                          ),
                        ),
                      ),
                    ],
                  ),
                ),
              ],
            ],
          ),
        ),
      ],
    );
  }

  Widget _showOfferModalOverlay(Map<String, dynamic> offer) {
    final trip = Map<String, dynamic>.from(offer['service'] as Map);
    final grossPrice = (num.tryParse('${offer['price']}') ?? 0).toDouble();
    final platformFee = grossPrice * 0.025;
    final netEarnings = grossPrice - platformFee;

    final originLat = (trip['originLat'] as num).toDouble();
    final originLng = (trip['originLng'] as num).toDouble();
    final destLat = trip['destLat'] != null
        ? (trip['destLat'] as num).toDouble()
        : null;
    final destLng = trip['destLng'] != null
        ? (trip['destLng'] as num).toDouble()
        : null;

    final originPoint = LatLng(originLat, originLng);
    final destPoint = (destLat != null && destLng != null)
        ? LatLng(destLat, destLng)
        : null;

    // Rota 1 real OSRM (Rua por Rua): Do Motorista até o Passageiro (Azul)
    final routeToPassenger = _modalRouteToPassenger.isNotEmpty
        ? _modalRouteToPassenger
        : (_position != null ? [_position!, originPoint] : <LatLng>[]);

    // Rota 2 real OSRM (Rua por Rua): Da Origem ao Destino da Viagem (Verde)
    final routeTrip = _modalRouteTrip.isNotEmpty
        ? _modalRouteTrip
        : (destPoint != null ? [originPoint, destPoint] : <LatLng>[]);

    final distanceToPassengerKm = _position != null
        ? _haversineDistance(
            _position!.latitude,
            _position!.longitude,
            originLat,
            originLng,
          )
        : null;

    final tripDistanceKm = (destLat != null && destLng != null)
        ? _haversineDistance(originLat, originLng, destLat, destLng)
        : null;

    final totalDeslocamentoKm =
        (distanceToPassengerKm ?? 0) + (tripDistanceKm ?? 0);

    final vehicleType =
        (_profile?['vehicleType'] as String?)?.toLowerCase() ?? 'carro';
    final kmPerLiter = vehicleType.contains('moto') ? 35.0 : 12.0;
    final gasPricePerLiter = 5.80;
    final fuelCostEstimate = totalDeslocamentoKm > 0
        ? (totalDeslocamentoKm / kmPerLiter) * gasPricePerLiter
        : 0.0;

    final pricePerKm = (tripDistanceKm != null && tripDistanceKm > 0)
        ? (grossPrice / tripDistanceKm)
        : null;

    return Container(
      color: Theme.of(context).scaffoldBackgroundColor,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          // Cabeçalho de Alerta de Chamada
          Container(
            padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 14),
            color: BrandColors.primaryContainer,
            child: Row(
              children: [
                const Icon(Icons.notifications_active, color: Colors.white),
                const SizedBox(width: 8),
                Expanded(
                  child: Text(
                    'NOVA CORRIDA ENCONTRADA!',
                    style: Theme.of(context).textTheme.titleMedium?.copyWith(
                      color: Colors.white,
                      fontWeight: FontWeight.w900,
                      letterSpacing: 0.5,
                    ),
                  ),
                ),
                Text(
                  _money(netEarnings),
                  style: const TextStyle(
                    color: Colors.white,
                    fontSize: 20,
                    fontWeight: FontWeight.bold,
                  ),
                ),
              ],
            ),
          ),

          // Mapa com as 2 Rotas em Cores Diferentes (Azul: até o passageiro, Verde: corrida)
          SizedBox(
            height: 230,
            child: ClipRRect(
              child: OsmMap(
                controller: _mapController,
                initialCenter: originPoint,
                initialZoom: 14,
                myLocationEnabled: true,
                myLocation: _position,
                extraPolylines: [
                  if (routeToPassenger.isNotEmpty)
                    Polyline(
                      points: routeToPassenger,
                      strokeWidth: 5.5,
                      color: const Color(0xFF27AE60),
                    ),
                  if (routeTrip.isNotEmpty)
                    Polyline(
                      points: routeTrip,
                      strokeWidth: 4.0,
                      color: const Color(0xFF9C27B0).withValues(alpha: 0.45),
                    ),
                ],
                markers: [
                  osmPin(
                    point: originPoint,
                    icon: Icons.person_pin_circle,
                    color: Colors.blue,
                  ),
                  if (destPoint != null)
                    osmPin(
                      point: destPoint,
                      icon: Icons.flag,
                      color: Colors.red,
                    ),
                ],
              ),
            ),
          ),

          // Painel Detalhado de Valores e Métrica
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                // Resumo Financeiro
                Container(
                  padding: const EdgeInsets.all(12),
                  decoration: BoxDecoration(
                    color: Colors.green.shade50,
                    borderRadius: BorderRadius.circular(16),
                    border: Border.all(color: Colors.green.shade200),
                  ),
                  child: Row(
                    mainAxisAlignment: MainAxisAlignment.spaceBetween,
                    children: [
                      Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          const Text(
                            'Ganhos Líquidos',
                            style: TextStyle(fontSize: 12, color: Colors.grey),
                          ),
                          Text(
                            _money(netEarnings),
                            style: const TextStyle(
                              fontSize: 22,
                              fontWeight: FontWeight.bold,
                              color: Colors.green,
                            ),
                          ),
                        ],
                      ),
                      Column(
                        crossAxisAlignment: CrossAxisAlignment.end,
                        children: [
                          Text(
                            'Total cliente: ${_money(grossPrice)}',
                            style: const TextStyle(
                              fontSize: 12,
                              fontWeight: FontWeight.w600,
                            ),
                          ),
                          Text(
                            'Taxa app: -${_money(platformFee)}',
                            style: const TextStyle(
                              fontSize: 11,
                              color: Colors.redAccent,
                            ),
                          ),
                        ],
                      ),
                    ],
                  ),
                ),
                const SizedBox(height: 10),

                // Chips de Distâncias (Busca + Percurso Total + Deslocamento Total)
                Row(
                  children: [
                    if (distanceToPassengerKm != null)
                      Expanded(
                        child: _metricChip(
                          icon: Icons.navigation,
                          label: 'Busca passageiro',
                          value:
                              '${distanceToPassengerKm.toStringAsFixed(1)} km',
                        ),
                      ),
                    if (tripDistanceKm != null) ...[
                      const SizedBox(width: 8),
                      Expanded(
                        child: _metricChip(
                          icon: Icons.route,
                          label: 'Percurso viagem',
                          value: '${tripDistanceKm.toStringAsFixed(1)} km',
                        ),
                      ),
                    ],
                  ],
                ),
                const SizedBox(height: 8),

                // Preço real por km e Custo estimado de combustível em par
                Row(
                  children: [
                    if (pricePerKm != null)
                      Expanded(
                        child: _metricChip(
                          icon: Icons.attach_money,
                          label: 'Preço real por km',
                          value: 'R\$ ${pricePerKm.toStringAsFixed(2)}/km',
                        ),
                      ),
                    const SizedBox(width: 8),
                    Expanded(
                      child: _metricChip(
                        icon: Icons.local_gas_station,
                        label: 'Est. Combustível',
                        value: fuelCostEstimate > 0
                            ? _money(fuelCostEstimate)
                            : 'R\$ 0,00',
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 12),

                // Origem e Destino
                Text(
                  '📍 Origem: ${trip['originAddress']}',
                  style: const TextStyle(
                    fontSize: 13,
                    fontWeight: FontWeight.w600,
                  ),
                  maxLines: 2,
                  overflow: TextOverflow.ellipsis,
                ),
                const SizedBox(height: 4),
                Text(
                  '🏁 Destino: ${trip['destAddress'] ?? 'Não informado'}',
                  style: const TextStyle(
                    fontSize: 13,
                    fontWeight: FontWeight.w600,
                  ),
                  maxLines: 2,
                  overflow: TextOverflow.ellipsis,
                ),
                const SizedBox(height: 16),

                // BOTÕES: ACEITAR (Grande) vs RECUSAR (Pequeno)
                Row(
                  children: [
                    // Botão Recusar Pequeno (Secundário/Neutro)
                    SizedBox(
                      width: 110,
                      height: 54,
                      child: OutlinedButton(
                        onPressed: _busy
                            ? null
                            : () => _action(() async {
                                await _api.request(
                                  'POST',
                                  '/services/offers/${offer['offerId']}/decline',
                                );
                              }),
                        style: OutlinedButton.styleFrom(
                          padding: const EdgeInsets.symmetric(horizontal: 4),
                          foregroundColor: Colors.red.shade700,
                          side: BorderSide(color: Colors.red.shade200),
                          shape: RoundedRectangleBorder(
                            borderRadius: BorderRadius.circular(16),
                          ),
                        ),
                        child: const FittedBox(
                          fit: BoxFit.scaleDown,
                          child: Text(
                            'Recusar',
                            style: TextStyle(
                              fontWeight: FontWeight.bold,
                              fontSize: 15,
                            ),
                          ),
                        ),
                      ),
                    ),
                    const SizedBox(width: 12),

                    // Botão Aceitar Grande (Destaque Principal)
                    Expanded(
                      child: SizedBox(
                        height: 54,
                        child: FilledButton.icon(
                          onPressed: _busy
                              ? null
                              : () => _action(() async {
                                  await _api.request(
                                    'POST',
                                    '/services/offers/${offer['offerId']}/accept-provider',
                                  );
                                }),
                          icon: const Icon(
                            Icons.check_circle_outline,
                            size: 22,
                          ),
                          label: const FittedBox(
                            fit: BoxFit.scaleDown,
                            child: Text(
                              'ACEITAR VIAGEM',
                              style: TextStyle(
                                fontSize: 15,
                                fontWeight: FontWeight.w900,
                              ),
                            ),
                          ),
                          style: FilledButton.styleFrom(
                            backgroundColor: Colors.green.shade600,
                            foregroundColor: Colors.white,
                            shape: RoundedRectangleBorder(
                              borderRadius: BorderRadius.circular(16),
                            ),
                            elevation: 4,
                          ),
                        ),
                      ),
                    ),
                  ],
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }

  List<Marker> _tripMarkers(Map<String, dynamic> trip) => [
    osmPin(
      point: LatLng(
        (trip['originLat'] as num).toDouble(),
        (trip['originLng'] as num).toDouble(),
      ),
      icon: Icons.trip_origin,
      color: Colors.green,
    ),
    if (trip['destLat'] != null && trip['destLng'] != null)
      osmPin(
        point: LatLng(
          (trip['destLat'] as num).toDouble(),
          (trip['destLng'] as num).toDouble(),
        ),
        icon: Icons.location_on,
        color: Colors.red,
      ),
  ];

  Widget _tripCard(Map<String, dynamic> offer) {
    final trip = Map<String, dynamic>.from(offer['service'] as Map);
    final status = trip['status'];
    final pending = offer['status'] == 'PENDING';
    final next = switch (status) {
      'ACCEPTED' => 'ARRIVED',
      'ARRIVED' => 'IN_PROGRESS',
      'IN_PROGRESS' => 'COMPLETED',
      _ => null,
    };
    final label = switch (status) {
      'ACCEPTED' => 'Cheguei na origem',
      'ARRIVED' => 'Iniciar viagem',
      'IN_PROGRESS' => 'Finalizar viagem',
      _ => '',
    };

    // Cálculos detalhados Uber/99
    final grossPrice = (num.tryParse('${offer['price']}') ?? 0).toDouble();
    final platformFee = grossPrice * 0.025; // 2.5% da plataforma
    final netEarnings = grossPrice - platformFee;

    // Distâncias
    final originLat = (trip['originLat'] as num).toDouble();
    final originLng = (trip['originLng'] as num).toDouble();
    final destLat = trip['destLat'] != null
        ? (trip['destLat'] as num).toDouble()
        : null;
    final destLng = trip['destLng'] != null
        ? (trip['destLng'] as num).toDouble()
        : null;

    final distanceToPassengerKm = _position != null
        ? _haversineDistance(
            _position!.latitude,
            _position!.longitude,
            originLat,
            originLng,
          )
        : null;

    final tripDistanceKm = (destLat != null && destLng != null)
        ? _haversineDistance(originLat, originLng, destLat, destLng)
        : null;

    final pricePerKm = (tripDistanceKm != null && tripDistanceKm > 0)
        ? (grossPrice / tripDistanceKm)
        : null;

    final estimatedDurationMin = (tripDistanceKm != null)
        ? (tripDistanceKm / 30.0) * 60.0
        : null;

    return Padding(
      padding: const EdgeInsets.only(bottom: 16),
      child: SoftCard(
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Row(
              mainAxisAlignment: MainAxisAlignment.spaceBetween,
              children: [
                Text(
                  pending ? 'Nova solicitação' : _status(status),
                  style: Theme.of(
                    context,
                  ).textTheme.titleLarge?.copyWith(fontWeight: FontWeight.bold),
                ),
                Flexible(
                  child: Container(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 10,
                      vertical: 4,
                    ),
                    decoration: BoxDecoration(
                      color: Colors.green.shade100,
                      borderRadius: BorderRadius.circular(12),
                    ),
                    child: Text(
                      'Seu ganho: ${_money(netEarnings)}',
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                        color: Colors.green.shade900,
                        fontWeight: FontWeight.bold,
                        fontSize: 13,
                      ),
                    ),
                  ),
                ),
              ],
            ),
            const SizedBox(height: 12),
            // Resumo financeiro transparente estilo Uber/99
            Container(
              padding: const EdgeInsets.all(12),
              decoration: BoxDecoration(
                color: Theme.of(
                  context,
                ).colorScheme.surfaceContainerHighest.withValues(alpha: 0.5),
                borderRadius: BorderRadius.circular(16),
              ),
              child: Column(
                children: [
                  Row(
                    mainAxisAlignment: MainAxisAlignment.spaceBetween,
                    children: [
                      const Text(
                        'Valor total pago pelo cliente:',
                        style: TextStyle(fontSize: 13),
                      ),
                      Text(
                        _money(grossPrice),
                        style: const TextStyle(
                          fontWeight: FontWeight.bold,
                          fontSize: 15,
                        ),
                      ),
                    ],
                  ),
                  const Divider(height: 12),
                  Row(
                    mainAxisAlignment: MainAxisAlignment.spaceBetween,
                    children: [
                      const Text(
                        'Taxa da plataforma (2,5%):',
                        style: TextStyle(fontSize: 12, color: Colors.grey),
                      ),
                      Text(
                        '- ${_money(platformFee)}',
                        style: const TextStyle(
                          color: Colors.redAccent,
                          fontSize: 13,
                          fontWeight: FontWeight.w600,
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 4),
                  Row(
                    mainAxisAlignment: MainAxisAlignment.spaceBetween,
                    children: [
                      const Text(
                        'Lucro líquido para você:',
                        style: TextStyle(
                          fontSize: 13,
                          fontWeight: FontWeight.bold,
                        ),
                      ),
                      Text(
                        _money(netEarnings),
                        style: const TextStyle(
                          color: Colors.green,
                          fontWeight: FontWeight.bold,
                          fontSize: 16,
                        ),
                      ),
                    ],
                  ),
                ],
              ),
            ),
            const SizedBox(height: 14),

            // Métricas de Rota e Distância
            Row(
              children: [
                if (distanceToPassengerKm != null)
                  Expanded(
                    child: _metricChip(
                      icon: Icons.navigation_outlined,
                      label: 'Até o passageiro',
                      value: '${distanceToPassengerKm.toStringAsFixed(1)} km',
                    ),
                  ),
                if (tripDistanceKm != null) ...[
                  const SizedBox(width: 8),
                  Expanded(
                    child: _metricChip(
                      icon: Icons.route,
                      label: 'Percurso total',
                      value: '${tripDistanceKm.toStringAsFixed(1)} km',
                    ),
                  ),
                ],
              ],
            ),
            if (pricePerKm != null || estimatedDurationMin != null) ...[
              const SizedBox(height: 8),
              Row(
                children: [
                  if (pricePerKm != null)
                    Expanded(
                      child: _metricChip(
                        icon: Icons.attach_money,
                        label: 'Preço real por km',
                        value: 'R\$ ${pricePerKm.toStringAsFixed(2)}/km',
                      ),
                    ),
                  if (estimatedDurationMin != null) ...[
                    const SizedBox(width: 8),
                    Expanded(
                      child: _metricChip(
                        icon: Icons.access_time,
                        label: 'Tempo estimado',
                        value: '~${estimatedDurationMin.ceil()} min',
                      ),
                    ),
                  ],
                ],
              ),
            ],
            const SizedBox(height: 14),

            // Origem e Destino
            Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                const Icon(Icons.circle, color: Colors.green, size: 14),
                const SizedBox(width: 8),
                Expanded(
                  child: Text(
                    'Origem: ${trip['originAddress']}',
                    style: const TextStyle(
                      fontSize: 13,
                      fontWeight: FontWeight.w500,
                    ),
                  ),
                ),
              ],
            ),
            const SizedBox(height: 8),
            Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                const Icon(Icons.location_on, color: Colors.red, size: 16),
                const SizedBox(width: 8),
                Expanded(
                  child: Text(
                    'Destino: ${trip['destAddress'] ?? 'Não informado'}',
                    style: const TextStyle(
                      fontSize: 13,
                      fontWeight: FontWeight.w500,
                    ),
                  ),
                ),
              ],
            ),
            const SizedBox(height: 16),

            if (pending)
              FilledButton(
                onPressed: _busy
                    ? null
                    : () => _action(() async {
                        await _api.request(
                          'POST',
                          '/services/offers/${offer['offerId']}/accept-provider',
                        );
                      }),
                child: const Text('Aceitar viagem'),
              ),
            if (next != null) ...[
              if (kDebugMode) OutlinedButton.icon(
                onPressed: () => _chooseNavigationApp(),
                icon: const Icon(Icons.settings_rounded),
                label: const Text('Escolher navegador'),
                style: OutlinedButton.styleFrom(minimumSize: const Size.fromHeight(46)),
              ),
              const SizedBox(height: 8),
              FilledButton.icon(
                onPressed: () => _navigateTo(
                  latitude: (status == 'ACCEPTED' || status == 'ARRIVED')
                      ? originLat : (destLat ?? originLat),
                  longitude: (status == 'ACCEPTED' || status == 'ARRIVED')
                      ? originLng : (destLng ?? originLng),
                  label: (status == 'ACCEPTED' || status == 'ARRIVED')
                      ? (trip['originAddress'] as String) : (trip['destAddress'] as String? ?? 'Destino'),
                ),
                icon: const Icon(Icons.navigation_rounded),
                label: const Text('Navegar para o destino'),
              ),
              const SizedBox(height: 8),
              OutlinedButton.icon(
                onPressed: _simulatingGps
                    ? null
                    : () {
                        final tLat = (status == 'ACCEPTED' || status == 'ARRIVED')
                            ? originLat
                            : (destLat ?? originLat);
                        final tLng = (status == 'ACCEPTED' || status == 'ARRIVED')
                            ? originLng
                            : (destLng ?? originLng);
                        _startGpsSimulation(tLat, tLng, trip['id'] as String, next);
                      },
                icon: Icon(_simulatingGps
                    ? Icons.directions_run_rounded
                    : Icons.navigation_rounded),
                label: Text(_simulatingGps
                    ? 'Simulando movimento GPS...'
                    : 'Simular Trajeto no Mapa'),
                style: OutlinedButton.styleFrom(
                  minimumSize: const Size.fromHeight(46),
                  foregroundColor: Colors.blue.shade800,
                  side: BorderSide(color: Colors.blue.shade300),
                ),
              ),
              const SizedBox(height: 8),
              FilledButton(
                onPressed: _busy
                    ? null
                    : () => _action(() async {
                        await _api.request(
                          'POST',
                          '/services/${trip['id']}/status',
                          {'status': next},
                        );
                      }),
                child: Text(label),
              ),
            ],
            if (status == 'COMPLETED' && trip['paymentStatus'] != 'PAID')
              FilledButton(
                onPressed: _busy
                    ? null
                    : () async {
                        final yes = await showDialog<bool>(
                          context: context,
                          builder: (ctx) => AlertDialog(
                            title: const Text('Recebeu o pagamento?'),
                            content: Text(
                              'Confirme apenas após receber ${_money(offer['price'])} em dinheiro.',
                            ),
                            actions: [
                              TextButton(
                                onPressed: () => Navigator.pop(ctx, false),
                                child: const Text('Ainda não'),
                              ),
                              FilledButton(
                                onPressed: () => Navigator.pop(ctx, true),
                                child: const Text('Recebi'),
                              ),
                            ],
                          ),
                        );
                        if (yes == true && mounted) {
                          await _action(() async {
                            await _api.request(
                              'POST',
                              '/services/${trip['id']}/payment',
                              {'method': 'CASH'},
                            );
                          });
                        }
                      },
                child: const Text('Confirmar dinheiro recebido'),
              ),
          ],
        ),
      ),
    );
  }

  Widget _metricChip({
    required IconData icon,
    required String label,
    required String value,
  }) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
      decoration: BoxDecoration(
        color: BrandColors.surfaceLow,
        borderRadius: BorderRadius.circular(12),
      ),
      child: Row(
        children: [
          Icon(icon, size: 16, color: BrandColors.primary),
          const SizedBox(width: 6),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  label,
                  style: const TextStyle(
                    fontSize: 10,
                    color: BrandColors.muted,
                  ),
                ),
                Text(
                  value,
                  style: const TextStyle(
                    fontSize: 12,
                    fontWeight: FontWeight.bold,
                    color: BrandColors.ink,
                  ),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }

  List<Widget> _wallet() => [
    SoftCard(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          const Text('Recebido em dinheiro'),
          Text(
            _money(_earnings['received']),
            style: Theme.of(context).textTheme.headlineLarge,
          ),
          const SizedBox(height: 16),
          Text('A confirmar: ${_money(_earnings['pending'])}'),
          Text('Viagens concluídas: ${_earnings['completedTrips'] ?? 0}'),
          const SizedBox(height: 12),
          const Text(
            'Total de todas as viagens. O pagamento é feito diretamente pelo passageiro em dinheiro.',
          ),
        ],
      ),
    ),
    const SizedBox(height: 16),
    OutlinedButton(
      onPressed: () => context.go('/provider/activity'),
      child: const Text('Ver viagens'),
    ),
  ];

  List<Widget> _activity() => [
    const Text(
      'Últimas 50 viagens',
      style: TextStyle(fontSize: 20, fontWeight: FontWeight.bold),
    ),
    const SizedBox(height: 12),
    if (_history.isEmpty) const Text('Você ainda não tem viagens.'),
    ..._history.map(
      (trip) => Card(
        child: ListTile(
          title: Text(_status(trip['status'])),
          subtitle: Text(
            '${trip['originAddress']} → ${trip['destAddress'] ?? 'Não informado'}\n${_date(trip['createdAt'])} • ${trip['paymentStatus'] == 'PAID' ? 'Pago' : 'Não recebido'}',
          ),
          trailing: Text(_money(trip['agreedPrice'])),
          onTap: () => showModalBottomSheet(
            context: context,
            isScrollControlled: true,
            builder: (ctx) => SafeArea(
              child: Padding(
                padding: const EdgeInsets.all(24),
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    Text(
                      _status(trip['status']),
                      style: Theme.of(ctx).textTheme.titleLarge,
                    ),
                    const SizedBox(height: 12),
                    Text('Origem: ${trip['originAddress']}'),
                    Text('Destino: ${trip['destAddress'] ?? 'Não informado'}'),
                    Text('Valor combinado: ${_money(trip['agreedPrice'])}'),
                    Text(
                      'Pagamento: ${trip['paymentStatus'] == 'PAID' ? 'Recebido' : 'Não recebido'}',
                    ),
                    if ([
                          'ACCEPTED',
                          'ARRIVED',
                          'IN_PROGRESS',
                          'COMPLETED',
                        ].contains(trip['status']) &&
                        trip['paymentStatus'] != 'PAID')
                      TextButton(
                        onPressed: () {
                          Navigator.pop(ctx);
                          context.go('/provider/home');
                        },
                        child: const Text('Abrir no radar'),
                      ),
                  ],
                ),
              ),
            ),
          ),
        ),
      ),
    ),
  ];

  String _date(dynamic raw) {
    final date = DateTime.tryParse('$raw')?.toLocal();
    return date == null
        ? ''
        : '${date.day.toString().padLeft(2, '0')}/${date.month.toString().padLeft(2, '0')}/${date.year}';
  }

  List<Widget> _settings() => [
    SoftCard(
      child: Material(
        color: Colors.transparent,
        child: Column(
          children: [
            ListTile(
              leading: const Icon(Icons.person_outline),
              title: const Text('Perfil e veículo'),
              subtitle: Text(
                [
                  _profile?['vehicleModel'],
                  _profile?['vehiclePlate'],
                ].whereType<String>().join(' • '),
              ),
              trailing: const Icon(Icons.chevron_right),
              onTap: () =>
                  context.push('/provider/profile').then((_) => _refresh()),
            ),
            ListTile(
              leading: const Icon(Icons.verified_user_outlined),
              title: const Text('Documentos e verificação'),
              trailing: const Icon(Icons.chevron_right),
              onTap: () => context.push('/provider/verification'),
            ),
            ListTile(
              leading: const Icon(Icons.logout),
              title: const Text('Sair da conta'),
              onTap: _busy
                  ? null
                  : () => _action(() async {
                      if (_available)
                        await _api.request('PATCH', '/providers/availability', {
                          'available': false,
                        });
                      if (mounted) await context.read<AuthProvider>().logout();
                    }),
            ),
          ],
        ),
      ),
    ),
  ];

  double _haversineDistance(
    double lat1,
    double lng1,
    double lat2,
    double lng2,
  ) {
    const earthRadiusKm = 6371.0;
    final dLat = (lat2 - lat1) * math.pi / 180;
    final dLng = (lng2 - lng1) * math.pi / 180;
    final a =
        math.sin(dLat / 2) * math.sin(dLat / 2) +
        math.cos(lat1 * math.pi / 180) *
            math.cos(lat2 * math.pi / 180) *
            math.sin(dLng / 2) *
            math.sin(dLng / 2);
    return 2 * earthRadiusKm * math.asin(math.sqrt(a));
  }
}
