import 'package:flutter/material.dart';
import 'package:font_awesome_flutter/font_awesome_flutter.dart';
import 'package:url_launcher/url_launcher.dart';

import '../constants/api_config.dart';
import '../services/maps_service.dart';
import 'place_group_config.dart';
import 'storefront_pages.dart';

/// Paleta monocromatica (mesma da PlacePage).
class PlaceDetailColors {
  static const Color black = Color(0xFF000000);
  static const Color greenLight = Color(0xFFEDEEF0);
  static const Color greenDark = black;
  static const Color yellowPrimary = black;
  static const Color ink = Color(0xFF3F3F41);
  static const Color muted = Color(0xFF7A7676);
  static const Color bg = Color(0xFFFFFFFF);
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
      color: const Color(0xFFF5F6F8),
      borderRadius: BorderRadius.circular(22),
      border: Border.all(color: const Color(0xFFE3E5E8)),
    ),
    child: Column(
      mainAxisAlignment: MainAxisAlignment.center,
      children: [
        Container(
          width: 76,
          height: 76,
          decoration: const BoxDecoration(
            color: Colors.white,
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
    this.showPlaceActions = false,
    this.showInfoCard = true,
    this.storeKey,
  });

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: PlaceDetailColors.bg,
      body: Stack(
        children: [
          CustomScrollView(
            slivers: [
              _appBar(context),
              SliverPadding(
                padding: const EdgeInsets.fromLTRB(20, 16, 20, 0),
                sliver: SliverList(
                  delegate: SliverChildListDelegate([
                    _header(),
                    const SizedBox(height: 16),
                    if (showInfoCard) _infoCard(),
                    if (groupSection != null) ...[
                      const SizedBox(height: 22),
                      groupSection!,
                    ],
                    if (openingHours.isNotEmpty) ...[
                      const SizedBox(height: 22),
                      _hours(),
                    ],
                    const SizedBox(height: 110),
                  ]),
                ),
              ),
            ],
          ),
          if (onRideHere != null)
            _floatingRideCard(bottom: storeKey == null ? 16 : 84),
        ],
      ),
      bottomNavigationBar: storeKey == null
          ? null
          : StoreCartBar(storeKey: storeKey!),
    );
  }

  Widget _appBar(BuildContext context) {
    final cover = coverUrl;
    return SliverAppBar(
      expandedHeight: 220,
      pinned: true,
      backgroundColor: PlaceDetailColors.bg,
      leading: IconButton(
        icon: const Icon(Icons.arrow_back_rounded, color: Colors.black),
        onPressed: () => Navigator.of(context).pop(),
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
    color: PlaceDetailColors.greenLight,
    child: Center(
      child: Icon(
        PlaceGroupConfig.of(group).itemIcon,
        size: 64,
        color: PlaceDetailColors.ink,
      ),
    ),
  );

  Widget _header() {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          title,
          style: const TextStyle(
            fontSize: 22,
            fontWeight: FontWeight.w900,
            color: PlaceDetailColors.ink,
          ),
        ),
        const SizedBox(height: 8),
        Wrap(
          spacing: 8,
          runSpacing: 8,
          children: [
            if (category != null && category!.isNotEmpty)
              _chip(Icons.category_rounded, category!),
            if (openLabel != null)
              _chip(
                openNow == true
                    ? Icons.check_circle_rounded
                    : Icons.cancel_rounded,
                openLabel!,
              ),
            if (rating != null) _ratingPill(),
            if (showPlaceActions && onRideHere != null)
              _headerAction(
                tooltip: 'Ver rota no mapa',
                onPressed: onRideHere!,
                icon: const Icon(Icons.map_outlined),
                backgroundColor: const Color(0xFFEDEEF0),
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
                icon: const FaIcon(FontAwesomeIcons.whatsapp),
                backgroundColor: const Color(0xFFE8F5E9),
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

  Widget _chip(IconData icon, String label) => Container(
    padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 7),
    decoration: BoxDecoration(
      color: PlaceDetailColors.yellowPrimary,
      borderRadius: BorderRadius.circular(20),
    ),
    child: Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        Icon(icon, size: 14, color: Colors.white),
        const SizedBox(width: 5),
        Text(
          label,
          style: const TextStyle(
            fontSize: 12.5,
            fontWeight: FontWeight.w700,
            color: Colors.white,
          ),
        ),
      ],
    ),
  );

  Widget _ratingPill() => Container(
    padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 7),
    decoration: BoxDecoration(
      color: Colors.white,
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
      color: Colors.white,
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
            Icons.location_on_rounded,
            infoAddress,
            () => _launch(directionsUrl),
          ),
        if (infoAddress.isNotEmpty && (infoPhone?.isNotEmpty == true))
          const Divider(height: 1, indent: 18, color: Color(0xFF424040)),
        if (infoPhone?.isNotEmpty == true)
          _infoTile(
            Icons.chat_rounded,
            'Click aqui para mandar mensagem',
            () => _launch(
              'https://wa.me/${infoPhone!.replaceAll(RegExp(r'[^0-9]'), '')}',
            ),
          ),
      ],
    ),
  );

  Widget _infoTile(IconData icon, String label, VoidCallback onTap) => InkWell(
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
            child: Icon(icon, color: PlaceDetailColors.greenDark, size: 20),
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

  Widget _hours() => Column(
    crossAxisAlignment: CrossAxisAlignment.start,
    children: [
      const Text(
        'Horarios',
        style: TextStyle(
          fontSize: 18,
          fontWeight: FontWeight.w900,
          color: PlaceDetailColors.ink,
        ),
      ),
      const SizedBox(height: 8),
      for (final h in openingHours)
        Padding(
          padding: const EdgeInsets.symmetric(vertical: 3),
          child: Text(h, style: const TextStyle(fontSize: 13.5)),
        ),
    ],
  );

  Widget _floatingRideCard({required double bottom}) => Positioned(
    left: 16,
    right: 16,
    bottom: bottom,
    child: Material(
      elevation: 8,
      borderRadius: BorderRadius.circular(18),
      child: InkWell(
        borderRadius: BorderRadius.circular(18),
        onTap: onRideHere,
        child: const Padding(
          padding: EdgeInsets.symmetric(horizontal: 18, vertical: 14),
          child: Row(
            children: [
              Icon(Icons.directions_car_rounded),
              SizedBox(width: 10),
              Expanded(
                child: Text(
                  'Chamar carro ate aqui',
                  style: TextStyle(fontWeight: FontWeight.w800),
                ),
              ),
              Icon(Icons.chevron_right),
            ],
          ),
        ),
      ),
    ),
  );

  Future<void> _launch(String url) async {
    final uri = Uri.tryParse(url);
    if (uri == null) return;
    await launchUrl(uri, mode: LaunchMode.externalApplication);
  }
}
