import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:font_awesome_flutter/font_awesome_flutter.dart';
import 'package:share_plus/share_plus.dart';
import 'package:url_launcher/url_launcher.dart';

import '../constants/api_config.dart';
import '../services/maps_service.dart';
import '../theme/brand_theme.dart';
import 'hours_section.dart';
import 'remote_asset_image.dart';

/// Paleta monocromática: amarelo e verde foram substituídos por preto.
class AccentColors {
  static const Color black = Color(0xFF000000);
  static const Color greenPrimary = black;
  static const Color greenLight = Color(0xFFEDEEF0);
  static const Color greenDark = black;
  static const Color yellowPrimary = black;
  static const Color yellowPrimary1 = black;
  static const Color yellowLight = Color(0xFFEDEEF0);
  static const Color yellowDark = black;
  static const Color ink = Color(0xFF3F3F41);
  static const Color muted = Color(0xFF7A7676);
  static const Color bg = Color(0xFFFFFFFF);
  static const Color whatsappGreen = black;
}

/// Item do catálogo (produto/serviço/prato) exibido na "lojinha".
///
/// Vem de [PlaceMenuData] (`GET /geo/places/menu`): [image] é a URL absoluta
/// da foto no backend ('' = sem foto, a tela mostra um placeholder).
class _CatalogItem {
  final String name;
  final String description;
  final String image;
  final String price;
  final String? priceOriginal;
  final String category;

  const _CatalogItem({
    required this.name,
    required this.description,
    required this.image,
    required this.price,
    required this.category,
    this.priceOriginal,
  });
}

enum _PlaceKind { food, pharmacy, fitness, hotel, fuel, healthcare, other }

extension on _PlaceKind {
  String get catalogTitle => switch (this) {
    _PlaceKind.food => 'Cardápio',
    _PlaceKind.pharmacy => 'Produtos da farmácia',
    _PlaceKind.fitness => 'Aulas e serviços',
    _PlaceKind.hotel => 'Hospedagem e serviços',
    _PlaceKind.fuel => 'Combustíveis e serviços',
    _PlaceKind.healthcare => 'Especialidades e atendimentos',
    _PlaceKind.other => 'Produtos e serviços',
  };

  String get itemAction => switch (this) {
    _PlaceKind.food => 'Pedir',
    _PlaceKind.pharmacy => 'Consultar disponibilidade',
    _PlaceKind.fitness => 'Consultar horários',
    _PlaceKind.hotel => 'Consultar disponibilidade',
    _PlaceKind.fuel => 'Consultar preços',
    _PlaceKind.healthcare => 'Agendar consulta',
    _PlaceKind.other => 'Consultar',
  };

  IconData get itemIcon => switch (this) {
    _PlaceKind.food => Icons.restaurant_menu_rounded,
    _PlaceKind.pharmacy => Icons.medication_rounded,
    _PlaceKind.fitness => Icons.fitness_center_rounded,
    _PlaceKind.hotel => Icons.hotel_rounded,
    _PlaceKind.fuel => Icons.local_gas_station_rounded,
    _PlaceKind.healthcare => Icons.medical_services_rounded,
    _PlaceKind.other => Icons.inventory_2_outlined,
  };

  double get imageAspectRatio => switch (this) {
    _PlaceKind.food || _PlaceKind.hotel => 1.2,
    _PlaceKind.pharmacy || _PlaceKind.fitness => 1.5,
    _PlaceKind.fuel || _PlaceKind.healthcare || _PlaceKind.other => 1.7,
  };
}

class PlacePage extends StatefulWidget {
  final PlacePrediction prediction;
  final TokenProvider? tokenProvider;
  final String? publicSlug;
  final VoidCallback? onRideHere;

  const PlacePage({
    super.key,
    required this.prediction,
    this.tokenProvider,
    this.publicSlug,
    this.onRideHere,
  });

  @override
  State<PlacePage> createState() => _PlacePageState();
}

class _PlacePageState extends State<PlacePage>
    with SingleTickerProviderStateMixin {
  late final MapsService _maps;
  PlaceProfileData? _profile;
  PlaceMenuData? _menu;
  bool _loading = true;
  bool _menuLoadFailed = false;
  late AnimationController _animationController;
  late Animation<double> _fadeAnimation;

  // Categoria selecionada no menu horizontal (null = "Todos").
  String? _selectedCategory;

  @override
  void initState() {
    super.initState();
    _maps = MapsService(tokenProvider: widget.tokenProvider);
    _animationController = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 700),
    );
    _fadeAnimation = CurvedAnimation(
      parent: _animationController,
      curve: Curves.easeOutCubic,
    );
    _animationController.forward();
    _load();
  }

  @override
  void dispose() {
    _maps.dispose();
    _animationController.dispose();
    super.dispose();
  }

  Future<void> _load() async {
    if (mounted) setState(() => _loading = true);
    final p = widget.prediction;
    final loc = p.location;
    var menuLoadFailed = false;
    // Perfil e cardápio são independentes: busca os dois em paralelo.
    final results = await Future.wait<Object?>([
      _maps.getPlaceProfile(
        placeId: p.placeId,
        name: p.mainText,
        address: p.description,
        lat: loc?.lat,
        lng: loc?.lng,
        publicSlug: widget.publicSlug,
      ),
      _maps
          .getPlaceMenu(
            placeId: p.placeId,
            name: p.mainText,
            lat: loc?.lat,
            lng: loc?.lng,
            publicSlug: widget.publicSlug,
          )
          .then<Object?>((menu) => menu)
          .catchError((Object error) {
            menuLoadFailed = true;
            return null;
          }),
    ]);
    if (!mounted) return;
    setState(() {
      _profile = results[0] as PlaceProfileData?;
      _menu = results[1] as PlaceMenuData?;
      _menuLoadFailed = menuLoadFailed;
      _loading = false;
    });
  }

  Future<void> _sharePlace() async {
    try {
      final slug =
          widget.publicSlug ??
          (await _maps.createPublicPlaceLink(widget.prediction)).slug;
      final url = '${ApiConfig.publicWebBaseUrl}/$slug';
      await SharePlus.instance.share(
        ShareParams(
          text:
              'Confira ${widget.prediction.mainText ?? widget.prediction.description}: $url',
        ),
      );
    } catch (error) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text('Não foi possível compartilhar a loja: $error')),
      );
    }
  }

  Future<void> _launch(String url) async {
    final uri = Uri.tryParse(url);
    if (uri == null ||
        !const {'http', 'https', 'mailto'}.contains(uri.scheme)) {
      _showLaunchError();
      return;
    }
    try {
      if (!await launchUrl(uri, mode: LaunchMode.externalApplication) &&
          mounted) {
        _showLaunchError();
      }
    } on PlatformException {
      if (mounted) _showLaunchError();
    } on MissingPluginException {
      if (mounted) _showLaunchError();
    }
  }

  void _showLaunchError() {
    ScaffoldMessenger.of(context).showSnackBar(
      const SnackBar(content: Text('Não foi possível abrir este link.')),
    );
  }

  String? _whatsappUrl(String? contact, {String? message}) {
    final value = contact?.trim();
    if (value == null || value.isEmpty) return null;

    final parsed = Uri.tryParse(value);
    final rawPhone = switch (parsed?.host.toLowerCase()) {
      'wa.me' when parsed!.pathSegments.isNotEmpty => parsed.pathSegments.first,
      'api.whatsapp.com' => parsed?.queryParameters['phone'] ?? '',
      _ => value,
    };
    final digits = rawPhone.replaceAll(RegExp(r'[^0-9]'), '');
    if (digits.isEmpty) return null;
    return Uri.https(
      'wa.me',
      '/$digits',
      message == null ? const {} : {'text': message},
    ).toString();
  }

  bool _hasValue(String? value) => value?.trim().isNotEmpty ?? false;

  // ── Catálogo (vem de GET /geo/places/menu) ──────────────────────────────
  // Local sem cardápio cadastrado → lista vazia; nesse caso as seções da
  // "lojinha" (Categorias/Destaques) não são renderizadas.
  List<_CatalogItem> get _catalog => [
    for (final cat in _menu?.categories ?? const <PlaceMenuCategoryData>[])
      for (final item in cat.items)
        _CatalogItem(
          name: item.name,
          description: item.description,
          image: item.imageUrl == null
              ? ''
              : '${ApiConfig.baseUrl}${item.imageUrl}',
          price: item.price,
          priceOriginal: item.priceOriginal,
          category: cat.name,
        ),
  ];

  List<String> get _categories {
    final seen = <String>[];
    for (final item in _catalog) {
      if (!seen.contains(item.category)) seen.add(item.category);
    }
    return seen;
  }

  List<_CatalogItem> get _visibleItems {
    final c = _selectedCategory;
    if (c == null) return _catalog;
    return _catalog.where((i) => i.category == c).toList();
  }

  @override
  Widget build(BuildContext context) {
    final p = widget.prediction;
    final profile = _profile;
    final placeKind = _placeKind(p, profile);
    final name = profile?.name ?? p.mainText ?? p.description;
    final category =
        profile?.category ?? (p.category.isNotEmpty ? p.category : null);
    final cover = profile?.coverUrl;
    final rating = profile?.ratingLabel;
    final ratingCount = profile?.userRatingsTotal;
    final distanceLabel = p.distanceLabel;
    final durationLabel = p.durationLabel;
    final hoursStatus = BusinessHoursSchedule.resolve(
      profile?.openingHours ?? const [],
      fallbackOpenNow: profile?.openNow ?? p.openNow,
    );
    final openLabel =
        hoursStatus.label ?? profile?.openStatusLabel ?? p.openStatusLabel;
    final openNow = hoursStatus.isOpen ?? profile?.openNow ?? p.openNow;

    return Scaffold(
      backgroundColor: BrandColors.background,
      body: Stack(
        children: [
          CustomScrollView(
            slivers: [
              _coverAppBar(cover, name),
              SliverFadeTransition(
                opacity: _fadeAnimation,
                sliver: SliverMainAxisGroup(
                  slivers: [
                    SliverToBoxAdapter(
                      child: Container(
                        width: double.infinity,
                        padding: const EdgeInsets.fromLTRB(20, 22, 20, 0),
                        decoration: const BoxDecoration(
                          color: BrandColors.surface,
                          borderRadius: BorderRadius.vertical(
                            top: Radius.circular(28),
                          ),
                        ),
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            _buildHeader(
                              name: name,
                              category: category,
                              rating: rating,
                              ratingCount: ratingCount,
                              openLabel: openLabel,
                              openNow: openNow,
                            ),
                            const SizedBox(height: 16),
                            _buildInfoCard(profile, p),
                            if (_menuLoadFailed) ...[
                              const SizedBox(height: 22),
                              _menuLoadError(),
                            ],
                            if (_catalog.isNotEmpty) ...[
                              const SizedBox(height: 20),
                              _sectionTitle(
                                placeKind.catalogTitle,
                                action: _selectedCategory == null
                                    ? null
                                    : 'Ver todos',
                              ),
                              const SizedBox(height: 12),
                              _categoryBar(),
                              const SizedBox(height: 10),
                              if (_selectedCategory != null)
                                KeyedSubtree(
                                  key: const ValueKey(
                                    'place-selected-category-title',
                                  ),
                                  child: _sectionTitle(
                                    _translateCategory(_selectedCategory!),
                                  ),
                                ),
                              const SizedBox(height: 12),
                            ],
                          ],
                        ),
                      ),
                    ),
                    if (_catalog.isNotEmpty)
                      _productFeedSliver(name, placeKind),
                    if (profile?.editorial case final editorial?
                        when editorial.isNotEmpty)
                      SliverPadding(
                        padding: const EdgeInsets.fromLTRB(20, 22, 20, 0),
                        sliver: SliverToBoxAdapter(
                          child: _buildAbout(editorial),
                        ),
                      ),
                    if (_hasContacts(profile))
                      SliverPadding(
                        padding: const EdgeInsets.fromLTRB(20, 22, 20, 0),
                        sliver: SliverToBoxAdapter(
                          child: _buildContacts(profile!),
                        ),
                      ),
                    if (profile != null && profile.openingHours.isNotEmpty)
                      SliverPadding(
                        padding: const EdgeInsets.fromLTRB(20, 22, 20, 0),
                        sliver: SliverToBoxAdapter(child: _buildHours(profile)),
                      ),
                  ],
                ),
              ),
              if (_loading)
                const SliverToBoxAdapter(
                  child: Padding(
                    padding: EdgeInsets.only(top: 24),
                    child: Center(
                      child: SizedBox(
                        width: 26,
                        height: 26,
                        child: CircularProgressIndicator(
                          strokeWidth: 2.5,
                          valueColor: AlwaysStoppedAnimation<Color>(
                            AccentColors.greenPrimary,
                          ),
                        ),
                      ),
                    ),
                  ),
                ),
              // Reserva de espaço para o card flutuante "Chamar carro".
              const SliverToBoxAdapter(child: SizedBox(height: 110)),
            ],
          ),
          if (widget.onRideHere != null)
            _floatingRideCard(distanceLabel, durationLabel),
        ],
      ),
    );
  }

  _PlaceKind _placeKind(PlacePrediction prediction, PlaceProfileData? profile) {
    final primaryCategories = [
      profile?.category ?? '',
      ...prediction.types,
      prediction.category,
    ];
    for (final category in primaryCategories) {
      final kind = _placeKindForCategory(category);
      if (kind != null) return kind;
    }
    for (final category in _menu?.categories ?? const []) {
      final kind = _placeKindForCategory(category.name);
      if (kind != null) return kind;
    }
    return _PlaceKind.other;
  }

  _PlaceKind? _placeKindForCategory(String rawCategory) {
    final category = rawCategory.toLowerCase();
    if (RegExp(r'pharmacy|drugstore|drogaria|farm[aá]cia').hasMatch(category)) {
      return _PlaceKind.pharmacy;
    }
    if (RegExp(
      r'medical|health|clinic|cl[ií]nica|doctor|dentist|consult[oó]rio|hospital',
    ).hasMatch(category)) {
      return _PlaceKind.healthcare;
    }
    if (RegExp(
      r'gas[_ ]station|fuel|posto|gasolina|combust[ií]vel',
    ).hasMatch(category)) {
      return _PlaceKind.fuel;
    }
    if (RegExp(r'hotel|lodging|hostel|motel|pousada').hasMatch(category)) {
      return _PlaceKind.hotel;
    }
    if (RegExp(r'gym|fitness|academia').hasMatch(category)) {
      return _PlaceKind.fitness;
    }
    if (RegExp(
      r'restaurant|food|cafe|bakery|pizza|burger|bar|lanchonete|restaurante|padaria|cafeteria|pizzaria|comida|lanche|bebida',
    ).hasMatch(category)) {
      return _PlaceKind.food;
    }
    return null;
  }

  // ── Capa ────────────────────────────────────────────────────────────────
  Widget _coverAppBar(String? cover, String name) {
    return SliverAppBar(
      expandedHeight: 220,
      pinned: true,
      stretch: true,
      backgroundColor: BrandColors.background,
      elevation: 0,
      leading: Padding(
        padding: const EdgeInsets.all(8),
        child: _circleAction(
          icon: Icons.arrow_back_rounded,
          onTap: () => Navigator.of(context).maybePop(),
        ),
      ),
      actions: [
        Padding(
          padding: const EdgeInsets.all(8),
          child: _circleAction(icon: Icons.share_outlined, onTap: _sharePlace),
        ),
        Padding(
          padding: const EdgeInsets.all(8),
          child: _circleAction(
            icon: Icons.place_rounded,
            onTap: () => _launch(
              _profile?.directionsUrl.isNotEmpty == true
                  ? _profile!.directionsUrl
                  : 'https://www.google.com/maps/search/?api=1&query=${Uri.encodeComponent(name)}',
            ),
          ),
        ),
      ],
      flexibleSpace: FlexibleSpaceBar(
        stretchModes: const [StretchMode.zoomBackground],
        background: Stack(
          fit: StackFit.expand,
          children: [
            if (cover != null)
              Image.network(
                cover,
                fit: BoxFit.cover,
                errorBuilder: (_, _, _) => _coverGradient(),
              )
            else
              _coverGradient(),
          ],
        ),
      ),
    );
  }

  Widget _coverGradient() => DecoratedBox(
    decoration: const BoxDecoration(
      gradient: LinearGradient(
        begin: Alignment.topLeft,
        end: Alignment.bottomRight,
        colors: [BrandColors.surfaceHigh, BrandColors.background],
      ),
    ),
    child: const Center(
      child: Icon(Icons.storefront_rounded, size: 64, color: BrandColors.ink),
    ),
  );

  Widget _circleAction({required IconData icon, required VoidCallback onTap}) {
    return Material(
      color: BrandColors.surface,
      shape: const CircleBorder(),
      clipBehavior: Clip.antiAlias,
      child: InkWell(
        onTap: onTap,
        child: Container(
          width: 48,
          height: 48,
          alignment: Alignment.center,
          child: Icon(icon, size: 20, color: BrandColors.ink),
        ),
      ),
    );
  }

  // ── Título de seção (estilo "Categories" / "Featured") ──────────────────
  Widget _sectionTitle(String text, {String? action}) {
    return Row(
      mainAxisAlignment: MainAxisAlignment.spaceBetween,
      children: [
        Text(
          text,
          style: const TextStyle(
            fontSize: 18,
            fontWeight: FontWeight.w800,
            color: AccentColors.ink,
          ),
        ),
        if (action != null)
          GestureDetector(
            onTap: () => setState(() => _selectedCategory = null),
            child: Text(
              action,
              style: const TextStyle(
                fontSize: 13,
                fontWeight: FontWeight.w700,
                color: AccentColors.greenDark,
              ),
            ),
          ),
      ],
    );
  }

  // ── Cabeçalho: título + chips ───────────────────────────────────────────
  Widget _buildHeader({
    required String name,
    required String? category,
    required String? rating,
    required int? ratingCount,
    required String? openLabel,
    required bool? openNow,
  }) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          name,
          style: const TextStyle(
            fontSize: 26,
            fontWeight: FontWeight.w800,
            color: AccentColors.ink,
            letterSpacing: -0.4,
          ),
        ),
        const SizedBox(height: 12),
        Wrap(
          spacing: 8,
          runSpacing: 8,
          crossAxisAlignment: WrapCrossAlignment.center,
          children: [
            if (category != null && category.isNotEmpty)
              _chip(
                icon: Icons.category_rounded,
                label: _translateCategory(category),
                bg: BrandColors.primary,
                fg: Colors.white,
              ),
            if (openLabel != null)
              _chip(
                icon: openNow == true
                    ? Icons.check_circle_rounded
                    : openNow == false
                    ? Icons.cancel_rounded
                    : Icons.schedule_rounded,
                label: openLabel,
                bg: openNow == true
                    ? Colors.transparent
                    : openNow == false
                    ? BrandColors.errorSurface
                    : BrandColors.surfaceHigh,
                fg: openNow == true
                    ? BrandColors.positive
                    : openNow == false
                    ? BrandColors.error
                    : BrandColors.ink,
              ),
            if (rating != null) _ratingPill(rating, ratingCount),
          ],
        ),
      ],
    );
  }

  Widget _chip({
    required IconData icon,
    required String label,
    required Color bg,
    required Color fg,
  }) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 7),
      decoration: BoxDecoration(
        color: bg,
        borderRadius: BorderRadius.circular(20),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Icon(icon, size: 14, color: fg),
          const SizedBox(width: 5),
          Text(
            label,
            style: TextStyle(
              fontSize: 12.5,
              fontWeight: FontWeight.w700,
              color: fg,
            ),
          ),
        ],
      ),
    );
  }

  Widget _ratingPill(String rating, int? count) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 7),
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(20),
        border: Border.all(color: AccentColors.yellowPrimary, width: 1.5),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          const Icon(
            Icons.star_rounded,
            size: 15,
            color: AccentColors.yellowPrimary,
          ),
          const SizedBox(width: 4),
          Text(
            rating,
            style: const TextStyle(
              fontSize: 12.5,
              fontWeight: FontWeight.w800,
              color: AccentColors.ink,
            ),
          ),
          if (count != null && count > 0) ...[
            const SizedBox(width: 3),
            Text(
              '($count)',
              style: const TextStyle(fontSize: 11, color: AccentColors.muted),
            ),
          ],
        ],
      ),
    );
  }

  /// Traduz a categoria que vem do Google (em inglês) para português.
  String _translateCategory(String raw) {
    final key = raw.trim().toLowerCase();
    const map = <String, String>{
      'gym': 'Academia',
      'fitness': 'Academia',
      'pharmacy': 'Farmácia',
      'drugstore': 'Farmácia',
      'restaurant': 'Restaurante',
      'food': 'Alimentação',
      'cafe': 'Cafeteria',
      'bakery': 'Padaria',
      'bar': 'Bar',
      'supermarket': 'Supermercado',
      'grocery': 'Mercado',
      'store': 'Loja',
      'clothing_store': 'Moda',
      'shoe_store': 'Calçados',
      'electronics_store': 'Eletrônicos',
      'spa': 'Spa',
      'beauty_salon': 'Beleza',
      'hair_care': 'Beleza',
      'pet_store': 'Pet',
      'meal_delivery': 'Delivery',
      'hotel': 'Hotel',
      'lodging': 'Hospedagem',
      'hostel': 'Pousada',
      'gas_station': 'Posto de combustível',
      'fuel': 'Combustível',
      'doctor': 'Consultório médico',
      'medical_clinic': 'Clínica médica',
      'clinic': 'Clínica',
      'dentist': 'Dentista',
      'health': 'Saúde',
    };
    return map[key] ?? _capitalize(raw);
  }

  String _capitalize(String text) {
    final t = text.trim();
    if (t.isEmpty) return t;
    return t[0].toUpperCase() + t.substring(1);
  }

  // ── Card de informações (endereço / WhatsApp) ───────────────────────────
  Widget _buildInfoCard(PlaceProfileData? profile, PlacePrediction p) {
    final address = (profile?.address.isNotEmpty == true)
        ? profile!.address
        : p.description;
    final phone = profile?.phone;
    return Container(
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
          if (address.isNotEmpty)
            _infoTile(
              icon: const Icon(Icons.location_on_rounded),
              iconBg: AccentColors.greenLight,
              iconFg: AccentColors.greenDark,
              label: address,
              onTap: () => _launch(
                _profile?.directionsUrl.isNotEmpty == true
                    ? _profile!.directionsUrl
                    : 'https://www.google.com/maps/search/?api=1&query=${Uri.encodeComponent(address)}',
              ),
            ),
          if (address.isNotEmpty && phone != null && phone.isNotEmpty)
            const Divider(height: 1, indent: 18, color: Color(0xFF424040)),
          if (phone != null && phone.isNotEmpty)
            _infoTile(
              icon: const RemoteAssetImage(
                assetPath: 'assets/icon/icons8-whatsapp-50.png',
                width: 24,
                height: 24,
              ),
              iconBg: AccentColors.greenLight,
              iconFg: AccentColors.whatsappGreen,
              label: 'Click aqui para mandar mensagem',
              onTap: () => _launch(
                'https://wa.me/${phone.replaceAll(RegExp(r"[^0-9]"), "")}',
              ),
            ),
        ],
      ),
    );
  }

  Widget _infoTile({
    required Widget icon,
    required Color iconBg,
    required Color iconFg,
    required String label,
    VoidCallback? onTap,
  }) {
    return InkWell(
      onTap: onTap,
      borderRadius: BorderRadius.circular(22),
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 18, vertical: 11),
        child: Row(
          children: [
            Container(
              width: 40,
              height: 40,
              decoration: BoxDecoration(color: iconBg, shape: BoxShape.circle),
              child: Center(
                child: IconTheme.merge(
                  data: IconThemeData(color: iconFg, size: 20),
                  child: icon,
                ),
              ),
            ),
            const SizedBox(width: 14),
            Expanded(
              child: Text(
                label,
                maxLines: 2,
                overflow: TextOverflow.ellipsis,
                style: const TextStyle(
                  fontSize: 14.5,
                  fontWeight: FontWeight.w600,
                  color: AccentColors.ink,
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }

  // ── About ──────────────────────────────────────────────────────────────
  Widget _buildAbout(String editorial) {
    return Container(
      width: double.infinity,
      padding: const EdgeInsets.all(18),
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
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Container(
                width: 28,
                height: 28,
                decoration: const BoxDecoration(
                  color: AccentColors.greenLight,
                  shape: BoxShape.circle,
                ),
                child: const Icon(
                  Icons.info_outline_rounded,
                  size: 16,
                  color: AccentColors.greenDark,
                ),
              ),
              const SizedBox(width: 8),
              const Text(
                'Sobre',
                style: TextStyle(
                  fontSize: 15,
                  fontWeight: FontWeight.w800,
                  color: AccentColors.ink,
                ),
              ),
            ],
          ),
          const SizedBox(height: 10),
          Text(
            editorial,
            style: const TextStyle(
              fontSize: 14,
              height: 1.55,
              color: AccentColors.muted,
            ),
          ),
        ],
      ),
    );
  }

  // ── Menu horizontal de categorias (estilo "Categories") ────────────────
  Widget _categoryBar() {
    final cats = _categories;
    return SizedBox(
      key: const ValueKey('place-category-carousel'),
      height: 96,
      child: ListView.separated(
        scrollDirection: Axis.horizontal,
        itemCount: cats.length + 1,
        separatorBuilder: (_, _) => const SizedBox(width: 18),
        itemBuilder: (context, index) {
          if (index == 0) {
            final selected = _selectedCategory == null;
            return _categoryItem(
              image: _categoryImageFor(null),
              label: 'Todos',
              selected: selected,
              onTap: () => setState(() => _selectedCategory = null),
            );
          }
          final c = cats[index - 1];
          final selected = _selectedCategory == c;
          return _categoryItem(
            image: _categoryImageFor(c),
            label: _translateCategory(c),
            selected: selected,
            onTap: () =>
                setState(() => _selectedCategory = selected ? null : c),
          );
        },
      ),
    );
  }

  Widget _categoryItem({
    required String image,
    required String label,
    required bool selected,
    required VoidCallback onTap,
  }) {
    return GestureDetector(
      onTap: onTap,
      child: SizedBox(
        width: 72,
        child: Column(
          children: [
            AnimatedContainer(
              duration: const Duration(milliseconds: 180),
              width: 58,
              height: 58,
              decoration: BoxDecoration(
                color: Colors.white,
                shape: BoxShape.circle,
                border: selected
                    ? Border.all(color: AccentColors.greenPrimary, width: 3)
                    : null,
                boxShadow: [
                  BoxShadow(
                    color: Colors.black.withValues(alpha: 0.15),
                    blurRadius: 10,
                    offset: const Offset(0, 4),
                  ),
                ],
              ),
              child: ClipOval(
                child: image.isEmpty
                    ? const ColoredBox(color: AccentColors.greenLight)
                    : Image.network(
                        image,
                        width: 58,
                        height: 58,
                        fit: BoxFit.cover,
                        errorBuilder: (_, _, _) =>
                            const ColoredBox(color: AccentColors.greenLight),
                      ),
              ),
            ),
            const SizedBox(height: 8),
            Text(
              label,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              textAlign: TextAlign.center,
              style: TextStyle(
                fontSize: 11.5,
                fontWeight: selected ? FontWeight.w800 : FontWeight.w600,
                color: selected ? AccentColors.greenDark : AccentColors.muted,
              ),
            ),
          ],
        ),
      ),
    );
  }

  String _categoryImageFor(String? category) {
    final items = category == null
        ? _catalog
        : _catalog.where((item) => item.category == category);
    return items.where((item) => item.image.isNotEmpty).firstOrNull?.image ??
        _catalog.where((item) => item.image.isNotEmpty).firstOrNull?.image ??
        '';
  }

  // ── Feed de produtos/serviços em cards individuais ─────────────────────
  Widget _productFeedEmpty() {
    return Container(
      width: double.infinity,
      padding: const EdgeInsets.symmetric(vertical: 32),
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(22),
      ),
      child: const Center(
        child: Text(
          'Nenhum item nesta categoria ainda.',
          style: TextStyle(
            color: AccentColors.muted,
            fontWeight: FontWeight.w600,
          ),
        ),
      ),
    );
  }

  Widget _productFeedSliver(String establishmentName, _PlaceKind placeKind) {
    final items = _visibleItems;
    if (items.isEmpty) {
      return SliverToBoxAdapter(child: _productFeedEmpty());
    }
    return SliverList(
      delegate: SliverChildBuilderDelegate(
        (context, index) => Padding(
          padding: EdgeInsets.only(bottom: index == items.length - 1 ? 0 : 18),
          child: _productPostCard(items[index], establishmentName, placeKind),
        ),
        childCount: items.length,
      ),
    );
  }

  Widget _productPostCard(
    _CatalogItem item,
    String establishmentName,
    _PlaceKind placeKind,
  ) {
    final cover = _profile?.coverUrl;
    final avatarLetter = establishmentName.trim().isNotEmpty
        ? establishmentName.trim()[0].toUpperCase()
        : 'L';

    return Container(
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(22),
        border: Border.all(color: const Color(0xFFE9EAEC)),
        boxShadow: [
          BoxShadow(
            color: Colors.black.withValues(alpha: 0.04),
            blurRadius: 16,
            offset: const Offset(0, 5),
          ),
        ],
      ),
      clipBehavior: Clip.antiAlias,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(14, 12, 14, 12),
            child: Row(
              children: [
                Container(
                  width: 42,
                  height: 42,
                  padding: const EdgeInsets.all(2),
                  decoration: const BoxDecoration(
                    shape: BoxShape.circle,
                    gradient: LinearGradient(
                      colors: [
                        AccentColors.greenDark,
                        AccentColors.yellowLight,
                      ],
                    ),
                  ),
                  child: ClipOval(
                    child: cover != null && cover.isNotEmpty
                        ? Image.network(
                            cover,
                            fit: BoxFit.cover,
                            errorBuilder: (_, _, _) =>
                                _placeAvatarFallback(avatarLetter),
                          )
                        : _placeAvatarFallback(avatarLetter),
                  ),
                ),
                const SizedBox(width: 10),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        establishmentName,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: const TextStyle(
                          fontSize: 14,
                          fontWeight: FontWeight.w800,
                          color: AccentColors.ink,
                        ),
                      ),
                      const SizedBox(height: 2),
                      Text(
                        _translateCategory(item.category),
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: const TextStyle(
                          fontSize: 12,
                          color: AccentColors.muted,
                          fontWeight: FontWeight.w500,
                        ),
                      ),
                    ],
                  ),
                ),
              ],
            ),
          ),
          AspectRatio(
            aspectRatio: placeKind.imageAspectRatio,
            child: item.image.isEmpty
                ? ColoredBox(
                    color: AccentColors.greenLight,
                    child: Center(
                      child: Icon(
                        placeKind.itemIcon,
                        size: 42,
                        color: AccentColors.greenDark,
                      ),
                    ),
                  )
                : Image.network(
                    item.image,
                    fit: BoxFit.cover,
                    errorBuilder: (_, _, _) => const ColoredBox(
                      color: AccentColors.greenLight,
                      child: Icon(
                        Icons.image_not_supported_outlined,
                        color: AccentColors.greenDark,
                      ),
                    ),
                  ),
          ),
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 14, 16, 16),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  item.name,
                  maxLines: 3,
                  overflow: TextOverflow.ellipsis,
                  style: const TextStyle(
                    fontSize: 17,
                    height: 1.25,
                    fontWeight: FontWeight.w800,
                    color: AccentColors.ink,
                  ),
                ),
                const SizedBox(height: 10),
                if (item.description.trim().isNotEmpty) ...[
                  Text(
                    item.description,
                    maxLines: 3,
                    overflow: TextOverflow.ellipsis,
                    style: const TextStyle(
                      fontSize: 13,
                      height: 1.4,
                      color: AccentColors.muted,
                    ),
                  ),
                  const SizedBox(height: 10),
                ],
                Row(
                  crossAxisAlignment: CrossAxisAlignment.center,
                  children: [
                    Expanded(
                      child: Text(
                        item.price,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: const TextStyle(
                          fontSize: 20,
                          fontWeight: FontWeight.w900,
                          color: AccentColors.greenDark,
                        ),
                      ),
                    ),
                    if (item.priceOriginal != null) ...[
                      const SizedBox(width: 8),
                      Text(
                        item.priceOriginal!,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: const TextStyle(
                          fontSize: 13,
                          fontWeight: FontWeight.w600,
                          color: AccentColors.muted,
                          decoration: TextDecoration.lineThrough,
                        ),
                      ),
                    ],
                  ],
                ),
                const SizedBox(height: 12),
                SizedBox(
                  width: double.infinity,
                  child: _orderButton(item, placeKind),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }

  Widget _placeAvatarFallback(String letter) {
    return ColoredBox(
      color: AccentColors.greenLight,
      child: Center(
        child: Text(
          letter,
          style: const TextStyle(
            color: AccentColors.ink,
            fontWeight: FontWeight.w800,
          ),
        ),
      ),
    );
  }

  Widget _orderButton(_CatalogItem item, _PlaceKind placeKind) {
    return Material(
      color: AccentColors.yellowPrimary1,
      borderRadius: BorderRadius.circular(14),
      child: InkWell(
        borderRadius: BorderRadius.circular(14),
        onTap: () => _order(item, placeKind),
        child: Padding(
          padding: const EdgeInsets.symmetric(vertical: 12, horizontal: 10),
          child: Row(
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              const RemoteAssetImage(
                assetPath: 'assets/icon/icons8-whatsapp-50.png',
                width: 18,
                height: 18,
              ),
              const SizedBox(width: 7),
              Text(
                placeKind.itemAction,
                textAlign: TextAlign.center,
                style: const TextStyle(
                  fontSize: 13.5,
                  fontWeight: FontWeight.w800,
                  color: Colors.white,
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  // ── Pedir item (abre WhatsApp) ──────────────────────────────────────────
  // TODO(marketplace): quando houver carrinho/pedido no backend, trocar por
  // a criação do pedido; por enquanto, conversa direta no WhatsApp.
  void _order(_CatalogItem item, _PlaceKind placeKind) {
    final whatsapp =
        _whatsappUrl(_profile?.social.whatsapp) ??
        _whatsappUrl(_profile?.phone);
    if (whatsapp == null) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text(
            'Este estabelecimento ainda não tem contato disponível.',
          ),
        ),
      );
      return;
    }
    final price = item.price.trim().isEmpty
        ? ''
        : ' (preço informado: ${item.price})';
    final message = switch (placeKind) {
      _PlaceKind.food =>
        'Olá! Tenho interesse no item: ${item.name} (${item.price}).',
      _PlaceKind.pharmacy =>
        'Olá! Gostaria de consultar a disponibilidade de ${item.name}$price.',
      _PlaceKind.fitness =>
        'Olá! Gostaria de consultar horários e valores para ${item.name}$price.',
      _PlaceKind.hotel =>
        'Olá! Gostaria de consultar disponibilidade e valores para ${item.name}$price.',
      _PlaceKind.fuel =>
        'Olá! Gostaria de consultar preços e disponibilidade de ${item.name}$price.',
      _PlaceKind.healthcare =>
        'Olá! Gostaria de informações e horários para ${item.name}$price.',
      _PlaceKind.other => 'Olá! Tenho interesse no item: ${item.name}$price.',
    };
    final whatsappUrl =
        _whatsappUrl(_profile?.social.whatsapp, message: message) ??
        _whatsappUrl(_profile?.phone, message: message);
    if (whatsappUrl != null) _launch(whatsappUrl);
  }

  Widget _menuLoadError() {
    return Container(
      width: double.infinity,
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(18),
        border: Border.all(color: const Color(0xFFE4E7EC)),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          const Text(
            'Não foi possível carregar o cardápio.',
            style: TextStyle(
              fontWeight: FontWeight.w700,
              color: AccentColors.ink,
            ),
          ),
          const SizedBox(height: 8),
          TextButton.icon(
            onPressed: _loading ? null : _load,
            icon: const Icon(Icons.refresh_rounded),
            label: const Text('Tentar novamente'),
          ),
        ],
      ),
    );
  }

  // ── Contatos (linha horizontal) ─────────────────────────────────────────
  Widget _buildContacts(PlaceProfileData p) {
    final actions = <Widget>[];
    final whatsappUrl =
        _whatsappUrl(p.social.whatsapp) ?? _whatsappUrl(p.phone);
    if (whatsappUrl != null) {
      actions.add(
        _contactCircle(
          icon: const RemoteAssetImage(
            assetPath: 'assets/icon/icons8-whatsapp-50.png',
            width: 24,
            height: 24,
          ),
          color: AccentColors.whatsappGreen,
          label: 'WhatsApp',
          onTap: () => _launch(whatsappUrl),
        ),
      );
    }
    if (_hasValue(p.social.instagram)) {
      actions.add(
        _contactCircle(
          icon: const FaIcon(FontAwesomeIcons.instagram),
          color: const Color(0xFFC13584),
          label: 'Instagram',
          onTap: () => _launch(p.social.instagram!),
        ),
      );
    }
    if (_hasValue(p.social.facebook)) {
      actions.add(
        _contactCircle(
          icon: const FaIcon(FontAwesomeIcons.facebook),
          color: const Color(0xFF1877F2),
          label: 'Facebook',
          onTap: () => _launch(p.social.facebook!),
        ),
      );
    }
    if (_hasValue(p.social.orderUrl)) {
      actions.add(
        _contactCircle(
          icon: const FaIcon(FontAwesomeIcons.bowlFood),
          color: const Color(0xFFEA1D2C),
          label: 'Pedir online',
          onTap: () => _launch(p.social.orderUrl!),
        ),
      );
    }
    if (_hasValue(p.social.email)) {
      actions.add(
        _contactCircle(
          icon: const FaIcon(FontAwesomeIcons.envelope),
          color: AccentColors.yellowDark,
          label: 'E-mail',
          onTap: () => _launch('mailto:${p.social.email}'),
        ),
      );
    }
    if (actions.isEmpty) return const SizedBox.shrink();
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        _sectionTitle('Contatos'),
        const SizedBox(height: 12),
        SizedBox(
          height: 78,
          child: ListView.separated(
            scrollDirection: Axis.horizontal,
            itemCount: actions.length,
            separatorBuilder: (_, _) => const SizedBox(width: 20),
            itemBuilder: (context, i) => actions[i],
          ),
        ),
      ],
    );
  }

  Widget _contactCircle({
    required Widget icon,
    required Color color,
    required String label,
    required VoidCallback onTap,
  }) {
    return GestureDetector(
      onTap: onTap,
      child: SizedBox(
        width: 64,
        child: Column(
          children: [
            Container(
              width: 50,
              height: 50,
              decoration: BoxDecoration(color: color, shape: BoxShape.circle),
              child: IconTheme.merge(
                data: IconThemeData(color: Colors.white, size: 22),
                child: icon,
              ),
            ),
            const SizedBox(height: 6),
            Text(
              label,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: const TextStyle(
                fontSize: 10.5,
                fontWeight: FontWeight.w600,
                color: AccentColors.muted,
              ),
            ),
          ],
        ),
      ),
    );
  }

  // ── Horários ───────────────────────────────────────────────────────────
  Widget _buildHours(PlaceProfileData profile) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        _sectionTitle('Horários de funcionamento'),
        const SizedBox(height: 12),
        Container(
          padding: const EdgeInsets.all(16),
          decoration: BoxDecoration(
            color: BrandColors.background,
            borderRadius: BorderRadius.circular(BrandColors.radiusCard),
            border: Border.all(color: BrandColors.inputBorder),
          ),
          child: HoursSection(
            openingHours: profile.openingHours,
            openNow: profile.openNow,
          ),
        ),
      ],
    );
  }

  // ── Card flutuante compacto "Chamar carro" (sempre visível) ────────────
  Widget _floatingRideCard(String distanceLabel, String durationLabel) {
    return Positioned(
      left: 16,
      right: 16,
      bottom: 16,
      child: SafeArea(
        top: false,
        child: Material(
          color: BrandColors.primary,
          elevation: 6,
          borderRadius: BorderRadius.circular(BrandColors.radiusButton),
          child: InkWell(
            borderRadius: BorderRadius.circular(BrandColors.radiusButton),
            onTap: widget.onRideHere,
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 18, vertical: 12),
              child: Row(
                children: [
                  const Icon(
                    Icons.directions_car_filled_rounded,
                    color: Colors.white,
                  ),
                  const SizedBox(width: 10),
                  Expanded(
                    child: Column(
                      mainAxisSize: MainAxisSize.min,
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        const Text(
                          'Chamar carro ate aqui',
                          style: TextStyle(
                            fontWeight: FontWeight.w800,
                            color: Colors.white,
                          ),
                        ),
                        if (distanceLabel.isNotEmpty ||
                            durationLabel.isNotEmpty) ...[
                          const SizedBox(height: 2),
                          Text(
                            [
                              distanceLabel,
                              durationLabel,
                            ].where((value) => value.isNotEmpty).join(' • '),
                            style: const TextStyle(
                              fontSize: 12,
                              color: Colors.white70,
                            ),
                          ),
                        ],
                      ],
                    ),
                  ),
                  const Icon(Icons.chevron_right, color: Colors.white),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }

  bool _hasContacts(PlaceProfileData? p) {
    if (p == null) return false;
    return _whatsappUrl(p.social.whatsapp) != null ||
        _whatsappUrl(p.phone) != null ||
        _hasValue(p.social.instagram) ||
        _hasValue(p.social.facebook) ||
        _hasValue(p.social.orderUrl) ||
        _hasValue(p.social.email);
  }
}
