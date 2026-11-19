import 'package:flutter/material.dart';
import 'package:url_launcher/url_launcher.dart';

import '../constants/api_config.dart';
import '../services/maps_service.dart';
import '../theme/app_appearance.dart';
import '../theme/brand_theme.dart';
import 'hours_section.dart';
import 'place_group_config.dart';
import 'storefront_pages.dart';
import 'remote_asset_image.dart';

/// Paleta monocromatica (mesma da PlacePage).
class PlaceDetailColors {
  static const Color black = Color(0xFF000000);
  static const Color greenLight = AppAppearance.neutralSurface;
  static const Color greenDark = black;
  static const Color yellowPrimary = black;
  static const Color ink = Color(0xFF3F3F41);
  static const Color muted = Color(0xFF7A7676);
  static const Color bg = AppAppearance.background;
}

class PlaceCatalogEmptyState extends StatelessWidget {
  final IconData icon;
  final String title;
  final String message;

  const PlaceCatalogEmptyState({
    super.key,
    required this.icon,
    required this.title,
    required this.message,
  });

  @override
  Widget build(BuildContext context) => Container(
    width: double.infinity,
    constraints: const BoxConstraints(minHeight: 270),
    padding: const EdgeInsets.symmetric(horizontal: 24, vertical: 28),
    decoration: BoxDecoration(
      color: AppAppearance.neutralSurface,
      borderRadius: BorderRadius.circular(22),
      border: Border.all(color: AppAppearance.neutralGray),
    ),
    child: Column(
      mainAxisAlignment: MainAxisAlignment.center,
      children: [
        Container(
          width: 76,
          height: 76,
          decoration: const BoxDecoration(
            color: AppAppearance.surface,
            shape: BoxShape.circle,
          ),
          child: Icon(icon, size: 38, color: PlaceDetailColors.ink),
        ),
        const SizedBox(height: 18),
        Text(
          title,
          textAlign: TextAlign.center,
          style: const TextStyle(
            fontSize: 19,
            fontWeight: FontWeight.w900,
            color: PlaceDetailColors.ink,
          ),
        ),
        const SizedBox(height: 8),
        ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 300),
          child: Text(
            message,
            textAlign: TextAlign.center,
            style: const TextStyle(
              fontSize: 14,
              height: 1.45,
              color: PlaceDetailColors.muted,
            ),
          ),
        ),
      ],
    ),
  );
}

/// Scaffold comum das paginas por grupo (Parte 2).
class PlaceDetailScaffold extends StatelessWidget {
  final PlaceGroup group;
  final String title;
  final String? category;
  final String? rating;
  final int? ratingCount;
  final String? openLabel;
  final bool? openNow;
  final String? coverUrl;
  final String infoAddress;
  final String? infoPhone;
  final String directionsUrl;
  final List<String> openingHours;
  final Widget? groupSection;
  final VoidCallback? onRideHere;
  final VoidCallback? onShare;
  final bool showPlaceActions;
  final bool showInfoCard;
  final String? storeKey;

  const PlaceDetailScaffold({
    super.key,
    required this.group,
    required this.title,
    this.category,
    this.rating,
    this.ratingCount,
    this.openLabel,
    this.openNow,
    this.coverUrl,
    required this.infoAddress,
    this.infoPhone,
    required this.directionsUrl,
    this.openingHours = const [],
    this.groupSection,
    this.onRideHere,
    this.onShare,
    this.showPlaceActions = false,
    this.showInfoCard = true,
    this.storeKey,
  });

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: BrandColors.background,
      body: CustomScrollView(
        slivers: [_appBar(context), _businessContent(context)],
      ),
      bottomNavigationBar: storeKey == null
          ? null
          : StoreCartBar(storeKey: storeKey!),
    );
  }

  SliverToBoxAdapter _businessContent(
    BuildContext context,
  ) => SliverToBoxAdapter(
    child: Container(
      width: double.infinity,
      padding: EdgeInsets.fromLTRB(
        AppAppearance.pageGutter(context),
        22,
        AppAppearance.pageGutter(context),
        0,
      ),
      decoration: const BoxDecoration(
        color: BrandColors.surface,
        borderRadius: BorderRadius.vertical(top: Radius.circular(28)),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          _header(),
          if (onRideHere != null) ...[const SizedBox(height: 12), _rideCard()],
          if (showInfoCard) ...[const SizedBox(height: 20), _infoCard()],
          if (groupSection != null) ...[
            SizedBox(height: showInfoCard ? 22 : 12),
            groupSection!,
          ],
          if (openingHours.isNotEmpty) ...[
            const SizedBox(height: 22),
            _hours(),
          ],
          const SizedBox(height: 24),
        ],
      ),
    ),
  );

  Widget _appBar(BuildContext context) {
    final cover = coverUrl;
    return SliverAppBar(
      expandedHeight: 220,
      pinned: true,
      backgroundColor: BrandColors.background,
      leading: IconButton(
        icon: const Icon(Icons.arrow_back_rounded, color: BrandColors.ink),
        onPressed: () => Navigator.of(context).pop(),
        style: IconButton.styleFrom(backgroundColor: BrandColors.surface),
      ),
      flexibleSpace: FlexibleSpaceBar(
        background: cover != null && cover.isNotEmpty
            ? Image.network(
                cover.startsWith('http') ? cover : '${ApiConfig.baseUrl}$cover',
                fit: BoxFit.cover,
                errorBuilder: (_, _, _) => _coverFallback(),
              )
            : _coverFallback(),
      ),
    );
  }

  Widget _coverFallback() => Container(
    color: BrandColors.surfaceHigh,
    child: Center(
      child: Icon(
        PlaceGroupConfig.of(group).itemIcon,
        size: 64,
        color: BrandColors.primary,
      ),
    ),
  );

  Widget _header() {
    final hoursStatus = BusinessHoursSchedule.resolve(
      openingHours,
      fallbackOpenNow: openNow,
    );
    final effectiveOpenNow = hoursStatus.isOpen ?? openNow;
    final effectiveOpenLabel = hoursStatus.label ?? openLabel;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          title,
          style: TextStyle(
            fontSize: 22,
            fontWeight: FontWeight.w900,
            color: BrandColors.ink,
          ),
        ),
        const SizedBox(height: 8),
        Wrap(
          spacing: 8,
          runSpacing: 8,
          children: [
            if (category != null && category!.isNotEmpty)
              _chip(Icons.category_rounded, category!),
            if (effectiveOpenLabel != null)
              _chip(
                effectiveOpenNow == true
                    ? Icons.check_circle_rounded
                    : effectiveOpenNow == false
                    ? Icons.cancel_rounded
                    : Icons.schedule_rounded,
                effectiveOpenLabel,
              ),
            if (rating != null) _ratingPill(),
            if (onShare != null)
              _headerAction(
                tooltip: 'Compartilhar página da loja',
                onPressed: onShare!,
                icon: const Icon(Icons.share_outlined),
                backgroundColor: AppAppearance.placeSurface,
                foregroundColor: PlaceDetailColors.ink,
              ),
            if (showPlaceActions && onRideHere != null)
              _headerAction(
                tooltip: 'Ver rota no mapa',
                onPressed: onRideHere!,
                icon: const Icon(Icons.map_outlined),
                backgroundColor: AppAppearance.placeSurface,
                foregroundColor: PlaceDetailColors.ink,
              ),
            if (showPlaceActions && infoPhone?.isNotEmpty == true)
              _headerAction(
                tooltip: 'Conversar no WhatsApp',
                onPressed: () => _launch(
                  Uri.https(
                    'wa.me',
                    '/${infoPhone!.replaceAll(RegExp(r'[^0-9]'), '')}',
                    {
                      'text':
                          'Olá! Encontrei sua farmácia no app e gostaria de mais informações.',
                    },
                  ).toString(),
                ),
                icon: const RemoteAssetImage(
                  assetPath: 'assets/icon/icons8-whatsapp-50.png',
                  width: 24,
                  height: 24,
                  fallbackToLocal: false,
                ),
                backgroundColor: Colors.transparent,
                foregroundColor: const Color(0xFF25D366),
              ),
          ],
        ),
      ],
    );
  }

  Widget _headerAction({
    required String tooltip,
    required VoidCallback onPressed,
    required Widget icon,
    required Color backgroundColor,
    required Color foregroundColor,
  }) => SizedBox(
    width: 48,
    height: 48,
    child: IconButton(
      tooltip: tooltip,
      onPressed: onPressed,
      style: IconButton.styleFrom(
        backgroundColor: backgroundColor,
        foregroundColor: foregroundColor,
      ),
      icon: icon,
    ),
  );

  Widget _chip(IconData icon, String label) {
    final isStatus =
        icon == Icons.check_circle_rounded || icon == Icons.cancel_rounded;
    final isOpen =
        BusinessHoursSchedule.resolve(
          openingHours,
          fallbackOpenNow: openNow,
        ).isOpen ??
        openNow;
    final background = isStatus
        ? (isOpen == true ? Colors.transparent : BrandColors.errorSurface)
        : BrandColors.surfaceHigh;
    final foreground = isStatus
        ? (isOpen == true ? BrandColors.positive : BrandColors.error)
        : BrandColors.ink;
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 7),
      decoration: BoxDecoration(
        color: background,
        borderRadius: BorderRadius.circular(20),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Icon(icon, size: 14, color: foreground),
          const SizedBox(width: 5),
          Text(
            label,
            style: TextStyle(
              fontSize: 12.5,
              fontWeight: FontWeight.w700,
              color: foreground,
            ),
          ),
        ],
      ),
    );
  }

  Widget _ratingPill() => Container(
    padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 7),
    decoration: BoxDecoration(
      color: AppAppearance.surface,
      borderRadius: BorderRadius.circular(20),
      border: Border.all(color: PlaceDetailColors.yellowPrimary, width: 1.5),
    ),
    child: Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        const Icon(
          Icons.star_rounded,
          size: 15,
          color: PlaceDetailColors.yellowPrimary,
        ),
        const SizedBox(width: 4),
        Text(
          rating!,
          style: const TextStyle(fontSize: 12.5, fontWeight: FontWeight.w800),
        ),
        if (ratingCount != null && ratingCount! > 0)
          Text(
            ' ($ratingCount)',
            style: const TextStyle(
              fontSize: 11,
              color: PlaceDetailColors.muted,
            ),
          ),
      ],
    ),
  );

  Widget _infoCard() => Container(
    decoration: BoxDecoration(
      color: AppAppearance.surface,
      borderRadius: BorderRadius.circular(22),
      boxShadow: [
        BoxShadow(
          color: Colors.black.withValues(alpha: 0.05),
          blurRadius: 18,
          offset: const Offset(0, 6),
        ),
      ],
    ),
    child: Column(
      children: [
        if (infoAddress.isNotEmpty)
          _infoTile(
            const Icon(Icons.location_on_rounded),
            infoAddress,
            () => _launch(directionsUrl),
          ),
        if (infoAddress.isNotEmpty && (infoPhone?.isNotEmpty == true))
          const Divider(height: 1, indent: 18, color: Color(0xFF424040)),
        if (infoPhone?.isNotEmpty == true)
          _infoTile(
            const RemoteAssetImage(
              assetPath: 'assets/icon/icons8-whatsapp-50.png',
              width: 24,
              height: 24,
              fallbackToLocal: false,
            ),
            'Click aqui para mandar mensagem',
            () => _launch(
              'https://wa.me/${infoPhone!.replaceAll(RegExp(r'[^0-9]'), '')}',
            ),
          ),
      ],
    ),
  );

  Widget _infoTile(Widget icon, String label, VoidCallback onTap) => InkWell(
    onTap: onTap,
    borderRadius: BorderRadius.circular(22),
    child: Padding(
      padding: const EdgeInsets.symmetric(horizontal: 18, vertical: 11),
      child: Row(
        children: [
          Container(
            width: 40,
            height: 40,
            decoration: const BoxDecoration(
              color: PlaceDetailColors.greenLight,
              shape: BoxShape.circle,
            ),
            child: Center(
              child: IconTheme.merge(
                data: const IconThemeData(
                  color: PlaceDetailColors.greenDark,
                  size: 20,
                ),
                child: icon,
              ),
            ),
          ),
          const SizedBox(width: 12),
          Expanded(
            child: Text(
              label,
              style: const TextStyle(fontSize: 14, fontWeight: FontWeight.w600),
            ),
          ),
          const Icon(Icons.chevron_right, color: Colors.blueGrey, size: 20),
        ],
      ),
    ),
  );

  Widget _hours() {
    if (openingHours.isEmpty) return const SizedBox.shrink();
    final hoursStatus = BusinessHoursSchedule.resolve(
      openingHours,
      fallbackOpenNow: openNow,
    );
    final summary = Padding(
      padding: const EdgeInsets.symmetric(vertical: 3),
      child: Text(
        hoursStatus.label ?? 'Ver horarios',
        style: TextStyle(fontSize: 13.5, color: BrandColors.ink),
      ),
    );
    final content = Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        const Row(
          children: [
            Icon(Icons.schedule_rounded, color: BrandColors.primary),
            SizedBox(width: 8),
            Text(
              'Horarios',
              style: TextStyle(
                fontSize: 18,
                fontWeight: FontWeight.w900,
                color: BrandColors.ink,
              ),
            ),
          ],
        ),
        const SizedBox(height: 8),
        summary,
      ],
    );
    return Container(
      width: double.infinity,
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
        color: BrandColors.background,
        borderRadius: BorderRadius.circular(BrandColors.radiusCard),
        border: Border.all(color: BrandColors.inputBorder),
      ),
      child: content,
    );
  }

  Widget _rideCard() {
    return Material(
      color: BrandColors.primary,
      elevation: 4,
      borderRadius: BorderRadius.circular(BrandColors.radiusButton),
      child: InkWell(
        borderRadius: BorderRadius.circular(BrandColors.radiusButton),
        onTap: onRideHere,
        child: const SizedBox(
          height: BrandColors.buttonHeight,
          child: Padding(
            padding: EdgeInsets.symmetric(horizontal: 18),
            child: Row(
              children: [
                Icon(Icons.directions_car_rounded, color: Colors.white),
                SizedBox(width: 10),
                Expanded(
                  child: Text(
                    'Chamar carro ate aqui',
                    style: TextStyle(
                      color: Colors.white,
                      fontWeight: FontWeight.w800,
                    ),
                  ),
                ),
                Icon(Icons.chevron_right, color: Colors.white),
              ],
            ),
          ),
        ),
      ),
    );
  }

  Future<void> _launch(String url) async {
    final uri = Uri.tryParse(url);
    if (uri == null) return;
    await launchUrl(uri, mode: LaunchMode.externalApplication);
  }
}
