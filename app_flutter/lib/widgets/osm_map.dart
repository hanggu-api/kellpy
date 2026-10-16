import 'dart:math' as math;

import 'package:flutter/material.dart';

import 'package:flutter_map/flutter_map.dart';
import 'package:latlong2/latlong.dart';

import '../constants/api_config.dart';
import 'mapbox_map_widget_types.dart';

export 'package:flutter_map/flutter_map.dart'
    show MapController, Marker, Polyline;
export 'package:latlong2/latlong.dart' show LatLng;
export 'mapbox_map_widget_types.dart'
    show MapboxMarker, MapboxRouteLine, MapboxVehicleMarker;

/// Enquadra todos os pontos importantes sem deixar origem ou destino fora da
/// viewport. O try/catch cobre a primeira montagem, quando o mapa ainda não
/// recebeu dimensões do layout.
void fitMapToPoints(
  MapController controller,
  Iterable<LatLng> points, {
  EdgeInsets padding = const EdgeInsets.all(56),
  double maxZoom = 16,
}) {
  final visiblePoints = points.toList(growable: false);
  if (visiblePoints.length < 2) return;
  WidgetsBinding.instance.addPostFrameCallback((_) {
    // O callback de frame pode ser executado antes de todos os descendentes
    // terminarem o layout. Aguarde o próximo ciclo para que o MapInteractive-
    // Viewer não receba setState durante o build.
    Future<void>.delayed(Duration.zero, () {
      try {
        controller.fitCamera(
          CameraFit.bounds(
            bounds: LatLngBounds.fromPoints(visiblePoints),
            padding: padding,
            maxZoom: maxZoom,
          ),
        );
      } catch (_) {
        // O mapa pode ainda estar montando ou ter sido desmontado.
      }
    });
  });
}

/// Mapa raster via `flutter_map`, com tiles Mapbox ou Carto.
class OsmMap extends StatefulWidget {
  final MapController controller;
  final LatLng initialCenter;
  final double initialZoom;
  final List<Marker> markers;
  final List<MapboxVehicleMarker> vehicleMarkers;
  final List<LatLng> routePoints;
  final Color routeColor;
  final double routeStrokeWidth;
  final void Function(LatLng point)? onTap;
  final bool myLocationEnabled;
  final LatLng? myLocation;
  final List<Polyline> extraPolylines;
  final VoidCallback? onUserInteraction;

  /// Inclinação da câmera em graus (0 = visão de cima / 2D).
  ///
  /// O `flutter_map` não tem pitch nativo (só rotação), então a inclinação é
  /// aplicada como projeção em perspectiva sobre a viewport — a borda
  /// superior (horizonte) encolhe e a inferior (primeiro plano) cresce,
  /// dando a leitura 3D de navegação. [_MapPitchView] compensa a projeção com
  /// escala/deslocamento para o mapa continuar cobrindo toda a área.
  final double pitch;

  /// Inclinação da câmera em graus (0 = visão de cima / 2D).
  ///
  /// O `flutter_map` não tem pitch nativo (só rotação), então a inclinação é
  /// aplicada como projeção em perspectiva sobre a viewport — a borda
  /// superior (horizonte) encolhe e a inferior (primeiro plano) cresce,
  /// dando a leitura 3D de navegação. [_MapPitchView] compensa a projeção com
  /// escala/deslocamento para o mapa continuar cobrindo toda a área.
  final double pitch;

  const OsmMap({
    super.key,
    required this.controller,
    required this.initialCenter,
    this.initialZoom = 15,
    this.markers = const [],
    this.vehicleMarkers = const [],
    this.routePoints = const [],
    this.extraPolylines = const [],
    this.routeColor = Colors.white,
    this.routeStrokeWidth = 5,
    this.onTap,
    this.myLocationEnabled = false,
    this.myLocation,
    this.pitch = 0.0,
    this.onUserInteraction,
  });

  @override
  State<OsmMap> createState() => _OsmMapState();
}

class _OsmMapState extends State<OsmMap> {
  // Keep options stable: flutter_map notifies its viewer when options change.
  late final MapOptions _mapOptions = MapOptions(
    initialCenter: widget.initialCenter,
    initialZoom: widget.initialZoom,
    maxZoom: 19,
    minZoom: 3,
    onTap: _handleTap,
    onPositionChanged: (_, hasGesture) {
      if (hasGesture) widget.onUserInteraction?.call();
    },
  );

  void _handleTap(TapPosition _, LatLng point) {
    widget.onTap?.call(point);
  }

  @override
  Widget build(BuildContext context) {
    final map = _buildMap();
    if (widget.pitch <= 0.5) return map;
    return _MapPitchView(pitch: widget.pitch, child: map);
  }

  /// Deriva a URL de tiles raster do estilo configurado em `ApiConfig`.
  ///
  /// `mapbox://styles/mapbox/light-v11` -> id `mapbox/light-v11`.
  /// Derivar daqui (e nao escrever `streets-v12` fixo) faz o `--dart-define
  /// =MAPBOX_STYLE` valer no mobile, igual ja valia no web.
  String _mapboxTileUrl(String token) {
    final styleId = ApiConfig.mapboxStyle.replaceFirst('mapbox://styles/', '');
    final id = styleId.isEmpty ? 'mapbox/light-v11' : styleId;
    return 'https://api.mapbox.com/styles/v1/$id'
        '/tiles/256/{z}/{x}/{y}@2x?access_token=$token';
  }

  Widget _buildMap() {
    // Estilo visual de alta resolução com fallback limpo (Mapbox ou OpenStreetMap)
    final token = ApiConfig.mapboxPublicToken;
    final bool useMapbox = ApiConfig.hasMapboxToken && token.length > 30;
    final tileUrl = useMapbox
        ? _mapboxTileUrl(token)
        // O endpoint oficial do OSM pode bloquear tráfego de emuladores.
        // Carto usa os mesmos dados do OSM e e' um fallback mais estavel.
        // O prefixo `rastertiles/` e' obrigatorio: sem ele o Carto devolve um
        // PNG de "API KEY REQUIRED" em vez do mapa. `light_all` e' cinza/branco
        // e casa com o estilo claro; `voyager` era colorido e destoava.
        : 'https://a.basemaps.cartocdn.com/rastertiles/light_all/{z}/{x}/{y}.png';

    return FlutterMap(
      mapController: widget.controller,
      options: _mapOptions,
      children: [
        // ── Tile Layer Elegante (Mapbox Streets com token, Carto Voyager HD de alta estética) ──
        TileLayer(
          urlTemplate: tileUrl,
          userAgentPackageName: 'com.velodireto.app',
          maxZoom: 19,
        ),

        // ── Polylines extra (tracking) ──
        if (widget.extraPolylines.isNotEmpty)
          PolylineLayer(polylines: widget.extraPolylines),

        // ── Rota principal ──
        if (widget.routePoints.length >= 2)
          PolylineLayer(
            polylines: [
              Polyline(
                points: widget.routePoints,
                color: widget.routeColor,
                strokeWidth: widget.routeStrokeWidth,
                borderColor: const Color(0xCC202124),
                borderStrokeWidth: (widget.routeStrokeWidth / 2.5).clamp(
                  1.0,
                  3.0,
                ),
              ),
            ],
          ),

        // ── Marcadores ──
        MarkerLayer(
          markers: [
            if (widget.myLocationEnabled && widget.myLocation != null)
              Marker(
                point: widget.myLocation!,
                width: 44,
                height: 52,
                alignment: Alignment.bottomCenter,
                child: Image.asset(
                  'assets/icon/drop_pin.png',
                  width: 44,
                  height: 52,
                  fit: BoxFit.contain,
                  semanticLabel: 'Sua localização',
                  errorBuilder: (_, _, _) => const Icon(
                    Icons.my_location_rounded,
                    color: Color(0xFF202124),
                    size: 28,
                  ),
                ),
              ),
            ...widget.markers,
            ...widget.vehicleMarkers.map(
              (vehicle) => Marker(
                point: vehicle.position is LatLng
                    ? vehicle.position as LatLng
                    : widget.initialCenter,
                width: vehicle.pulsing ? 68 : 42,
                height: vehicle.pulsing ? 68 : 42,
                child: vehicle.pulsing
                    ? _PulsingVehicle(assetPath: vehicle.assetPath)
                    : Image.asset(vehicle.assetPath, width: 36, height: 36),
              ),
            ),
          ],
        ),

        // ── Atribuição obrigatória ──
        RichAttributionWidget(
          attributions: [
            const TextSourceAttribution('© Mapbox'),
            const TextSourceAttribution('© OpenStreetMap contributors'),
          ],
        ),
      ],
    );
  }
}

class _PulsingVehicle extends StatefulWidget {
  final String assetPath;
  const _PulsingVehicle({required this.assetPath});

  @override
  State<_PulsingVehicle> createState() => _PulsingVehicleState();
}

class _PulsingVehicleState extends State<_PulsingVehicle>
    with SingleTickerProviderStateMixin {
  late final AnimationController _controller = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 1200),
  )..repeat(reverse: true);

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => AnimatedBuilder(
    animation: _controller,
    builder: (_, child) => Stack(
      alignment: Alignment.center,
      children: [
        Transform.scale(
          scale: .78 + (_controller.value * .34),
          child: Container(
            width: 48,
            height: 48,
            decoration: BoxDecoration(
              shape: BoxShape.circle,
              color: Colors.white.withValues(alpha: .85),
              border: Border.all(color: const Color(0xFF202124), width: 2),
            ),
          ),
        ),
        child!,
      ],
    ),
    child: Image.asset(widget.assetPath, width: 36, height: 36),
  );
}

/// Marcador de endereço no estilo Uber/99 (balão com texto de endereço + pino).
Marker osmRouteAddressPin({
  required LatLng point,
  required String label,
  required String addressText,
  required bool isOrigin,
  VoidCallback? onTap,
}) {
  return Marker(
    point: point,
    width: 220,
    height: 70,
    alignment: Alignment.topCenter,
    child: GestureDetector(
      onTap: onTap,
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          Container(
            padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
            decoration: BoxDecoration(
              color: Colors.white,
              borderRadius: BorderRadius.circular(10),
              boxShadow: const [
                BoxShadow(
                  color: Colors.black26,
                  blurRadius: 6,
                  offset: Offset(0, 3),
                ),
              ],
            ),
            child: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                Container(
                  width: 8,
                  height: 8,
                  decoration: BoxDecoration(
                    color: isOrigin ? Colors.black : Colors.black,
                    shape: isOrigin ? BoxShape.circle : BoxShape.rectangle,
                  ),
                ),
                const SizedBox(width: 8),
                Flexible(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Text(
                        '$label ',
                        style: const TextStyle(
                          fontSize: 10,
                          fontWeight: FontWeight.w600,
                          color: Colors.black54,
                        ),
                      ),
                      Text(
                        addressText,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: const TextStyle(
                          fontSize: 12,
                          fontWeight: FontWeight.w800,
                          color: Colors.black,
                        ),
                      ),
                    ],
                  ),
                ),
                const SizedBox(width: 4),
                const Icon(
                  Icons.chevron_right_rounded,
                  size: 16,
                  color: Colors.black87,
                ),
              ],
            ),
          ),
          const SizedBox(height: 2),
          Container(
            width: 12,
            height: 12,
            decoration: BoxDecoration(
              color: isOrigin ? Colors.black : Colors.black,
              shape: isOrigin ? BoxShape.circle : BoxShape.rectangle,
              border: Border.all(color: Colors.white, width: 2),
              boxShadow: const [
                BoxShadow(color: Colors.black26, blurRadius: 4),
              ],
            ),
          ),
        ],
      ),
    ),
  );
}

/// Marcador simples com ícone Material.
Marker osmPin({
  required LatLng point,
  required IconData icon,
  required Color color,
  double size = 40,
}) {
  return Marker(
    point: point,
    width: size,
    height: size,
    child: color == Colors.white
        ? Container(
            decoration: BoxDecoration(
              color: Colors.white,
              shape: BoxShape.circle,
              border: Border.all(color: const Color(0xFF202124), width: 2),
              boxShadow: const [
                BoxShadow(color: Colors.black26, blurRadius: 4),
              ],
            ),
            child: Icon(
              icon,
              color: const Color(0xFF202124),
              size: size * 0.65,
            ),
          )
        : Icon(icon, color: color, size: size),
  );
}

/// Marcador de veiculo com imagem do asset (carro/moto).
/// No nativo vira anotação circular; na Web usa a imagem do asset.
Marker osmVehiclePin({
  required String id,
  required LatLng point,
  required String assetPath,
  double size = 34,
}) {
  return Marker(
    point: point,
    width: size,
    height: size,
    child: Image.asset(
      assetPath,
      width: size,
      height: size,
      errorBuilder: (context, error, stackTrace) => Icon(
        assetPath.contains('motorcycle')
            ? Icons.two_wheeler_rounded
            : Icons.directions_car_filled_rounded,
        color: const Color(0xFF252936),
        size: size,
      ),
    ),
  );
}

/// Ampliação que a inclinação [pitch] aplica ao mapa de altura [height]
/// (1.0 = visão 2D).
///
/// A perspectiva encolhe a borda superior, então o plano é ampliado para
/// continuar cobrindo toda a viewport. Quem enquadra rotas/marcadores deve
/// abrir o zoom na mesma proporção: `zoom - log2(fator)`.
double mapPitchZoomFactor({required double pitch, required double height}) {
  if (pitch <= 0.5) return 1.0;

  final theta = pitch.clamp(0.0, 65.0) * math.pi / 180.0;
  final sin = math.sin(theta);
  final cos = math.cos(theta);

  // "Câmera" a 1.8 alturas do plano: quanto maior a distância, mais suave a
  // perspectiva (e menor a escala extra necessária).
  final ratio = (height / 2) / (height * 1.8);

  var scale = 1 + sin * 0.5;
  for (var attempt = 0; attempt < 32; attempt++) {
    final near = 1 + sin * scale * ratio; // divisor da borda superior
    final far = 1 - sin * scale * ratio; // divisor da borda inferior
    if (far > 0.05) {
      final top = cos * scale / near;
      final bottom = cos * scale / far;
      // A borda superior precisa cobrir a largura e as duas bordas juntas
      // precisam cobrir a altura da viewport.
      if (scale / near >= 1.0 && top + bottom >= 2.0) break;
    }
    scale *= 1.05;
  }
  return scale;
}

/// Matriz de inclinação (pitch) aplicada ao mapa por [_MapPitchView].
///
/// Combina `translação · perspectiva · rotação(θ) · escala(k)`, com `k` vindo
/// de [mapPitchZoomFactor], em torno do centro da viewport de altura [height].
/// O deslocamento vertical ancora a borda superior do plano no topo da tela.
///
/// Exposta para testes — com `pitch` em 0 devolve a identidade.
Matrix4 mapPitchMatrix({required double pitch, required double height}) {
  // 2D puro: nada a projetar.
  if (pitch <= 0.5) return Matrix4.identity();

  final theta = pitch.clamp(0.0, 65.0) * math.pi / 180.0;
  final distance = height * 1.8;
  final ratio = (height / 2) / distance;
  final scale = mapPitchZoomFactor(pitch: pitch, height: height);

  // Borda superior projetada, em unidades de meia-altura (1 = borda da tela).
  final top = math.cos(theta) * scale / (1 + math.sin(theta) * scale * ratio);
  final dy = -(height / 2) * (1 - top);

  return Matrix4.identity()
    ..translateByDouble(0.0, dy, 0.0, 1.0)
    ..setEntry(3, 2, 1 / distance)
    ..rotateX(-theta)
    ..scaleByDouble(scale, scale, 1.0, 1.0);
}

/// Inclinação (pitch) 3D do mapa por projeção em perspectiva.
///
/// O `flutter_map` só desenha em visão de cima, então a inclinação é obtida
/// projetando a viewport em um plano inclinado: a borda superior (horizonte)
/// encolhe e a inferior (primeiro plano) cresce — a mesma leitura de câmera de
/// navegação do Uber/Google Maps.
///
/// A matriz aplicada é `translação · perspectiva · rotação(θ) · escala(k)`.
/// Como a projeção encolhe o topo, o plano precisaria de uma faixa vazia na
/// borda superior; por isso `k` é calculado como o menor valor que faz a
/// projeção cobrir 100% da viewport (largura na borda superior e altura
/// total), e o deslocamento vertical ancora a borda superior no topo da tela.
/// O excesso que sobra embaixo é recortado pelo [ClipRect].
class _MapPitchView extends StatelessWidget {
  const _MapPitchView({required this.pitch, required this.child});

  /// Inclinação em graus (0 = 2D, 90 = horizonte na altura do olho).
  final double pitch;
  final Widget child;

  @override
  Widget build(BuildContext context) {
    return LayoutBuilder(
      builder: (context, constraints) {
        final height = constraints.maxHeight;
        if (!constraints.hasBoundedHeight || height <= 1) return child;

        final matrix = mapPitchMatrix(pitch: pitch, height: height);

        return ClipRect(
          child: Transform(
            transform: matrix,
            alignment: Alignment.center,
            child: child,
          ),
        );
      },
    );
  }
}
