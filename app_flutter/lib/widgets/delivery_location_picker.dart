import 'dart:async';

import 'package:flutter/material.dart';

import 'package:flowai/theme/app_appearance.dart';
import 'osm_map.dart';
import 'remote_asset_image.dart';

class DeliveryLocationSelection {
  const DeliveryLocationSelection({
    required this.position,
    required this.address,
  });

  final LatLng position;
  final String address;
}

class DeliveryLocationPickerDialog extends StatefulWidget {
  const DeliveryLocationPickerDialog({
    super.key,
    this.initialPosition,
    this.initialAddress,
    required this.reverseGeocode,
  });

  final LatLng? initialPosition;
  final String? initialAddress;
  final Future<String?> Function(LatLng position) reverseGeocode;

  @override
  State<DeliveryLocationPickerDialog> createState() =>
      _DeliveryLocationPickerDialogState();
}

class _DeliveryLocationPickerDialogState
    extends State<DeliveryLocationPickerDialog> {
  final MapController _mapController = MapController();
  LatLng? _selectedPosition;
  String? _selectedAddress;
  String? _addressError;
  LatLng? _pendingPosition;
  Timer? _reverseGeocodeDebounce;
  int _reverseGeocodeSequence = 0;
  bool _resolvingAddress = false;

  static const _defaultCenter = LatLng(-5.5266, -47.4777);

  @override
  void initState() {
    super.initState();
    _selectedPosition = widget.initialPosition ?? _defaultCenter;
    final initialAddress = widget.initialAddress?.trim();
    _selectedAddress = initialAddress?.isNotEmpty == true
        ? initialAddress
        : null;
    if (_selectedAddress == null) {
      _resolvingAddress = true;
      final sequence = ++_reverseGeocodeSequence;
      WidgetsBinding.instance.addPostFrameCallback((_) {
        final position = _selectedPosition;
        if (mounted && position != null) {
          unawaited(_resolveAddress(position, sequence));
        }
      });
    }
  }

  @override
  void dispose() {
    _reverseGeocodeDebounce?.cancel();
    _mapController.dispose();
    super.dispose();
  }

  void _onMapCenterChanged(LatLng position) {
    _pendingPosition = position;
    final sequence = ++_reverseGeocodeSequence;
    _reverseGeocodeDebounce?.cancel();
    if (!_resolvingAddress || _selectedAddress != null) {
      setState(() {
        _selectedPosition = null;
        _selectedAddress = null;
        _addressError = null;
        _resolvingAddress = true;
      });
    }
    _reverseGeocodeDebounce = Timer(const Duration(milliseconds: 500), () {
      unawaited(_resolveAddress(position, sequence));
    });
  }

  Future<void> _resolveAddress(LatLng position, int sequence) async {
    try {
      final address = await widget.reverseGeocode(position);
      if (address == null || address.trim().isEmpty) {
        throw StateError('Não foi possível identificar este endereço.');
      }
      if (!mounted || sequence != _reverseGeocodeSequence) return;
      setState(() {
        _selectedPosition = position;
        _selectedAddress = address.trim();
        _addressError = null;
        _resolvingAddress = false;
      });
    } catch (_) {
      if (!mounted || sequence != _reverseGeocodeSequence) return;
      setState(() {
        _selectedPosition = null;
        _selectedAddress = null;
        _addressError =
            'Não foi possível localizar o endereço. Mova o mapa e tente novamente.';
        _resolvingAddress = false;
      });
    }
  }

  void _retryAddressLookup() {
    final position =
        _pendingPosition ?? widget.initialPosition ?? _defaultCenter;
    final sequence = ++_reverseGeocodeSequence;
    setState(() {
      _addressError = null;
      _resolvingAddress = true;
    });
    unawaited(_resolveAddress(position, sequence));
  }

  @override
  Widget build(BuildContext context) {
    final size = MediaQuery.sizeOf(context);
    final dialogWidth = (size.width - 32).clamp(240.0, 560.0);
    final mapHeight = (size.height - 240).clamp(180.0, 480.0);
    final mapCenter = widget.initialPosition ?? _defaultCenter;
    final selectedPosition = _selectedPosition;
    return Dialog(
      insetPadding: const EdgeInsets.all(AppAppearance.spacing16),
      constraints: BoxConstraints(minWidth: dialogWidth, maxWidth: dialogWidth),
      child: SizedBox(
        width: dialogWidth,
        child: SingleChildScrollView(
          child: Padding(
            padding: const EdgeInsets.all(AppAppearance.spacing16),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Text(
                  'Local de entrega',
                  style: Theme.of(context).textTheme.titleLarge,
                ),
                const SizedBox(height: AppAppearance.layoutSize4),
                const Text('Mova o mapa para escolher o local de entrega.'),
                const SizedBox(height: AppAppearance.layoutSize12),
                SizedBox(
                  height: mapHeight,
                  child: ClipRRect(
                    borderRadius: BorderRadius.circular(
                      AppAppearance.radiusCardSmall,
                    ),
                    child: Stack(
                      alignment: Alignment.center,
                      children: [
                        OsmMap(
                          key: const ValueKey('delivery-location-picker-map'),
                          controller: _mapController,
                          initialCenter: mapCenter,
                          initialZoom: 16,
                          onTap: (point) {
                            _mapController.move(
                              point,
                              _mapController.camera.zoom,
                            );
                            _onMapCenterChanged(point);
                          },
                          onCenterChanged: _onMapCenterChanged,
                        ),
                        IgnorePointer(
                          child: Transform.translate(
                            offset: AppAppearance.layoutOffset0Minus18,
                            child: RemoteAssetImage(
                              assetPath: 'assets/icon/012-pointer-1.png',
                              key: const ValueKey('delivery-map-fixed-marker'),
                              width: AppAppearance.layoutSize40,
                              height: AppAppearance.layoutSize40,
                              excludeFromSemantics: true,
                            ),
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
                const SizedBox(height: AppAppearance.layoutSize8),
                Container(
                  key: const ValueKey('delivery-map-selected-address'),
                  constraints: const BoxConstraints(minHeight: 48),
                  padding: const EdgeInsets.symmetric(
                    horizontal: AppAppearance.spacing12,
                    vertical: AppAppearance.spacing8,
                  ),
                  decoration: BoxDecoration(
                    color: Theme.of(context).colorScheme.surfaceContainerLow,
                    borderRadius: BorderRadius.circular(
                      AppAppearance.radiusMedium,
                    ),
                  ),
                  child: Row(
                    children: [
                      if (_resolvingAddress)
                        const SizedBox(
                          width: AppAppearance.layoutSize18,
                          height: AppAppearance.layoutSize18,
                          child: CircularProgressIndicator(
                            strokeWidth: AppAppearance.layoutSize2,
                          ),
                        )
                      else
                        Icon(
                          _addressError == null
                              ? Icons.location_on_outlined
                              : Icons.location_off_outlined,
                          color: Theme.of(context).colorScheme.primary,
                          size: AppAppearance.layoutSize20,
                        ),
                      const SizedBox(width: AppAppearance.layoutSize8),
                      Expanded(
                        child: Text(
                          _selectedAddress ??
                              _addressError ??
                              'Localizando endereço...',
                          maxLines: 2,
                          overflow: TextOverflow.ellipsis,
                        ),
                      ),
                      if (_addressError != null)
                        IconButton(
                          tooltip: 'Tentar localizar endereço novamente',
                          onPressed: _retryAddressLookup,
                          icon: const Icon(Icons.refresh),
                        ),
                    ],
                  ),
                ),
                const SizedBox(height: AppAppearance.layoutSize8),
                Wrap(
                  alignment: WrapAlignment.end,
                  children: [
                    TextButton(
                      onPressed: () => Navigator.of(context).pop(),
                      child: const Text('Cancelar'),
                    ),
                    FilledButton.icon(
                      onPressed:
                          selectedPosition == null ||
                              _selectedAddress == null ||
                              _resolvingAddress
                          ? null
                          : () => Navigator.of(context).pop(
                              DeliveryLocationSelection(
                                position: selectedPosition,
                                address: _selectedAddress!,
                              ),
                            ),
                      icon: const Icon(Icons.check),
                      label: const Text('Usar este local'),
                    ),
                  ],
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}
