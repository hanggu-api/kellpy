import 'dart:async';

import 'package:flutter/material.dart';
import 'package:geolocator/geolocator.dart';
import 'package:provider/provider.dart';
import 'package:url_launcher/url_launcher.dart';

import '../constants/api_config.dart';
import '../models/store.dart';
import '../providers/auth_provider.dart';
import '../providers/service_provider.dart';
import '../services/store_service.dart';
import '../theme/app_appearance.dart';
import '../utils/app_logger.dart';
import '../utils/place_category_translation.dart';
import '../utils/store_category_images.dart';
import 'hours_section.dart';
import 'remote_asset_image.dart';

class StoreDirectoryCard extends StatefulWidget {
  const StoreDirectoryCard({
    super.key,
    required this.store,
    required this.onDetails,
    required this.onRequestCar,
    required this.onRequestMoto,
    this.storeService,
    this.originLat,
    this.originLng,
    this.now,
  });

  final StoreData store;
  final VoidCallback? onDetails;
  final VoidCallback? onRequestCar;
  final VoidCallback? onRequestMoto;
  final StoreService? storeService;
  final double? originLat;
  final double? originLng;
  final DateTime? now;

  @override
  State<StoreDirectoryCard> createState() => _StoreDirectoryCardState();
}

class _StoreDirectoryCardState extends State<StoreDirectoryCard> {
  static const _locationRefreshThresholdMeters = 500.0;

  Timer? _clockTimer;
  DateTime _now = DateTime.now();
  int _estimateGeneration = 0;
  bool _rideQuotesLoading = false;
  double? _carFare;
  double? _motoFare;
  int? _carDurationSeconds;
  bool _deliveryEstimateLoading = false;
  StoreDeliveryEstimate? _deliveryEstimate;
  bool _deliveryEstimateFailed = false;
  String? _sessionKey;
  bool _dependenciesInitialized = false;

  @override
  void initState() {
    super.initState();
    _now = widget.now ?? DateTime.now();
    if (widget.now == null && widget.store.openingHours.isNotEmpty) {
      _clockTimer = Timer.periodic(const Duration(minutes: 1), (_) {
        if (mounted) setState(() => _now = DateTime.now());
      });
    }
    WidgetsBinding.instance.addPostFrameCallback((_) {
      unawaited(_loadEstimates());
    });
  }

  @override
  void didUpdateWidget(covariant StoreDirectoryCard oldWidget) {
    super.didUpdateWidget(oldWidget);
    final oldLatitude = oldWidget.originLat;
    final oldLongitude = oldWidget.originLng;
    final latitude = widget.originLat;
    final longitude = widget.originLng;
    final oldHasOrigin = oldLatitude != null && oldLongitude != null;
    final hasOrigin = latitude != null && longitude != null;
    final originMoved =
        oldHasOrigin &&
        hasOrigin &&
        Geolocator.distanceBetween(
              oldLatitude,
              oldLongitude,
              latitude,
              longitude,
            ) >=
            _locationRefreshThresholdMeters;
    if (oldWidget.store.id != widget.store.id ||
        oldHasOrigin != hasOrigin ||
        originMoved) {
      unawaited(_loadEstimates());
    }
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    final user = Provider.of<AuthProvider?>(context);
    final sessionKey = '${user?.user?.id}:${user?.user?.role}';
    if (sessionKey == _sessionKey) return;
    _sessionKey = sessionKey;
    if (_dependenciesInitialized) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted) unawaited(_loadEstimates());
      });
    }
    _dependenciesInitialized = true;
  }

  @override
  void dispose() {
    _estimateGeneration++;
    _clockTimer?.cancel();
    super.dispose();
  }

  Future<void> _loadEstimates() async {
    final generation = ++_estimateGeneration;
    final auth = Provider.of<AuthProvider?>(context, listen: false);
    final service = Provider.of<ServiceProvider?>(context, listen: false);
    final latitude = widget.originLat;
    final longitude = widget.originLng;
    final storeService = widget.storeService;
    final destinationLatitude = widget.store.location.lat;
    final destinationLongitude = widget.store.location.lng;
    final hasLocation =
        latitude != null &&
        longitude != null &&
        destinationLatitude != null &&
        destinationLongitude != null &&
        latitude.isFinite &&
        longitude.isFinite &&
        destinationLatitude.isFinite &&
        destinationLongitude.isFinite &&
        latitude.abs() <= 90 &&
        longitude.abs() <= 180 &&
        destinationLatitude.abs() <= 90 &&
        destinationLongitude.abs() <= 180;
    final canQuoteRide =
        auth?.user?.role == 'CLIENT' && service != null && hasLocation;
    final canEstimateDelivery =
        canQuoteRide &&
        widget.store.deliveryEnabled &&
        widget.store.deliveryFeeMode == 'ABSORB_UP_TO_DISTANCE' &&
        storeService != null;

    if (!canQuoteRide) {
      if (!mounted) return;
      setState(() {
        _rideQuotesLoading = false;
        _carFare = null;
        _motoFare = null;
        _carDurationSeconds = null;
        _deliveryEstimateLoading = false;
        _deliveryEstimate = null;
        _deliveryEstimateFailed = false;
      });
      return;
    }

    setState(() {
      _rideQuotesLoading = true;
      _carFare = null;
      _motoFare = null;
      _carDurationSeconds = null;
      _deliveryEstimateLoading = canEstimateDelivery;
      _deliveryEstimate = null;
      _deliveryEstimateFailed = false;
    });

    final carQuote = _requestRideQuote(
      service: service,
      category: 'carro',
      latitude: latitude,
      longitude: longitude,
      destinationLatitude: destinationLatitude,
      destinationLongitude: destinationLongitude,
    );
    final motoQuote = _requestRideQuote(
      service: service,
      category: 'moto',
      latitude: latitude,
      longitude: longitude,
      destinationLatitude: destinationLatitude,
      destinationLongitude: destinationLongitude,
    );
    final deliveryEstimate = canEstimateDelivery
        ? _requestDeliveryEstimate(
            storeService,
            latitude: latitude,
            longitude: longitude,
          )
        : Future<StoreDeliveryEstimate?>.value();
    final rideQuotes = await Future.wait([carQuote, motoQuote]);
    final delivery = await deliveryEstimate;
    if (!mounted || generation != _estimateGeneration) return;

    setState(() {
      _carFare = rideQuotes[0]?.amount;
      _carDurationSeconds = rideQuotes[0]?.durationSeconds;
      _motoFare = rideQuotes[1]?.amount;
      _rideQuotesLoading = false;
      _deliveryEstimate = delivery;
      _deliveryEstimateLoading = false;
      _deliveryEstimateFailed = canEstimateDelivery && delivery == null;
    });
  }

  Future<_RideQuote?> _requestRideQuote({
    required ServiceProvider service,
    required String category,
    required double latitude,
    required double longitude,
    required double destinationLatitude,
    required double destinationLongitude,
  }) async {
    try {
      final quote = await service.quoteService(
        category: category,
        originAddress: 'Minha localização',
        originLat: latitude,
        originLng: longitude,
        destAddress: _storeAddress(widget.store),
        destLat: destinationLatitude,
        destLng: destinationLongitude,
        paymentMethod: 'CASH',
      );
      final amount = quote['amount'];
      if (amount is! num || !amount.isFinite || amount < 0) {
        throw const FormatException('A cotação da corrida não trouxe o valor.');
      }
      final durationSeconds = (quote['durationS'] as num?)?.toInt();
      return _RideQuote(
        amount: amount.toDouble(),
        durationSeconds: durationSeconds != null && durationSeconds > 0
            ? durationSeconds
            : null,
      );
    } catch (error, stack) {
      AppLogger.warn(
        'StoreDirectoryCard',
        'Não foi possível cotar corrida de $category para ${widget.store.slug}.',
        error: error,
        stack: stack,
      );
      return null;
    }
  }

  Future<StoreDeliveryEstimate?> _requestDeliveryEstimate(
    StoreService service, {
    required double latitude,
    required double longitude,
  }) async {
    try {
      return await service.estimateDelivery(
        slug: widget.store.slug,
        latitude: latitude,
        longitude: longitude,
      );
    } catch (error, stack) {
      AppLogger.warn(
        'StoreDirectoryCard',
        'Não foi possível estimar a entrega para ${widget.store.slug}.',
        error: error,
        stack: stack,
      );
      return null;
    }
  }

  @override
  Widget build(BuildContext context) {
    final store = widget.store;
    final imageAsset = storeCardImageAsset(store);
    final rawCategory = store.categoryName?.trim().isNotEmpty == true
        ? store.categoryName!.trim()
        : store.type;
    final category = translatePlaceCategory(rawCategory);
    final storePhotoUrl = store.heroImage?.trim().isNotEmpty == true
        ? store.heroImage
        : store.coverImage?.trim().isNotEmpty == true
        ? store.coverImage
        : null;
    final categoryImage =
        StoreCategoryImages.forCategory(rawCategory) ??
        StoreCategoryImages.forCategory(category);
    final location = [store.location.neighborhood, store.location.city]
        .whereType<String>()
        .map((part) => part.trim())
        .where((part) => part.isNotEmpty)
        .toSet()
        .join(' • ');
    final distance = store.distanceKm == null
        ? null
        : '${store.distanceKm!.toStringAsFixed(1).replaceAll('.', ',')} km';
    final hours = BusinessHoursSchedule.resolve(
      store.openingHours,
      now: widget.now ?? _now,
      fallbackOpenNow: null,
    );
    final hoursLabel = _openingLabel(hours);
    final statusColor = hours.isOpen == true
        ? AppAppearance.colorFF11663B
        : AppAppearance.error;
    final statusBackground = hours.isOpen == true
        ? AppAppearance.colorFFE4F8E9
        : AppAppearance.errorSurface;
    final deliveryFeeLabel = _deliveryFeeLabel(store);
    final carTime = _carDurationSeconds == null
        ? null
        : '${(_carDurationSeconds! / 60).ceil()} min de carro';

    return Card(
      margin: EdgeInsets.zero,
      color: AppAppearance.surface,
      clipBehavior: Clip.antiAlias,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(AppAppearance.radiusLarge),
        side: const BorderSide(color: AppAppearance.colorFFE7E3EB),
      ),
      child: InkWell(
        onTap: widget.onDetails,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            SizedBox(
              height: 190,
              child: Stack(
                fit: StackFit.expand,
                children: [
                  _StoreCardPhoto(
                    url: storePhotoUrl,
                    asset: imageAsset,
                    categoryImage: categoryImage,
                    fit: BoxFit.cover,
                    fallbackIcon: Icons.storefront_rounded,
                  ),
                  Positioned(
                    top: AppAppearance.spacing8,
                    right: AppAppearance.spacing8,
                    child: IconButton(
                      tooltip: 'Favoritos indisponíveis',
                      onPressed: () {
                        ScaffoldMessenger.of(context).showSnackBar(
                          const SnackBar(
                            content: Text(
                              'Favoritos de estabelecimentos ainda não estão disponíveis.',
                            ),
                          ),
                        );
                      },
                      icon: const Icon(Icons.favorite_border_rounded),
                      style: AppAppearance.iconButtonStyle(
                        foregroundColor: AppAppearance.colorFF3B3442,
                        backgroundColor: AppAppearance.colorDFFFFFFF,
                        fixedSize: const Size(
                          AppAppearance.layoutSize48,
                          AppAppearance.layoutSize48,
                        ),
                        minimumSize: const Size(
                          AppAppearance.layoutSize48,
                          AppAppearance.layoutSize48,
                        ),
                        padding: EdgeInsets.zero,
                      ),
                    ),
                  ),
                ],
              ),
            ),
            Padding(
              padding: const EdgeInsets.all(AppAppearance.spacing16),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Expanded(
                        child: Text(
                          store.name,
                          maxLines: 2,
                          overflow: TextOverflow.ellipsis,
                          style: const TextStyle(
                            color: AppAppearance.colorFF211A2B,
                            fontSize: AppAppearance.fontSizeHeadingSmall,
                            fontWeight: AppAppearance.fontWeightExtraBold,
                          ),
                        ),
                      ),
                      if (hoursLabel != null) ...[
                        const SizedBox(width: AppAppearance.layoutSize8),
                        _StoreStatusPill(
                          label: hoursLabel,
                          foregroundColor: statusColor,
                          backgroundColor: statusBackground,
                        ),
                      ],
                    ],
                  ),
                  if (category.isNotEmpty ||
                      distance != null ||
                      location.isNotEmpty) ...[
                    const SizedBox(height: AppAppearance.layoutSize4),
                    Wrap(
                      key: const ValueKey('store-directory-summary'),
                      crossAxisAlignment: WrapCrossAlignment.center,
                      spacing: AppAppearance.layoutSize10,
                      runSpacing: AppAppearance.layoutSize4,
                      children: [
                        if (category.isNotEmpty)
                          Text(
                            category,
                            key: const ValueKey('store-directory-category'),
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: const TextStyle(
                              color: AppAppearance.colorFF777180,
                              fontSize: AppAppearance.fontSizeBodyCompact,
                            ),
                          ),
                        if (distance != null)
                          _StoreMeta(
                            icon: Icons.location_on_rounded,
                            label: distance,
                            emphasized: true,
                          ),
                        if (location.isNotEmpty)
                          Text(
                            location,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: const TextStyle(
                              color: AppAppearance.colorFF777180,
                              fontSize: AppAppearance.fontSizeCaption,
                            ),
                          ),
                      ],
                    ),
                  ],
                  if ((store.ratingAvg != null && store.ratingCount > 0) ||
                      carTime != null) ...[
                    const SizedBox(height: AppAppearance.layoutSize8),
                    Wrap(
                      crossAxisAlignment: WrapCrossAlignment.center,
                      spacing: AppAppearance.layoutSize10,
                      runSpacing: AppAppearance.layoutSize4,
                      children: [
                        if (store.ratingAvg != null && store.ratingCount > 0)
                          _StoreMeta(
                            icon: Icons.star_rounded,
                            iconColor: AppAppearance.rideRatingStar,
                            label:
                                '${store.ratingAvg!.toStringAsFixed(1).replaceAll('.', ',')} '
                                '(${_reviewCountLabel(store.ratingCount)})',
                            emphasized: true,
                          ),
                        if (carTime != null)
                          _StoreMeta(
                            icon: Icons.access_time_rounded,
                            label: carTime,
                            emphasized: true,
                          ),
                      ],
                    ),
                  ],
                  const Padding(
                    padding: EdgeInsets.symmetric(
                      vertical: AppAppearance.spacing12,
                    ),
                    child: Divider(
                      height: 1,
                      color: AppAppearance.colorFFE7E3EB,
                    ),
                  ),
                  Wrap(
                    spacing: AppAppearance.layoutSize8,
                    runSpacing: AppAppearance.layoutSize8,
                    children: [
                      const _StoreFeaturePill(
                        icon: Icons.local_offer_outlined,
                        label: 'Ofertas',
                      ),
                      if (store.deliveryEnabled)
                        _StoreFeaturePill(
                          icon: Icons.delivery_dining_outlined,
                          label: 'Entrega · $deliveryFeeLabel',
                        ),
                      _StoreFeaturePill(
                        icon: store.bookingEnabled
                            ? Icons.calendar_month_outlined
                            : Icons.storefront_outlined,
                        label: store.bookingEnabled
                            ? 'Agendamento'
                            : 'Retirada',
                      ),
                    ],
                  ),
                  const SizedBox(height: AppAppearance.layoutSize12),
                  Row(
                    children: [
                      Expanded(
                        child: _StoreActionButton(
                          label: 'Ver detalhes',
                          semanticLabel: 'Ver detalhes de ${store.name}',
                          icon: const Icon(Icons.near_me_rounded),
                          onPressed: widget.onDetails,
                        ),
                      ),
                      const SizedBox(width: AppAppearance.layoutSize6),
                      Expanded(
                        child: _StoreActionButton(
                          label: _fareLabel(_carFare, _rideQuotesLoading),
                          semanticLabel:
                              'Pedir corrida de carro até ${store.name}'
                              '${_fareLabel(_carFare, _rideQuotesLoading) == '—' ? ', valor indisponível' : ', ${_fareLabel(_carFare, _rideQuotesLoading)}'}',
                          icon: const Icon(Icons.local_taxi_rounded),
                          onPressed: widget.onRequestCar,
                        ),
                      ),
                      const SizedBox(width: AppAppearance.layoutSize6),
                      Expanded(
                        child: _StoreActionButton(
                          label: _fareLabel(_motoFare, _rideQuotesLoading),
                          semanticLabel:
                              'Pedir corrida de moto até ${store.name}'
                              '${_fareLabel(_motoFare, _rideQuotesLoading) == '—' ? ', valor indisponível' : ', ${_fareLabel(_motoFare, _rideQuotesLoading)}'}',
                          icon: const Icon(Icons.two_wheeler_rounded),
                          onPressed: widget.onRequestMoto,
                        ),
                      ),
                    ],
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }

  String _deliveryFeeLabel(StoreData store) {
    if (store.deliveryFeeMode == 'FIXED') {
      final cents = store.deliveryFeeCents;
      if (cents <= 0) return 'Grátis';
      return _formatMoney(cents / 100);
    }
    if (_deliveryEstimateLoading) return 'calculando';
    if (_deliveryEstimate != null) {
      final cents = _deliveryEstimate!.deliveryFeeCents;
      if (cents <= 0) return 'Grátis';
      return _formatMoney(cents / 100);
    }
    if (_deliveryEstimateFailed) return 'indisponível';
    return 'varia por endereço';
  }

  static String _fareLabel(double? amount, bool loading) {
    if (loading) return '…';
    return amount == null ? '—' : _formatMoney(amount);
  }
}

class _RideQuote {
  const _RideQuote({required this.amount, this.durationSeconds});

  final double amount;
  final int? durationSeconds;
}

class _StoreStatusPill extends StatelessWidget {
  const _StoreStatusPill({
    required this.label,
    required this.foregroundColor,
    required this.backgroundColor,
  });

  final String label;
  final Color foregroundColor;
  final Color backgroundColor;

  @override
  Widget build(BuildContext context) => Container(
    padding: const EdgeInsets.symmetric(
      horizontal: AppAppearance.spacing10,
      vertical: AppAppearance.spacing7,
    ),
    decoration: BoxDecoration(
      color: backgroundColor,
      borderRadius: BorderRadius.circular(AppAppearance.radiusXLarge),
    ),
    child: Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        Icon(
          Icons.circle,
          size: AppAppearance.layoutSize8,
          color: foregroundColor,
        ),
        const SizedBox(width: AppAppearance.layoutSize5),
        Text(
          label,
          maxLines: 1,
          style: TextStyle(
            color: foregroundColor,
            fontSize: AppAppearance.fontSizeCaption,
            fontWeight: AppAppearance.fontWeightBold,
          ),
        ),
      ],
    ),
  );
}

class _StoreMeta extends StatelessWidget {
  const _StoreMeta({
    required this.icon,
    required this.label,
    this.iconColor = AppAppearance.colorFF777180,
    this.emphasized = false,
  });

  final IconData icon;
  final Color iconColor;
  final String label;
  final bool emphasized;

  @override
  Widget build(BuildContext context) => Row(
    mainAxisSize: MainAxisSize.min,
    children: [
      Icon(icon, size: AppAppearance.layoutSize18, color: iconColor),
      const SizedBox(width: AppAppearance.layoutSize4),
      Text(
        label,
        style: TextStyle(
          color: AppAppearance.colorFF3B3442,
          fontSize: AppAppearance.fontSizeBodyCompact,
          fontWeight: emphasized
              ? AppAppearance.fontWeightBold
              : AppAppearance.fontWeightRegular,
        ),
      ),
    ],
  );
}

class _StoreFeaturePill extends StatelessWidget {
  const _StoreFeaturePill({required this.icon, required this.label});

  final IconData icon;
  final String label;

  @override
  Widget build(BuildContext context) => Container(
    constraints: const BoxConstraints(minHeight: 40),
    padding: const EdgeInsets.symmetric(
      horizontal: AppAppearance.spacing12,
      vertical: AppAppearance.spacing8,
    ),
    decoration: BoxDecoration(
      color: AppAppearance.neutralSurface,
      borderRadius: BorderRadius.circular(AppAppearance.radiusXLarge),
    ),
    child: Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        Icon(icon, size: AppAppearance.layoutSize18),
        const SizedBox(width: AppAppearance.layoutSize5),
        Flexible(
          child: Text(
            label,
            style: const TextStyle(
              color: AppAppearance.colorFF211A2B,
              fontSize: AppAppearance.fontSizeBody,
              fontWeight: AppAppearance.fontWeightSemiBold,
            ),
          ),
        ),
      ],
    ),
  );
}

class _StoreActionButton extends StatelessWidget {
  const _StoreActionButton({
    required this.label,
    required this.semanticLabel,
    required this.icon,
    required this.onPressed,
  });

  final String label;
  final String semanticLabel;
  final Widget icon;
  final VoidCallback? onPressed;

  @override
  Widget build(BuildContext context) => Semantics(
    button: true,
    enabled: onPressed != null,
    label: semanticLabel,
    child: Material(
      color: AppAppearance.neutralSurface,
      borderRadius: BorderRadius.circular(AppAppearance.radiusLarge),
      child: InkWell(
        onTap: onPressed,
        borderRadius: BorderRadius.circular(AppAppearance.radiusLarge),
        child: SizedBox(
          height: 58,
          child: Padding(
            padding: const EdgeInsets.symmetric(
              horizontal: AppAppearance.spacing5,
            ),
            child: Row(
              children: [
                SizedBox(
                  width: AppAppearance.layoutSize22,
                  height: AppAppearance.layoutSize24,
                  child: FittedBox(fit: BoxFit.contain, child: icon),
                ),
                const SizedBox(width: AppAppearance.layoutSize4),
                Expanded(
                  child: Text(
                    label,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    textAlign: TextAlign.center,
                    style: const TextStyle(
                      color: AppAppearance.colorFF211A2B,
                      fontSize: AppAppearance.fontSizeCaption,
                      fontWeight: AppAppearance.fontWeightBold,
                    ),
                  ),
                ),
                const Icon(
                  Icons.chevron_right_rounded,
                  size: AppAppearance.layoutSize18,
                  color: AppAppearance.colorFF211A2B,
                ),
              ],
            ),
          ),
        ),
      ),
    ),
  );
}

class _StoreCardPhoto extends StatelessWidget {
  const _StoreCardPhoto({
    required this.url,
    required this.asset,
    required this.categoryImage,
    required this.fit,
    required this.fallbackIcon,
  });

  final String? url;
  final String? asset;
  final StoreCategoryImage? categoryImage;
  final BoxFit fit;
  final IconData fallbackIcon;

  @override
  Widget build(BuildContext context) {
    final resolvedUrl = _resolvedImageUrl(url);
    if (resolvedUrl != null) {
      return Image.network(
        resolvedUrl,
        fit: fit,
        cacheWidth: fit == BoxFit.cover ? 960 : 240,
        loadingBuilder: (_, child, progress) =>
            progress == null ? child : _fallbackPhoto(),
        errorBuilder: (_, _, _) => _fallbackPhoto(),
      );
    }
    return _fallbackPhoto();
  }

  Widget _fallbackPhoto() {
    final imageAsset = asset;
    if (imageAsset != null) {
      return RemoteAssetImage(
        assetPath: imageAsset,
        fit: fit,
        errorBuilder: (_, _, _) => _categoryPhotoOrPlaceholder(),
      );
    }
    return _categoryPhotoOrPlaceholder();
  }

  Widget _categoryPhoto(StoreCategoryImage image) {
    final attributionLabel = image.attributionLabel;
    final attributionUrl = image.attributionUrl;
    return Stack(
      fit: StackFit.expand,
      children: [
        Image.asset(
          image.assetPath,
          key: ValueKey('store-category-photo-${image.category}'),
          fit: fit,
          cacheWidth: fit == BoxFit.cover ? 960 : 240,
          semanticLabel: 'Imagem ilustrativa para ${image.category}',
          errorBuilder: (_, _, _) => _placeholder(),
        ),
        if (attributionLabel != null && attributionUrl != null)
          Positioned(
            left: 0,
            right: 0,
            bottom: 0,
            child: _StorePhotoCredit(
              label: attributionLabel,
              url: attributionUrl,
            ),
          ),
      ],
    );
  }

  Widget _categoryPhotoOrPlaceholder() {
    final categoryImage = this.categoryImage;
    if (categoryImage != null) return _categoryPhoto(categoryImage);
    return _placeholder();
  }

  Widget _placeholder() => ColoredBox(
    color: AppAppearance.neutralSurface,
    child: Center(
      child: Icon(
        fallbackIcon,
        size: AppAppearance.layoutSize42,
        color: AppAppearance.primary,
      ),
    ),
  );
}

class _StorePhotoCredit extends StatelessWidget {
  const _StorePhotoCredit({required this.label, required this.url});

  final String label;
  final String url;

  @override
  Widget build(BuildContext context) => ColoredBox(
    color: AppAppearance.paletteBlack54,
    child: Padding(
      padding: const EdgeInsets.symmetric(horizontal: AppAppearance.spacing4),
      child: Align(
        alignment: Alignment.centerRight,
        child: _StorePhotoCreditLink(label: label, url: url),
      ),
    ),
  );
}

class _StorePhotoCreditLink extends StatelessWidget {
  const _StorePhotoCreditLink({required this.label, required this.url});

  final String label;
  final String url;

  @override
  Widget build(BuildContext context) => TextButton(
    onPressed: () async {
      final opened = await launchUrl(
        Uri.parse(url),
        mode: LaunchMode.externalApplication,
      );
      if (!opened) {
        AppLogger.warn(
          'StoreDirectoryCard',
          'Não foi possível abrir o crédito da imagem.',
        );
      }
    },
    style: TextButton.styleFrom(
      foregroundColor: AppAppearance.paletteWhite,
      minimumSize: const Size(44, 44),
      padding: const EdgeInsets.symmetric(horizontal: AppAppearance.spacing6),
      tapTargetSize: MaterialTapTargetSize.shrinkWrap,
      visualDensity: VisualDensity.compact,
    ),
    child: Text(
      label,
      maxLines: 1,
      overflow: TextOverflow.ellipsis,
      style: const TextStyle(
        color: AppAppearance.paletteWhite,
        fontSize: AppAppearance.fontSizeCaption,
        fontWeight: AppAppearance.fontWeightSemiBold,
      ),
    ),
  );
}

String? _resolvedImageUrl(String? value) {
  final trimmed = value?.trim();
  if (trimmed == null || trimmed.isEmpty) return null;
  final uri = Uri.tryParse(trimmed);
  if (uri == null) return null;
  return uri.hasScheme
      ? uri.toString()
      : Uri.parse(ApiConfig.baseUrl).resolve(trimmed).toString();
}

String? storeCardImageAsset(StoreData store) {
  final identity = '${store.slug} ${store.name}'.toLowerCase().replaceAll(
    RegExp(r'[^a-z0-9]+'),
    ' ',
  );
  if (identity.contains('smille')) return 'assets/icon/smille';
  if (identity.contains('vitta farma')) return 'assets/icon/vittafarma';
  return null;
}

String _storeAddress(StoreData store) =>
    [
          store.name,
          store.location.address,
          store.location.neighborhood,
          store.location.city,
          store.location.state,
        ]
        .whereType<String>()
        .map((part) => part.trim())
        .where((part) => part.isNotEmpty)
        .toSet()
        .join(', ');

String? _openingLabel(BusinessHoursStatus status) {
  final minutes = status.minutesUntilChange;
  if (status.isOpen == true) {
    if (minutes == null) return 'Aberto';
    return 'Aberto · fecha em ${_durationLabel(minutes)}';
  }
  if (status.isOpen == false) return 'Fechado';
  return null;
}

String _durationLabel(int minutes) {
  if (minutes < 60) return '$minutes min';
  if (minutes < 1440) {
    final hours = minutes ~/ 60;
    final remainder = minutes % 60;
    return remainder == 0 ? '${hours}h' : '${hours}h ${remainder}min';
  }
  final days = minutes ~/ 1440;
  final remainingHours = (minutes % 1440) ~/ 60;
  return remainingHours == 0 ? '${days}d' : '${days}d ${remainingHours}h';
}

String _formatMoney(double value) =>
    'R\$ ${value.toStringAsFixed(2).replaceAll('.', ',')}';

String _reviewCountLabel(int count) {
  if (count < 1000) return '$count avaliações';
  final thousands = count / 1000;
  final formatted = thousands == thousands.roundToDouble()
      ? thousands.toStringAsFixed(0)
      : thousands.toStringAsFixed(1).replaceAll('.', ',');
  return '$formatted mil avaliações';
}
