import 'dart:async';

import 'package:flutter/material.dart';

import '../../services/maps_service.dart';
import '../../theme/app_appearance.dart';
import '../../utils/address_format.dart';
import '../../utils/app_logger.dart';
import '../../widgets/google_street_view_embed.dart';
import '../../widgets/osm_map.dart';

class RideDestinationSelection {
  const RideDestinationSelection({
    required this.position,
    required this.address,
  });

  final LatLng position;
  final String address;
}

class ClientRideDestinationConfirmationScreen extends StatefulWidget {
  const ClientRideDestinationConfirmationScreen({
    super.key,
    this.origin,
    required this.destination,
    required this.mapsService,
  });

  final PlaceLocation? origin;
  final PlaceLocation destination;
  final MapsService mapsService;

  @override
  State<ClientRideDestinationConfirmationScreen> createState() =>
      _ClientRideDestinationConfirmationScreenState();
}

class _ClientRideDestinationConfirmationScreenState
    extends State<ClientRideDestinationConfirmationScreen> {
  final MapController _mapController = MapController();
  late LatLng _selectedPosition;
  String? _selectedAddress;
  String? _addressForDisplay;
  String? _selectedPlaceName;
  String? _businessType;
  bool _resolvingAddress = false;
  String? _addressError;
  Timer? _reverseGeocodeDebounce;
  int _reverseGeocodeSequence = 0;

  @override
  void initState() {
    super.initState();
    _selectedPosition = LatLng(widget.destination.lat, widget.destination.lng);
    _selectedAddress = widget.destination.formattedAddress;
    _addressForDisplay =
        widget.destination.addressForDisplay ??
        widget.destination.formattedAddress;
    _selectedPlaceName = widget.destination.placeName;
    _businessType = widget.destination.businessType;
    if (_selectedAddress == null || _selectedAddress!.isEmpty) {
      _resolveAddress(_selectedPosition);
    }
  }

  @override
  void dispose() {
    _reverseGeocodeDebounce?.cancel();
    _mapController.dispose();
    super.dispose();
  }

  void _onMapCenterChanged(LatLng position) {
    if (!mounted) return;
    _selectedPosition = position;
    final sequence = ++_reverseGeocodeSequence;
    setState(() {
      _selectedAddress = null;
      _addressForDisplay = null;
      _selectedPlaceName = null;
      _businessType = null;
      _addressError = null;
      _resolvingAddress = true;
    });
    _reverseGeocodeDebounce?.cancel();
    _reverseGeocodeDebounce = Timer(const Duration(milliseconds: 500), () {
      _resolveAddress(position, sequence);
    });
  }

  void _onMapTapped(LatLng point) {
    _mapController.move(point, _mapController.camera.zoom);
    _onMapCenterChanged(point);
  }

  Future<void> _resolveAddress(LatLng position, [int? sequence]) async {
    final seq = sequence ?? ++_reverseGeocodeSequence;
    try {
      final address = await widget.mapsService.reverseGeocode(
        position.latitude,
        position.longitude,
      );
      if (!mounted || seq != _reverseGeocodeSequence) return;
      final value = (address ?? '').trim();
      setState(() {
        _selectedAddress = value.isNotEmpty ? value : null;
        _addressForDisplay = value.isNotEmpty ? value : null;
        _addressError = value.isEmpty
            ? 'Não foi possível identificar o endereço neste ponto.'
            : null;
        _resolvingAddress = false;
      });
    } on Exception catch (error, stackTrace) {
      if (!mounted || seq != _reverseGeocodeSequence) return;
      AppLogger.warn(
        'RideDestinationConfirmation',
        'Falha no geocodamento reverso do destino.',
        error: error,
        stack: stackTrace,
      );
      setState(() {
        _selectedAddress = null;
        _addressForDisplay = null;
        _addressError =
            'Não foi possível localizar o endereço. Mova o mapa e tente novamente.';
        _resolvingAddress = false;
      });
    }
  }

  void _retryAddressLookup() {
    final sequence = ++_reverseGeocodeSequence;
    setState(() {
      _addressError = null;
      _resolvingAddress = true;
    });
    unawaited(_resolveAddress(_selectedPosition, sequence));
  }

  void _confirmDestination() {
    Navigator.of(context).pop(
      RideDestinationSelection(
        position: _selectedPosition,
        address: _selectedAddress ?? widget.destination.formattedAddress ?? '',
      ),
    );
  }

  Widget _buildAddressCard() {
    final placeName = _selectedPlaceName?.trim();
    final address = normalizeAddressText(
      _addressForDisplay ?? _selectedAddress,
      includePlaceName: false,
      includePostalCode: false,
      includeCity: true,
      fallbackCity: widget.destination.city,
    );
    final error = _addressError;
    return Container(
      width: double.infinity,
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
      decoration: BoxDecoration(
        color: error == null
            ? AppAppearance.positiveSurface
            : AppAppearance.errorSurface,
        borderRadius: BorderRadius.circular(12),
        border: error == null
            ? null
            : Border.all(color: AppAppearance.appRed.withValues(alpha: 0.5)),
      ),
      child: Column(
        mainAxisAlignment: MainAxisAlignment.center,
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          if (placeName != null && placeName.isNotEmpty)
            Padding(
              padding: const EdgeInsets.only(bottom: 2),
              child: Text(
                placeName,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: const TextStyle(
                  color: AppAppearance.ink,
                  fontSize: 17,
                  fontWeight: FontWeight.w700,
                ),
              ),
            ),
          Row(
            children: [
              Icon(
                error == null
                    ? _businessCategoryIcon(_businessType)
                    : Icons.location_off_outlined,
                color: error == null
                    ? AppAppearance.colorFF168A4A
                    : AppAppearance.appRed,
                size: 20,
              ),
              const SizedBox(width: 8),
              Expanded(
                child: Text(
                  _resolvingAddress
                      ? 'Localizando endereço do ponto selecionado...'
                      : address.isNotEmpty
                      ? address
                      : error ?? 'Endereço indisponível',
                  maxLines: 2,
                  overflow: TextOverflow.ellipsis,
                  style: const TextStyle(
                    color: AppAppearance.ink,
                    fontSize: 13,
                    fontWeight: FontWeight.w600,
                  ),
                ),
              ),
              if (error != null)
                IconButton(
                  tooltip: 'Tentar localizar o endereço novamente',
                  onPressed: _retryAddressLookup,
                  icon: const Icon(Icons.refresh),
                ),
            ],
          ),
        ],
      ),
    );
  }

  IconData _businessCategoryIcon(String? category) {
    final value = (category ?? '').toLowerCase();
    if (value.contains('farm') || value.contains('medic')) {
      return Icons.medication_outlined;
    }
    if (value.contains('restaurante') || value.contains('comida')) {
      return Icons.restaurant_outlined;
    }
    if (value.contains('posto') || value.contains('combust')) {
      return Icons.local_gas_station_outlined;
    }
    if (value.contains('hotel')) return Icons.hotel_outlined;
    if (value.contains('academia')) return Icons.fitness_center_outlined;
    if (value.contains('mercado') || value.contains('comércio')) {
      return Icons.store_outlined;
    }
    if (value.contains('clínica')) return Icons.medical_services_outlined;
    if (value.isNotEmpty) return Icons.storefront_outlined;
    return Icons.location_on_outlined;
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        title: const Text('Confirmar destino da corrida'),
        leading: IconButton(
          tooltip: 'Voltar',
          icon: const Icon(Icons.arrow_back_rounded),
          onPressed: () => Navigator.of(context).pop(),
        ),
      ),
      body: Column(
        children: [
          Expanded(flex: 1, child: _buildAddressCard()),
          Expanded(
            flex: 3,
            child: Stack(
              children: [
                OsmMap(
                  controller: _mapController,
                  initialCenter: _selectedPosition,
                  initialZoom: 19,
                  pitch: 0,
                  showTiles: true,
                  showZoomControls: true,
                  markers: [
                    Marker(
                      point: _selectedPosition,
                      width: 52,
                      height: 58,
                      alignment: Alignment.bottomCenter,
                      child: Image.asset(
                        'assets/icon/icone2/drop_pin.webp',
                        width: 52,
                        height: 58,
                        fit: BoxFit.contain,
                      ),
                    ),
                  ],
                  onTap: _onMapTapped,
                  onCenterChanged: _onMapCenterChanged,
                ),
                Positioned(
                  top: 8,
                  right: 8,
                  child: IgnorePointer(
                    child: Transform.translate(
                      offset: const Offset(0, -29),
                      child: Container(
                        width: 52,
                        height: 58,
                        decoration: BoxDecoration(
                          color: AppAppearance.surface,
                          shape: BoxShape.circle,
                        ),
                        child: const Center(
                          child: Icon(
                            Icons.location_on_rounded,
                            color: AppAppearance.appRed,
                            size: 24,
                          ),
                        ),
                      ),
                    ),
                  ),
                ),
              ],
            ),
          ),
          Expanded(
            flex: 4,
            child: GoogleStreetViewEmbed(
              latitude: _selectedPosition.latitude,
              longitude: _selectedPosition.longitude,
              unavailableMessage: 'Street View não disponível para este local.',
            ),
          ),
          Expanded(
            flex: 2,
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 8),
              child: SizedBox(
                width: double.infinity,
                child: FilledButton(
                  onPressed: _confirmDestination,
                  child: const Row(
                    mainAxisAlignment: MainAxisAlignment.center,
                    children: [
                      Icon(Icons.check_circle_outlined, size: 20),
                      SizedBox(width: 8),
                      Text('Confirmar local no mapa'),
                    ],
                  ),
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }
}
