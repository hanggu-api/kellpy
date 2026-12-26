import 'dart:async';
import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:go_router/go_router.dart';
import 'package:latlong2/latlong.dart';
import 'package:provider/provider.dart';
import 'package:share_plus/share_plus.dart';
import 'package:url_launcher/url_launcher.dart';
import 'package:uuid/uuid.dart';
import 'package:video_player/video_player.dart';

import '../models/store.dart';
import '../blocs/store_cart/store_cart_bloc.dart';
import '../blocs/store_cart/store_cart_event.dart';
import '../providers/auth_provider.dart';
import '../providers/location_provider.dart';
import '../services/store_cart.dart';
import '../services/maps_service.dart';
import '../services/store_service.dart';
import '../theme/app_appearance.dart';
import '../utils/app_logger.dart';
import '../utils/perf_monitor.dart';
import '../utils/food_store_policy.dart';
import '../utils/store_order_availability.dart';
import 'app_ui/app_dialog.dart';
import 'place_group_config.dart';
import 'fresh_buyer_storefront_widgets.dart';
import 'delivery_location_picker.dart';
import 'ride_payment_method_selector.dart';
import 'app_ui/app_button.dart';
import 'app_ui/app_quantity_stepper.dart';
import 'remote_asset_image.dart';
import 'optimized_network_image.dart';

class _StorefrontColors {
  static const ink = FreshBuyerStorefrontTheme.ink;
  static const muted = FreshBuyerStorefrontTheme.muted;
  static const background = FreshBuyerStorefrontTheme.surface;
  static const foodAccent = AppAppearance.appearanceColorFF5A0DB5;
  static const foodAccentSurface = AppAppearance.appearanceColorFFF2E8FA;
}

class StoreProductPage extends StatefulWidget {
  final PlaceCatalogItem product;
  final String storeKey;
  final String? storeSlug;
  final String storeName;
  final String? storePhone;
  final String? storeBrandColor;
  final String storeType;
  final bool foodMenuStore;
  final bool? storeOpenNow;
  final List<String> storeOpeningHours;
  final bool deliveryEnabled;
  final bool? pickupEnabled;
  final StoreService? storeService;
  final bool readOnly;
  final bool isFavorite;
  final Future<bool> Function(String productId, bool favorite)?
  onFavoriteChanged;

  const StoreProductPage({
    super.key,
    required this.product,
    required this.storeKey,
    this.storeSlug,
    required this.storeName,
    required this.storePhone,
    this.storeBrandColor,
    this.storeType = 'retail',
    this.foodMenuStore = false,
    this.storeOpenNow,
    this.storeOpeningHours = const [],
    this.deliveryEnabled = true,
    this.pickupEnabled,
    this.storeService,
    this.readOnly = false,
    this.isFavorite = false,
    this.onFavoriteChanged,
  });

  @override
  State<StoreProductPage> createState() => _StoreProductPageState();
}

class _StoreProductPageState extends State<StoreProductPage> {
  final Map<String, Set<String>> _selectedOptions = {};
  final _noteController = TextEditingController();
  int _quantity = 1;
  bool _descriptionExpanded = false;
  bool _foodMenuLoading = false;
  String? _foodMenuError;
  StoreCatalogData? _foodCatalog;
  String? _selectedBeverageId;
  String? _selectedAccompanimentId;
  late bool _isFavorite;
  bool _savingFavorite = false;

  List<StoreProductMedia> get _productMedia {
    if (widget.product.media.isNotEmpty) {
      return [...widget.product.media]
        ..sort((first, second) => first.position.compareTo(second.position));
    }
    if (widget.product.image.trim().isEmpty) return const [];
    return [
      StoreProductMedia(
        id: 'legacy-image',
        mediaType: 'IMAGE',
        url: widget.product.image,
      ),
    ];
  }

  @override
  void initState() {
    super.initState();
    _isFavorite = widget.isFavorite;
    if (_canLoadFoodMenu) {
      unawaited(_loadFoodCatalog());
    }
  }

  @override
  void dispose() {
    _noteController.dispose();
    super.dispose();
  }

  bool get _isFoodStore {
    return widget.foodMenuStore || isFoodMenuType(widget.storeType);
  }

  bool get _isPharmacyStore =>
      FreshBuyerStorefrontTheme.isPharmacyType(widget.storeType);

  bool get _canLoadFoodMenu =>
      _isFoodStore &&
      !widget.readOnly &&
      widget.storeService != null &&
      (widget.storeSlug?.trim().isNotEmpty ?? false);

  Map<String, StoreCategory> get _foodCategoriesById => {
    for (final category in _foodCatalog?.categories ?? const [])
      category.id: category,
  };

  List<StoreProduct> get _availableFoodProducts {
    final categories = _foodCategoriesById;
    return (_foodCatalog?.products ?? const [])
        .where(
          (product) =>
              product.active &&
              (!product.trackInventory || product.stockQuantity > 0) &&
              product.id != widget.product.productKey &&
              (product.categoryId == null ||
                  categories[product.categoryId]?.active != false),
        )
        .toList(growable: false);
  }

  String _foodProductLabels(StoreProduct product) {
    final category = product.categoryId == null
        ? null
        : _foodCategoriesById[product.categoryId];
    return _normalizeFoodLabel(
      [
        product.name,
        product.category ?? '',
        category?.name ?? '',
        category?.slug ?? '',
      ].join(' '),
    );
  }

  List<StoreProduct> get _foodBeverages {
    final indexed = _availableFoodProducts.indexed
        .where((entry) => _isFoodBeverage(_foodProductLabels(entry.$2)))
        .toList();
    indexed.sort((first, second) {
      final rank = _beverageOrder(
        first.$2,
      ).compareTo(_beverageOrder(second.$2));
      return rank == 0 ? first.$1.compareTo(second.$1) : rank;
    });
    return indexed.map((entry) => entry.$2).toList(growable: false);
  }

  List<StoreProduct> get _foodAccompaniments => _availableFoodProducts
      .where((product) => _isFoodAccompaniment(_foodProductLabels(product)))
      .toList(growable: false);

  bool get _showFoodMenuAddOns =>
      _canLoadFoodMenu &&
      (_foodMenuLoading ||
          _foodMenuError != null ||
          _foodBeverages.isNotEmpty ||
          _foodAccompaniments.isNotEmpty);

  int? get _totalPriceCents {
    final unitPrice = _unitPriceCents;
    if (unitPrice == null) return null;
    final beverage = _selectedFoodProduct(_foodBeverages, _selectedBeverageId);
    final accompaniment = _selectedFoodProduct(
      _foodAccompaniments,
      _selectedAccompanimentId,
    );
    final total =
        unitPrice +
        (beverage?.priceCents ?? 0) +
        (accompaniment?.priceCents ?? 0);
    return (total * _quantity).toInt();
  }

  StoreProduct? _selectedFoodProduct(
    List<StoreProduct> products,
    String? selectedId,
  ) {
    for (final product in products) {
      if (product.id == selectedId) return product;
    }
    return null;
  }

  Future<void> _loadFoodCatalog() async {
    setState(() {
      _foodMenuLoading = true;
      _foodMenuError = null;
    });
    try {
      final catalog = await widget.storeService!.getCatalog(
        widget.storeSlug!.trim(),
      );
      if (!mounted) return;
      setState(() {
        _foodCatalog = catalog;
        _foodMenuLoading = false;
        if (!_foodBeverages.any(
          (product) => product.id == _selectedBeverageId,
        )) {
          _selectedBeverageId = null;
        }
        if (!_foodAccompaniments.any(
          (product) => product.id == _selectedAccompanimentId,
        )) {
          _selectedAccompanimentId = null;
        }
      });
    } catch (error, stack) {
      AppLogger.error(
        'StoreProductPage',
        'Não foi possível carregar o cardápio para os complementos.',
        error: error,
        stack: stack,
      );
      if (!mounted) return;
      setState(() {
        _foodMenuLoading = false;
        _foodMenuError = 'Não foi possível carregar o cardápio agora.';
      });
    }
  }

  static String _normalizeFoodLabel(String value) => value
      .toLowerCase()
      .replaceAll(RegExp('[áàâãä]'), 'a')
      .replaceAll(RegExp('[éèêë]'), 'e')
      .replaceAll(RegExp('[íìîï]'), 'i')
      .replaceAll(RegExp('[óòôõö]'), 'o')
      .replaceAll(RegExp('[úùûü]'), 'u')
      .replaceAll('ç', 'c');

  static bool _isFoodBeverage(String label) =>
      label.contains('refrigerante') ||
      label.contains('bebida') ||
      label.contains('suco') ||
      label.contains('agua') ||
      label.contains('cerveja') ||
      label.contains('beer') ||
      label.contains('drink') ||
      label.contains('soda') ||
      label.contains('juice');

  int _beverageOrder(StoreProduct product) {
    final label = _foodProductLabels(product);
    if (label.contains('cerveja') || label.contains('beer')) return 2;
    final name = _normalizeFoodLabel(product.name);
    if (name.contains('agua') ||
        name.contains('water') ||
        name.contains('suco') ||
        name.contains('juice')) {
      return 1;
    }
    if (label.contains('refrigerante') || label.contains('soda')) return 0;
    return 1;
  }

  static bool _isFoodAccompaniment(String label) =>
      label.contains('acompanh') ||
      label.contains('entrada') ||
      label.contains('fritas') ||
      label.contains('batata') ||
      label.contains('porcao') ||
      label.contains('aperitivo') ||
      label.contains('adicional') ||
      label.contains('side');

  Future<void> _toggleProductFavorite() async {
    final productId = widget.product.productKey;
    if (_savingFavorite || productId.trim().isEmpty) return;
    final nextFavorite = !_isFavorite;
    setState(() => _savingFavorite = true);
    try {
      final changed = widget.onFavoriteChanged == null
          ? await _setProductFavoriteDirectly(productId, nextFavorite)
          : await widget.onFavoriteChanged!(productId, nextFavorite);
      if (changed && mounted) {
        setState(() => _isFavorite = nextFavorite);
      }
    } finally {
      if (mounted) setState(() => _savingFavorite = false);
    }
  }

  Future<bool> _setProductFavoriteDirectly(
    String productId,
    bool favorite,
  ) async {
    final service = widget.storeService;
    if (service == null) return false;
    try {
      await service.setProductFavorite(
        productId: productId,
        favorite: favorite,
      );
      return true;
    } catch (error, stack) {
      AppLogger.error(
        'StoreProductPage',
        'Não foi possível atualizar o favorito do produto.',
        error: error,
        stack: stack,
      );
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(
            content: Text('Não foi possível atualizar este favorito.'),
          ),
        );
      }
      return false;
    }
  }

  Future<void> _shareFoodProduct() async {
    try {
      await SharePlus.instance.share(
        ShareParams(
          text: 'Confira ${widget.product.name} no ${widget.storeName}.',
        ),
      );
    } catch (error, stack) {
      AppLogger.warn(
        'StoreProductPage',
        'Não foi possível compartilhar o prato.',
        error: error,
        stack: stack,
      );
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(content: Text('Não foi possível compartilhar agora.')),
        );
      }
    }
  }

  bool _isIngredientRemovalGroup(PlaceMenuOptionGroupData group) =>
      _isFoodStore && group.isIngredientRemovalGroup;

  List<PlaceMenuOptionData> get _options => [
    for (final group in widget.product.optionGroups)
      for (final option in group.options)
        if (_selectedOptions[group.id]?.contains(option.id) == true)
          _isIngredientRemovalGroup(group)
              ? PlaceMenuOptionData(
                  id: option.id,
                  name: 'Sem ${option.name}',
                  priceCents: 0,
                )
              : option,
  ];

  bool get _hasValidSelections => widget.product.optionGroups.every((group) {
    final selected = _selectedOptions[group.id] ?? const <String>{};
    final isRemovalGroup = _isIngredientRemovalGroup(group);
    final maxSelections = isRemovalGroup
        ? group.options.length
        : group.maxSelections;
    return (isRemovalGroup || !group.required || selected.isNotEmpty) &&
        selected.length <= maxSelections;
  });

  StoreOrderAvailability get _storeOrderAvailability =>
      StoreOrderAvailability.resolve(
        openNow: widget.storeOpenNow,
        openingHours: widget.storeOpeningHours,
      );

  bool get _canOrderFromStore =>
      !_isFoodStore || _storeOrderAvailability.canOrder;

  int? get _unitPriceCents {
    final base =
        widget.product.priceCents ?? parseStorePriceCents(widget.product.price);
    if (base == null) return null;
    return _options.fold<int>(base, (sum, option) => sum + option.priceCents);
  }

  @override
  Widget build(BuildContext context) {
    final product = widget.product;
    final descriptionWords = product.description.trim().isEmpty
        ? const <String>[]
        : product.description.trim().split(RegExp(r'\s+'));
    final hasExpandableDescription =
        _isFoodStore && descriptionWords.length > 30;
    final displayedDescription =
        hasExpandableDescription && !_descriptionExpanded
        ? '${descriptionWords.take(30).join(' ')}…'
        : product.description;
    final unitPrice = _unitPriceCents;
    final total = _totalPriceCents;
    return FreshBuyerStorefrontTheme.wrap(
      context,
      Scaffold(
        backgroundColor: _isFoodStore
            ? FreshBuyerStorefrontTheme.card
            : _StorefrontColors.background,
        body: CustomScrollView(
          slivers: [
            SliverAppBar(
              pinned: !_isFoodStore,
              automaticallyImplyLeading: !_isFoodStore,
              expandedHeight: _isFoodStore ? 196 : 340,
              backgroundColor: _isFoodStore
                  ? AppAppearance.paletteTransparent
                  : _StorefrontColors.background,
              foregroundColor: _isFoodStore ? AppAppearance.paletteWhite : null,
              systemOverlayStyle: _isFoodStore
                  ? SystemUiOverlayStyle.light
                  : null,
              leading: _isFoodStore
                  ? IconButton(
                      tooltip: 'Voltar',
                      onPressed: () => Navigator.of(context).maybePop(),
                      style: AppAppearance.iconButtonStyle(
                        backgroundColor: AppAppearance.paletteBlack54,
                        foregroundColor: AppAppearance.paletteWhite,
                        minimumSize: const Size(48, 48),
                        shape: const CircleBorder(),
                      ),
                      icon: const Icon(Icons.arrow_back_rounded),
                    )
                  : null,
              title: _isFoodStore
                  ? null
                  : Text(
                      _isPharmacyStore
                          ? 'Detalhes do medicamento'
                          : 'Detalhes do produto',
                    ),
              actions: _isFoodStore
                  ? [
                      IconButton(
                        tooltip: _isFavorite
                            ? 'Remover dos favoritos'
                            : 'Favoritar produto',
                        onPressed:
                            _savingFavorite ||
                                (widget.storeService == null &&
                                    widget.onFavoriteChanged == null)
                            ? null
                            : _toggleProductFavorite,
                        style: AppAppearance.iconButtonStyle(
                          backgroundColor: AppAppearance.paletteBlack54,
                          foregroundColor: _isFavorite
                              ? AppAppearance.appearanceColorFFFF6980
                              : AppAppearance.paletteWhite,
                          minimumSize: const Size(48, 48),
                          shape: const CircleBorder(),
                        ),
                        icon: Icon(
                          _isFavorite
                              ? Icons.favorite_rounded
                              : Icons.favorite_border_rounded,
                        ),
                      ),
                      IconButton(
                        tooltip: 'Compartilhar prato',
                        onPressed: _shareFoodProduct,
                        style: AppAppearance.iconButtonStyle(
                          backgroundColor: AppAppearance.paletteBlack54,
                          foregroundColor: AppAppearance.paletteWhite,
                          minimumSize: const Size(48, 48),
                          shape: const CircleBorder(),
                        ),
                        icon: const Icon(Icons.share_rounded),
                      ),
                    ]
                  : null,
              flexibleSpace: FlexibleSpaceBar(
                background: Stack(
                  fit: StackFit.expand,
                  children: [
                    _StoreProductMediaCarousel(
                      media: _productMedia,
                      productName: product.name,
                      category: product.category,
                      fallbackImageUrl: product.image,
                    ),
                    IgnorePointer(
                      child: DecoratedBox(
                        decoration: BoxDecoration(
                          gradient: LinearGradient(
                            begin: Alignment.topCenter,
                            end: Alignment.center,
                            colors: _isFoodStore
                                ? [
                                    AppAppearance.paletteBlack38,
                                    AppAppearance.paletteTransparent,
                                  ]
                                : [
                                    AppAppearance.colorBFFFFFFF,
                                    AppAppearance.color00FFFFFF,
                                  ],
                          ),
                        ),
                      ),
                    ),
                  ],
                ),
              ),
              bottom: _isFoodStore
                  ? PreferredSize(
                      preferredSize: const Size.fromHeight(24),
                      child: Container(
                        height: 24,
                        decoration: const BoxDecoration(
                          color: FreshBuyerStorefrontTheme.card,
                          borderRadius: BorderRadius.vertical(
                            top: Radius.circular(
                              AppAppearance.radiusExtraLarge,
                            ),
                          ),
                        ),
                      ),
                    )
                  : null,
            ),
            SliverPadding(
              padding: EdgeInsets.fromLTRB(
                AppAppearance.pageGutter(context) + AppAppearance.spacing10,
                AppAppearance.spacing22,
                AppAppearance.pageGutter(context) + AppAppearance.spacing10,
                AppAppearance.spacing30,
              ),
              sliver: SliverList(
                delegate: SliverChildListDelegate([
                  if (_isFoodStore) ...[
                    InkWell(
                      borderRadius: BorderRadius.circular(
                        AppAppearance.radiusLarge,
                      ),
                      onTap: () => Navigator.of(context).maybePop(),
                      child: Padding(
                        padding: const EdgeInsets.symmetric(
                          vertical: AppAppearance.spacing4,
                        ),
                        child: Row(
                          children: [
                            const Icon(
                              Icons.restaurant_rounded,
                              size: AppAppearance.layoutSize28,
                              color: _StorefrontColors.foodAccent,
                            ),
                            const SizedBox(width: AppAppearance.layoutSize10),
                            Expanded(
                              child: Text(
                                widget.storeName,
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: const TextStyle(
                                  color: _StorefrontColors.ink,
                                  fontSize: AppAppearance.fontSizeHeading,
                                  fontWeight: AppAppearance.fontWeightBold,
                                ),
                              ),
                            ),
                            const Icon(Icons.chevron_right_rounded),
                          ],
                        ),
                      ),
                    ),
                    const SizedBox(height: AppAppearance.layoutSize8),
                  ],
                  if (_isPharmacyStore) ...[
                    Row(
                      children: [
                        const Icon(
                          Icons.medication_outlined,
                          size: AppAppearance.layoutSize20,
                          color: FreshBuyerStorefrontTheme.pharmacyAction,
                        ),
                        const SizedBox(width: AppAppearance.layoutSize8),
                        Expanded(
                          child: Text(
                            'Farmácia: ${widget.storeName}',
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: const TextStyle(
                              color: FreshBuyerStorefrontTheme.muted,
                              fontSize: AppAppearance.fontSizeBody,
                              fontWeight: AppAppearance.fontWeightSemiBold,
                            ),
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: AppAppearance.layoutSize8),
                  ],
                  if (_isFoodStore && product.category.trim().isNotEmpty)
                    Padding(
                      padding: const EdgeInsets.only(
                        bottom: AppAppearance.layoutSize8,
                      ),
                      child: Row(
                        children: [
                          const Icon(
                            Icons.home_outlined,
                            color: _StorefrontColors.muted,
                            size: AppAppearance.layoutSize20,
                          ),
                          const SizedBox(width: AppAppearance.layoutSize8),
                          Expanded(
                            child: Text(
                              product.category,
                              style: const TextStyle(
                                color: _StorefrontColors.muted,
                                fontSize: AppAppearance.fontSizeBody,
                                fontWeight: AppAppearance.fontWeightSemiBold,
                              ),
                            ),
                          ),
                        ],
                      ),
                    ),
                  if (!_isFoodStore && product.category.trim().isNotEmpty)
                    Text(
                      product.category,
                      style: const TextStyle(
                        color: _StorefrontColors.muted,
                        fontSize: AppAppearance.fontSizeBody,
                        fontWeight: AppAppearance.fontWeightSemiBold,
                      ),
                    ),
                  const SizedBox(height: AppAppearance.layoutSize8),
                  Text(
                    product.name,
                    maxLines: _isFoodStore ? 1 : null,
                    overflow: _isFoodStore ? TextOverflow.ellipsis : null,
                    style: TextStyle(
                      fontSize: _isFoodStore
                          ? AppAppearance.fontSizeHeadingLarge
                          : AppAppearance.fontSizeDisplayLargeHeading,
                      fontWeight: AppAppearance.fontWeightExtraBold,
                      color: _StorefrontColors.ink,
                    ),
                  ),
                  if (product.description.trim().isNotEmpty) ...[
                    const SizedBox(height: AppAppearance.layoutSize12),
                    Text(
                      displayedDescription,
                      key: const ValueKey('product-description'),
                      style: const TextStyle(
                        fontSize: AppAppearance.fontSizeBodyLarge,
                        height: AppAppearance.layoutSize1_5,
                        color: _StorefrontColors.muted,
                      ),
                    ),
                    if (hasExpandableDescription)
                      Align(
                        alignment: Alignment.centerLeft,
                        child: TextButton(
                          key: const ValueKey('product-description-toggle'),
                          onPressed: () => setState(
                            () => _descriptionExpanded = !_descriptionExpanded,
                          ),
                          style: AppAppearance.textButtonStyle(
                            alignment: Alignment.centerLeft,
                            foregroundColor: _StorefrontColors.foodAccent,
                            minimumSize: const Size(0, 48),
                            padding: EdgeInsets.zero,
                          ),
                          child: Text(
                            _descriptionExpanded ? 'Ler menos' : 'Ler mais',
                          ),
                        ),
                      ),
                  ],
                  const SizedBox(height: AppAppearance.layoutSize16),
                  if (_isFoodStore)
                    _foodProductPriceRow(product, unitPrice)
                  else
                    _genericProductPriceRow(product, unitPrice),
                  if (widget.readOnly)
                    const Padding(
                      padding: EdgeInsets.only(top: AppAppearance.spacing20),
                      child: Text(
                        'Esta loja está inativa. Os produtos podem ser consultados, mas não podem ser comprados.',
                        style: TextStyle(
                          color: _StorefrontColors.muted,
                          height: AppAppearance.layoutSize1_4,
                        ),
                      ),
                    )
                  else ...[
                    if (_showFoodMenuAddOns) ...[
                      const SizedBox(height: AppAppearance.layoutSize20),
                      _foodMenuAddOns(),
                    ],
                    if (product.optionGroups.isNotEmpty) ...[
                      const SizedBox(height: AppAppearance.layoutSize20),
                      Text(
                        _isFoodStore
                            ? 'Complementos e ingredientes'
                            : 'Personalize seu produto',
                        style: const TextStyle(
                          fontSize: AppAppearance.fontSizeTitle,
                          fontWeight: AppAppearance.fontWeightExtraBold,
                        ),
                      ),
                      for (final group in product.optionGroups) ...[
                        const SizedBox(height: AppAppearance.layoutSize16),
                        _optionGroup(group),
                      ],
                    ],
                    const SizedBox(height: AppAppearance.layoutSize20),
                    const Text(
                      'Observação',
                      style: TextStyle(
                        fontSize: AppAppearance.fontSizeTitle,
                        fontWeight: AppAppearance.fontWeightBold,
                      ),
                    ),
                    const SizedBox(height: AppAppearance.layoutSize8),
                    TextField(
                      controller: _noteController,
                      maxLength: 240,
                      minLines: 2,
                      maxLines: 4,
                      decoration: const InputDecoration(
                        hintText: 'Algum detalhe para este produto?',
                      ),
                    ),
                  ],
                ]),
              ),
            ),
          ],
        ),
        bottomNavigationBar: widget.readOnly
            ? const SafeArea(
                minimum: EdgeInsets.all(AppAppearance.spacing16),
                child: Text(
                  'Loja inativa · compra indisponível',
                  textAlign: TextAlign.center,
                ),
              )
            : SafeArea(
                minimum: const EdgeInsets.fromLTRB(
                  AppAppearance.spacing16,
                  AppAppearance.spacing8,
                  AppAppearance.spacing16,
                  AppAppearance.spacing12,
                ),
                child: _isFoodStore
                    ? Container(
                        decoration: const BoxDecoration(
                          color: FreshBuyerStorefrontTheme.card,
                          border: Border(
                            top: BorderSide(
                              color: FreshBuyerStorefrontTheme.border,
                            ),
                          ),
                        ),
                        padding: const EdgeInsets.only(
                          top: AppAppearance.spacing8,
                        ),
                        child: Column(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            if (!_canOrderFromStore)
                              Padding(
                                padding: const EdgeInsets.only(
                                  bottom: AppAppearance.spacing8,
                                ),
                                child: Row(
                                  children: [
                                    const Icon(
                                      Icons.schedule_rounded,
                                      size: AppAppearance.layoutSize18,
                                      color: AppAppearance.error,
                                    ),
                                    const SizedBox(
                                      width: AppAppearance.spacing6,
                                    ),
                                    Expanded(
                                      child: Text(
                                        _storeOrderAvailability.message ??
                                            'Pedido indisponível',
                                        key: const ValueKey(
                                          'closed-store-order-notice',
                                        ),
                                        maxLines: 2,
                                        overflow: TextOverflow.ellipsis,
                                        style: const TextStyle(
                                          color: AppAppearance.error,
                                          fontWeight:
                                              AppAppearance.fontWeightBold,
                                        ),
                                      ),
                                    ),
                                  ],
                                ),
                              ),
                            Row(
                              children: [
                                Container(
                                  key: const ValueKey('food-quantity-control'),
                                  height: AppAppearance.layoutSize52,
                                  padding: const EdgeInsets.symmetric(
                                    horizontal: AppAppearance.spacing2,
                                  ),
                                  decoration: BoxDecoration(
                                    color:
                                        AppAppearance.appearanceColorFFF1F1F4,
                                    borderRadius: BorderRadius.circular(
                                      AppAppearance.radiusExtraLarge,
                                    ),
                                  ),
                                  alignment: Alignment.center,
                                  child: AppQuantityStepper(
                                    key: const ValueKey(
                                      'product-quantity-control',
                                    ),
                                    value: _quantity,
                                    minimumSize: const Size(48, 48),
                                    onDecrement: _quantity > 1
                                        ? () => setState(() => _quantity--)
                                        : null,
                                    onIncrement: _quantity < 99
                                        ? () => setState(() => _quantity++)
                                        : null,
                                  ),
                                ),
                                const SizedBox(width: AppAppearance.spacing10),
                                Expanded(child: _addToCartButton(total)),
                              ],
                            ),
                          ],
                        ),
                      )
                    : Row(
                        children: [
                          Expanded(
                            child: Column(
                              mainAxisSize: MainAxisSize.min,
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                const Text(
                                  'Quantidade',
                                  style: TextStyle(
                                    fontSize: AppAppearance.fontSizeCaption,
                                    fontWeight: AppAppearance.fontWeightBold,
                                  ),
                                ),
                                AppQuantityStepper(
                                  key: const ValueKey(
                                    'product-quantity-control',
                                  ),
                                  value: _quantity,
                                  onDecrement: _quantity > 1
                                      ? () => setState(() => _quantity--)
                                      : null,
                                  onIncrement: _quantity < 99
                                      ? () => setState(() => _quantity++)
                                      : null,
                                ),
                              ],
                            ),
                          ),
                          const SizedBox(width: AppAppearance.spacing8),
                          Expanded(child: _addToCartButton(total)),
                        ],
                      ),
              ),
      ),
      brandColor: widget.storeBrandColor,
      storeType: widget.storeType,
    );
  }

  Widget _foodProductPriceRow(PlaceCatalogItem product, int? unitPrice) {
    final rating = product.ratingAvg;
    final hasRating = rating != null && product.ratingCount > 0;
    final hasBadge = product.featured || hasRating;
    return Row(
      key: const ValueKey('food-product-price-row'),
      crossAxisAlignment: CrossAxisAlignment.center,
      children: [
        if (hasBadge)
          Expanded(
            flex: 2,
            child: Align(
              alignment: Alignment.centerLeft,
              child: Container(
                padding: const EdgeInsets.symmetric(
                  horizontal: AppAppearance.spacing10,
                  vertical: AppAppearance.spacing8,
                ),
                decoration: BoxDecoration(
                  color: _StorefrontColors.foodAccentSurface,
                  borderRadius: BorderRadius.circular(
                    AppAppearance.radiusExtraLarge,
                  ),
                ),
                child: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    const Icon(
                      Icons.star_rounded,
                      color: _StorefrontColors.foodAccent,
                    ),
                    const SizedBox(width: AppAppearance.spacing6),
                    if (product.featured)
                      const Flexible(
                        child: Text(
                          'Destaque da loja',
                          style: TextStyle(
                            color: _StorefrontColors.foodAccent,
                            fontWeight: AppAppearance.fontWeightBold,
                          ),
                        ),
                      )
                    else
                      Flexible(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            Text(
                              rating!.toStringAsFixed(1).replaceFirst('.', ','),
                              style: const TextStyle(
                                color: _StorefrontColors.foodAccent,
                                fontWeight: AppAppearance.fontWeightBold,
                              ),
                            ),
                            Text(
                              '(${product.ratingCount} avaliações)',
                              style: const TextStyle(
                                color: _StorefrontColors.foodAccent,
                                fontSize: AppAppearance.fontSizeCaption,
                              ),
                            ),
                          ],
                        ),
                      ),
                  ],
                ),
              ),
            ),
          ),
        if (hasBadge) const SizedBox(width: AppAppearance.spacing8),
        Expanded(
          flex: hasBadge ? 3 : 1,
          child: Text(
            unitPrice == null
                ? 'Preço a confirmar'
                : formatStorePrice(unitPrice),
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            textAlign: TextAlign.end,
            style: const TextStyle(
              fontSize: AppAppearance.fontSizeDisplay,
              fontWeight: AppAppearance.fontWeightExtraBold,
              color: _StorefrontColors.ink,
            ),
          ),
        ),
      ],
    );
  }

  Widget _genericProductPriceRow(PlaceCatalogItem product, int? unitPrice) =>
      Row(
        mainAxisAlignment: MainAxisAlignment.end,
        crossAxisAlignment: CrossAxisAlignment.end,
        children: [
          Text(
            unitPrice == null
                ? 'Preço a confirmar'
                : formatStorePrice(unitPrice),
            style: const TextStyle(
              fontSize: AppAppearance.fontSizeDisplay,
              fontWeight: AppAppearance.fontWeightExtraBold,
              color: _StorefrontColors.ink,
            ),
          ),
          if (product.priceOriginal?.trim().isNotEmpty == true &&
              product.priceOriginal != product.price) ...[
            const SizedBox(width: AppAppearance.layoutSize10),
            Padding(
              padding: const EdgeInsets.only(bottom: AppAppearance.spacing3),
              child: Text(
                product.priceOriginal!,
                style: const TextStyle(
                  color: _StorefrontColors.muted,
                  fontSize: AppAppearance.fontSizeBody,
                  decoration: AppAppearance.textDecorationLineThrough,
                ),
              ),
            ),
          ],
        ],
      );

  Widget _addToCartButton(int? total) => SizedBox(
    key: const ValueKey('add-to-cart-action'),
    height: AppAppearance.layoutSize58,
    child: ElevatedButton(
      key: const ValueKey('add-to-cart-button'),
      onPressed: _hasValidSelections && _canOrderFromStore ? _addToCart : null,
      style: AppAppearance.elevatedButtonStyle(
        backgroundColor: _isFoodStore
            ? AppAppearance.appRed
            : _isPharmacyStore
            ? FreshBuyerStorefrontTheme.storeBrandColor(
                storeType: widget.storeType,
                brandColor: widget.storeBrandColor,
              )
            : FreshBuyerStorefrontTheme.storeTypeColor(widget.storeType),
        foregroundColor: AppAppearance.paletteWhite,
        padding: const EdgeInsets.symmetric(
          horizontal: AppAppearance.spacing8,
          vertical: AppAppearance.spacing4,
        ),
      ),
      child: _isFoodStore
          ? Row(
              mainAxisAlignment: MainAxisAlignment.center,
              children: [
                ClipOval(
                  child: Container(
                    key: const ValueKey('food-add-to-cart-bag-icon'),
                    width: AppAppearance.layoutSize36,
                    height: AppAppearance.layoutSize36,
                    alignment: Alignment.center,
                    color: AppAppearance.paletteWhite,
                    child: RemoteAssetImage(
                      assetPath: 'assets/icon/icone2/sacolas-de-compras.webp',
                      width: AppAppearance.layoutSize30,
                      height: AppAppearance.layoutSize30,
                      fit: BoxFit.contain,
                      excludeFromSemantics: true,
                    ),
                  ),
                ),
                const SizedBox(width: AppAppearance.spacing8),
                Flexible(
                  child: Text(
                    !_canOrderFromStore
                        ? _storeOrderAvailability.isOpen == false
                              ? 'Fechado agora'
                              : 'Pedido indisponível'
                        : total == null
                        ? 'Adicionar à sacola'
                        : 'Adicionar à sacola • ${formatStorePrice(total)}',
                    maxLines: 2,
                    overflow: TextOverflow.ellipsis,
                    style: const TextStyle(
                      fontSize: AppAppearance.fontSizeCaption,
                      fontWeight: AppAppearance.fontWeightBold,
                    ),
                  ),
                ),
              ],
            )
          : Text(
              total == null
                  ? 'Adicionar à sacola'
                  : 'Adicionar à sacola • ${formatStorePrice(total)}',
              maxLines: 2,
              overflow: TextOverflow.ellipsis,
              textAlign: TextAlign.center,
              style: const TextStyle(
                fontSize: AppAppearance.fontSizeCaption,
                fontWeight: AppAppearance.fontWeightBold,
              ),
            ),
    ),
  );

  Widget _foodMenuAddOns() {
    if (_foodMenuLoading) {
      return Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          const Text(
            'Carregando opções do cardápio...',
            style: TextStyle(color: _StorefrontColors.muted),
          ),
          const SizedBox(height: AppAppearance.spacing10),
          const LinearProgressIndicator(
            color: _StorefrontColors.foodAccent,
            backgroundColor: _StorefrontColors.foodAccentSurface,
          ),
        ],
      );
    }
    if (_foodMenuError != null) {
      return Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            _foodMenuError!,
            style: const TextStyle(color: _StorefrontColors.muted),
          ),
          TextButton.icon(
            onPressed: _loadFoodCatalog,
            icon: const Icon(Icons.refresh_rounded),
            label: const Text('Recarregar cardápio'),
          ),
        ],
      );
    }

    final beverages = _foodBeverages;
    final accompaniments = _foodAccompaniments;
    if (beverages.isEmpty && accompaniments.isEmpty) {
      return const SizedBox.shrink();
    }

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        if (beverages.isNotEmpty)
          _foodMenuProductGroup(
            title: 'Bebidas',
            icon: Icons.local_drink_outlined,
            listKey: const ValueKey('food-menu-beverages-scroll'),
            productKeyPrefix: 'food-menu-beverage',
            products: beverages,
            selectedId: _selectedBeverageId,
            onChanged: (id) => setState(
              () => _selectedBeverageId = _selectedBeverageId == id ? null : id,
            ),
          ),
        if (beverages.isNotEmpty && accompaniments.isNotEmpty)
          const SizedBox(height: AppAppearance.layoutSize16),
        if (accompaniments.isNotEmpty)
          _foodMenuProductGroup(
            title: 'Acompanhamento',
            icon: Icons.fastfood_outlined,
            listKey: const ValueKey('food-menu-accompaniments-scroll'),
            productKeyPrefix: 'food-menu-accompaniment',
            products: accompaniments,
            selectedId: _selectedAccompanimentId,
            onChanged: (id) => setState(
              () => _selectedAccompanimentId = _selectedAccompanimentId == id
                  ? null
                  : id,
            ),
          ),
      ],
    );
  }

  Widget _foodMenuProductGroup({
    required String title,
    required IconData icon,
    required Key listKey,
    required String productKeyPrefix,
    required List<StoreProduct> products,
    required String? selectedId,
    required ValueChanged<String?> onChanged,
  }) {
    final cardWidth = MediaQuery.sizeOf(context).width * 0.2;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Row(
          children: [
            Icon(
              icon,
              size: AppAppearance.layoutSize24,
              color: _StorefrontColors.foodAccent,
            ),
            const SizedBox(width: AppAppearance.layoutSize8),
            Text(
              title,
              style: const TextStyle(
                fontSize: AppAppearance.fontSizeTitle,
                fontWeight: AppAppearance.fontWeightExtraBold,
              ),
            ),
          ],
        ),
        const SizedBox(height: AppAppearance.spacing8),
        SizedBox(
          height: 148,
          child: ListView.separated(
            key: listKey,
            scrollDirection: Axis.horizontal,
            itemCount: products.length,
            separatorBuilder: (context, index) =>
                const SizedBox(width: AppAppearance.spacing6),
            itemBuilder: (context, index) {
              final product = products[index];
              return _FoodMenuProductCard(
                key: ValueKey('$productKeyPrefix-${product.id}'),
                product: product,
                width: cardWidth,
                selected: product.id == selectedId,
                onTap: () => onChanged(product.id),
              );
            },
          ),
        ),
      ],
    );
  }

  PlaceCatalogItem _catalogItemFor(StoreProduct product) => PlaceCatalogItem(
    productKey: product.id,
    name: product.name,
    description: product.description,
    image: product.imageUrl ?? '',
    price: formatStorePrice(product.priceCents),
    priceCents: product.priceCents,
    category: product.category ?? '',
    featured: product.featured,
    media: product.media,
  );

  Widget _optionGroup(PlaceMenuOptionGroupData group) {
    final selected = _selectedOptions[group.id] ?? const <String>{};
    final removesIngredients = _isIngredientRemovalGroup(group);
    final maxSelections = removesIngredients
        ? group.options.length
        : group.maxSelections;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          removesIngredients ? 'Ingredientes para retirar' : group.name,
          style: const TextStyle(
            fontSize: AppAppearance.fontSizeBodyLarge,
            fontWeight: AppAppearance.fontWeightExtraBold,
          ),
        ),
        const SizedBox(height: AppAppearance.layoutSize2),
        Text(
          removesIngredients
              ? 'Opcional • selecione os ingredientes que deseja retirar'
              : group.required
              ? 'Obrigatório • escolha até $maxSelections'
              : 'Opcional • escolha até $maxSelections',
          style: const TextStyle(
            fontSize: AppAppearance.fontSizeSmall,
            color: _StorefrontColors.muted,
          ),
        ),
        const SizedBox(height: AppAppearance.layoutSize6),
        if (group.maxSelections == 1 && !removesIngredients)
          RadioGroup<String>(
            groupValue: selected.isEmpty ? null : selected.first,
            onChanged: (value) {
              setState(() {
                _selectedOptions[group.id] = value == null
                    ? <String>{}
                    : <String>{value};
              });
            },
            child: Column(
              children: [
                for (final option in group.options)
                  RadioListTile<String>(
                    contentPadding: EdgeInsets.zero,
                    title: Text(option.name),
                    secondary: option.priceCents > 0
                        ? Text('+${formatStorePrice(option.priceCents)}')
                        : null,
                    value: option.id,
                  ),
              ],
            ),
          )
        else
          for (final option in group.options)
            CheckboxListTile(
              contentPadding: EdgeInsets.zero,
              title: Text(option.name),
              subtitle: option.priceCents > 0
                  ? Text('+${formatStorePrice(option.priceCents)}')
                  : null,
              value: selected.contains(option.id),
              onChanged: (checked) =>
                  _toggleOption(group, option, checked, maxSelections),
            ),
      ],
    );
  }

  void _toggleOption(
    PlaceMenuOptionGroupData group,
    PlaceMenuOptionData option,
    bool? checked,
    int maxSelections,
  ) {
    setState(() {
      final selected = Set<String>.from(
        _selectedOptions[group.id] ?? const <String>{},
      );
      if (checked == true) {
        if (selected.length >= maxSelections) return;
        selected.add(option.id);
      } else {
        selected.remove(option.id);
      }
      _selectedOptions[group.id] = selected;
    });
  }

  Future<void> _addToCart() async {
    if (widget.readOnly) return;
    final cart = context.read<StoreCart>();
    if (cart.storeKey != null && cart.storeKey != widget.storeKey) {
      final replace = await showAppFullscreenModal<bool>(
        context: context,
        builder: (context) => FreshBuyerStorefrontTheme.wrap(
          context,
          AlertDialog(
            title: const Text('Trocar de loja?'),
            content: const Text(
              'A sacola atual contém itens de outra loja. Deseja esvaziá-la e continuar?',
            ),
            actions: [
              TextButton(
                onPressed: () => Navigator.pop(context, false),
                child: const CancelActionLabel('Cancelar'),
              ),
              FilledButton(
                onPressed: () => Navigator.pop(context, true),
                child: const Text('Trocar'),
              ),
            ],
          ),
        ),
      );
      if (replace != true || !mounted) return;
      cart.clear();
    }

    final added = cart.addProduct(
      storeKey: widget.storeKey,
      storeSlug: widget.storeSlug,
      storeName: widget.storeName,
      storePhone: widget.storePhone,
      product: widget.product,
      selectedOptions: _options,
      quantity: _quantity,
      note: _noteController.text,
    );
    if (!added) return;
    final beverage = _selectedFoodProduct(_foodBeverages, _selectedBeverageId);
    if (beverage != null) {
      cart.addProduct(
        storeKey: widget.storeKey,
        storeSlug: widget.storeSlug,
        storeName: widget.storeName,
        storePhone: widget.storePhone,
        product: _catalogItemFor(beverage),
        selectedOptions: const [],
        quantity: _quantity,
        note: '',
      );
    }
    final accompaniment = _selectedFoodProduct(
      _foodAccompaniments,
      _selectedAccompanimentId,
    );
    if (accompaniment != null) {
      cart.addProduct(
        storeKey: widget.storeKey,
        storeSlug: widget.storeSlug,
        storeName: widget.storeName,
        storePhone: widget.storePhone,
        product: _catalogItemFor(accompaniment),
        selectedOptions: const [],
        quantity: _quantity,
        note: '',
      );
    }
    if (!mounted) return;
    ScaffoldMessenger.of(
      context,
    ).showSnackBar(const SnackBar(content: Text('Adicionado à sacola')));
    final navigator = Navigator.of(context);
    final auth = context.read<AuthProvider?>();
    String? tokenProvider() => auth?.token;
    navigator.pushReplacement<void, void>(
      MaterialPageRoute<void>(
        builder: (_) => StoreCartPage(
          storeSlug: widget.storeSlug,
          deliveryEnabled: widget.deliveryEnabled,
          pickupEnabled: widget.pickupEnabled,
          storeType: widget.storeType,
          storeBrandColor: widget.storeBrandColor,
          tokenProvider: tokenProvider,
          storeService: widget.storeService,
          returnToStoreWhenEmpty: true,
        ),
      ),
    );
  }
}

class _FoodMenuProductCard extends StatelessWidget {
  const _FoodMenuProductCard({
    super.key,
    required this.product,
    required this.width,
    required this.selected,
    required this.onTap,
  });

  final StoreProduct product;
  final double width;
  final bool selected;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final mediaImage = product.media
        .where((media) => media.mediaType.toUpperCase() == 'IMAGE')
        .map((media) => media.url.trim())
        .firstWhere((url) => url.isNotEmpty, orElse: () => '');
    final imageUrl = product.imageUrl?.trim().isNotEmpty == true
        ? product.imageUrl!.trim()
        : mediaImage;
    final borderRadius = BorderRadius.circular(AppAppearance.radiusMedium);

    return SizedBox(
      width: width,
      child: Semantics(
        button: true,
        selected: selected,
        label: '${product.name}, ${formatStorePrice(product.priceCents)}',
        child: Material(
          color: AppAppearance.paletteTransparent,
          borderRadius: borderRadius,
          child: InkWell(
            onTap: onTap,
            borderRadius: borderRadius,
            child: Container(
              padding: const EdgeInsets.all(AppAppearance.spacing4),
              decoration: BoxDecoration(
                color: selected
                    ? _StorefrontColors.foodAccentSurface
                    : AppAppearance.paletteWhite,
                borderRadius: borderRadius,
                border: Border.all(
                  color: selected
                      ? _StorefrontColors.foodAccent
                      : AppAppearance.appearanceColorFFE7E5EA,
                  width: selected ? 1.5 : 1,
                ),
              ),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  ClipRRect(
                    borderRadius: BorderRadius.circular(
                      AppAppearance.radiusSmall,
                    ),
                    child: SizedBox(
                      height: 58,
                      width: double.infinity,
                      child: imageUrl.isEmpty
                          ? const ColoredBox(
                              color: AppAppearance.appearanceColorFFF4F1F6,
                              child: Icon(
                                Icons.restaurant_rounded,
                                color: _StorefrontColors.foodAccent,
                                size: AppAppearance.layoutSize24,
                              ),
                            )
                          : OptimizedNetworkImage.network(
                              imageUrl,
                              fit: BoxFit.cover,
                              errorBuilder: (context, error, stackTrace) =>
                                  const ColoredBox(
                                    color:
                                        AppAppearance.appearanceColorFFF4F1F6,
                                    child: Icon(
                                      Icons.restaurant_rounded,
                                      color: _StorefrontColors.foodAccent,
                                      size: AppAppearance.layoutSize24,
                                    ),
                                  ),
                            ),
                    ),
                  ),
                  const SizedBox(height: AppAppearance.spacing4),
                  Text(
                    product.name,
                    maxLines: 2,
                    overflow: TextOverflow.ellipsis,
                    style: const TextStyle(
                      color: _StorefrontColors.ink,
                      fontSize: AppAppearance.fontSizeMicro,
                      height: 1.15,
                      fontWeight: AppAppearance.fontWeightSemiBold,
                    ),
                  ),
                  const Spacer(),
                  Text(
                    formatStorePrice(product.priceCents),
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: const TextStyle(
                      color: _StorefrontColors.foodAccent,
                      fontSize: AppAppearance.fontSizeMicro,
                      fontWeight: AppAppearance.fontWeightExtraBold,
                    ),
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}

class StoreCartBar extends StatelessWidget {
  final String storeKey;
  final String? storeSlug;
  final bool deliveryEnabled;
  final bool? pickupEnabled;
  final TokenProvider? tokenProvider;
  final bool compactFooter;
  final String? storeType;
  final String? brandColor;

  const StoreCartBar({
    super.key,
    required this.storeKey,
    this.storeSlug,
    this.deliveryEnabled = true,
    this.pickupEnabled,
    this.tokenProvider,
    this.compactFooter = false,
    this.storeType,
    this.brandColor,
  });

  @override
  Widget build(BuildContext context) {
    final cart = Provider.of<StoreCart?>(context);
    if (cart == null || cart.isEmpty || cart.storeKey != storeKey) {
      return const SizedBox.shrink();
    }
    final subtotal = cart.subtotalCents;
    final itemLabel =
        '${cart.itemCount} ${cart.itemCount == 1 ? 'item' : 'itens'}';
    final totalLabel = subtotal == null
        ? 'Total a confirmar'
        : formatStorePrice(subtotal);
    void openCart() => Navigator.of(context).push(
      MaterialPageRoute<void>(
        builder: (_) => StoreCartPage(
          storeSlug: storeSlug ?? cart.storeSlug,
          deliveryEnabled: deliveryEnabled,
          pickupEnabled: pickupEnabled,
          storeType: storeType,
          storeBrandColor: brandColor,
          tokenProvider: tokenProvider,
          returnToStoreWhenEmpty: true,
        ),
      ),
    );

    if (!compactFooter) {
      return FreshBuyerStorefrontTheme.wrap(
        context,
        SafeArea(
          minimum: const EdgeInsets.fromLTRB(
            AppAppearance.spacing16,
            AppAppearance.spacing8,
            AppAppearance.spacing16,
            AppAppearance.spacing12,
          ),
          child: SizedBox(
            height: AppAppearance.layoutSize54,
            child: ElevatedButton(
              onPressed: openCart,
              child: Row(
                children: [
                  Expanded(
                    child: Text(
                      'Ver sacola · $itemLabel',
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                    ),
                  ),
                  if (subtotal != null) Text(formatStorePrice(subtotal)),
                ],
              ),
            ),
          ),
        ),
        brandColor: brandColor,
        storeType: storeType,
      );
    }

    return Semantics(
      button: true,
      label: 'Ver sacola com $itemLabel, $totalLabel',
      child: SizedBox(
        height: AppAppearance.layoutSize58,
        child: FilledButton(
          style: AppAppearance.filledButtonStyle(
            backgroundColor: FreshBuyerStorefrontTheme.isPharmacyType(storeType)
                ? FreshBuyerStorefrontTheme.storeBrandColor(
                    storeType: storeType,
                    brandColor: brandColor,
                  )
                : FreshBuyerStorefrontTheme.profileTabSelected,
            foregroundColor: AppAppearance.paletteWhite,
            padding: const EdgeInsets.symmetric(
              horizontal: AppAppearance.spacing12,
            ),
            shape: RoundedRectangleBorder(
              borderRadius: BorderRadius.circular(AppAppearance.radiusLarge),
            ),
          ),
          onPressed: openCart,
          child: Row(
            children: [
              Expanded(
                child: Text(
                  'Ver sacola · $itemLabel',
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: const TextStyle(
                    fontWeight: AppAppearance.fontWeightBold,
                  ),
                ),
              ),
              const SizedBox(width: AppAppearance.layoutSize8),
              Text(
                totalLabel,
                maxLines: 1,
                style: const TextStyle(
                  fontWeight: AppAppearance.fontWeightExtraBold,
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class StoreCartFloatingShortcut extends StatelessWidget {
  const StoreCartFloatingShortcut({
    super.key,
    required this.cart,
    this.storeSlug,
    this.deliveryEnabled = true,
    this.pickupEnabled,
    this.tokenProvider,
  });

  final StoreCart cart;
  final String? storeSlug;
  final bool deliveryEnabled;
  final bool? pickupEnabled;
  final TokenProvider? tokenProvider;

  @override
  Widget build(BuildContext context) {
    if (cart.isEmpty) return const SizedBox.shrink();

    final subtotal = cart.subtotalCents;
    final totalLabel = subtotal == null
        ? 'Total a confirmar'
        : formatStorePrice(subtotal);
    return Semantics(
      button: true,
      label:
          'Abrir sacola com ${cart.itemCount} '
          '${cart.itemCount == 1 ? 'item' : 'itens'}, $totalLabel',
      child: Material(
        color: AppAppearance.surface,
        borderRadius: BorderRadius.circular(AppAppearance.radiusButton),
        child: InkWell(
          borderRadius: BorderRadius.circular(AppAppearance.radiusButton),
          onTap: () => Navigator.of(context).push(
            MaterialPageRoute<void>(
              builder: (_) => StoreCartPage(
                storeSlug: storeSlug ?? cart.storeSlug,
                deliveryEnabled: deliveryEnabled,
                pickupEnabled: pickupEnabled,
                tokenProvider: tokenProvider,
                returnToStoreWhenEmpty: true,
              ),
            ),
          ),
          child: Container(
            constraints: const BoxConstraints(minHeight: 48),
            padding: const EdgeInsets.symmetric(
              horizontal: AppAppearance.spacing12,
              vertical: AppAppearance.spacing6,
            ),
            decoration: BoxDecoration(
              borderRadius: BorderRadius.circular(AppAppearance.radiusButton),
              border: Border.all(color: FreshBuyerStorefrontTheme.border),
            ),
            child: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                Column(
                  mainAxisSize: MainAxisSize.min,
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      '${cart.itemCount} '
                      '${cart.itemCount == 1 ? 'item' : 'itens'}',
                      style: const TextStyle(
                        fontSize: AppAppearance.fontSizeCaption,
                        color: FreshBuyerStorefrontTheme.ink,
                      ),
                    ),
                    Text(
                      totalLabel,
                      style: const TextStyle(
                        fontSize: AppAppearance.fontSizeSmall,
                        fontWeight: AppAppearance.fontWeightExtraBold,
                        color: FreshBuyerStorefrontTheme.ink,
                      ),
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

Widget _cartSyncNotice(String message) => Container(
  padding: const EdgeInsets.all(AppAppearance.spacing12),
  decoration: BoxDecoration(
    color: AppAppearance.colorFFEAF2FF,
    borderRadius: BorderRadius.circular(AppAppearance.radiusMedium),
  ),
  child: Row(
    crossAxisAlignment: CrossAxisAlignment.start,
    children: [
      const Icon(
        Icons.info_outline_rounded,
        color: AppAppearance.colorFF2457A7,
      ),
      const SizedBox(width: AppAppearance.layoutSize8),
      Expanded(
        child: Text(
          message,
          style: const TextStyle(color: AppAppearance.colorFF173B73),
        ),
      ),
    ],
  ),
);

class _StoreProductMediaCarousel extends StatefulWidget {
  const _StoreProductMediaCarousel({
    required this.media,
    required this.productName,
    required this.category,
    required this.fallbackImageUrl,
  });

  final List<StoreProductMedia> media;
  final String productName;
  final String category;
  final String fallbackImageUrl;

  @override
  State<_StoreProductMediaCarousel> createState() =>
      _StoreProductMediaCarouselState();
}

class _StoreProductMediaCarouselState
    extends State<_StoreProductMediaCarousel> {
  late final PageController _controller;
  int _currentPage = 0;

  @override
  void initState() {
    super.initState();
    _controller = PageController();
  }

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    if (widget.media.isEmpty) {
      return StorefrontProductImage(
        productName: widget.productName,
        category: widget.category,
        imageUrl: widget.fallbackImageUrl,
      );
    }

    return Stack(
      fit: StackFit.expand,
      children: [
        PageView.builder(
          controller: _controller,
          itemCount: widget.media.length,
          onPageChanged: (index) => setState(() => _currentPage = index),
          itemBuilder: (context, index) {
            final item = widget.media[index];
            if (item.isVideo) {
              return index == _currentPage
                  ? _StorefrontProductVideo(media: item)
                  : const ColoredBox(
                      color: AppAppearance.appearanceColorFF101010,
                      child: Center(
                        child: Icon(
                          Icons.play_circle_outline_rounded,
                          color: AppAppearance.paletteWhite,
                          size: 64,
                        ),
                      ),
                    );
            }
            return OptimizedNetworkImage.network(
              item.url,
              fit: BoxFit.cover,
              errorBuilder: (_, _, _) => StorefrontProductImage(
                productName: widget.productName,
                category: widget.category,
              ),
            );
          },
        ),
        if (widget.media.length > 1)
          Positioned(
            left: 8,
            right: 8,
            bottom: 12,
            child: Row(
              mainAxisAlignment: MainAxisAlignment.spaceBetween,
              children: [
                IconButton.filledTonal(
                  tooltip: 'Mídia anterior',
                  onPressed: _currentPage == 0
                      ? null
                      : () => _controller.previousPage(
                          duration: const Duration(milliseconds: 220),
                          curve: Curves.easeOut,
                        ),
                  icon: const Icon(Icons.chevron_left_rounded),
                ),
                Semantics(
                  liveRegion: true,
                  label: 'Mídia ${_currentPage + 1} de ${widget.media.length}',
                  child: DecoratedBox(
                    decoration: BoxDecoration(
                      color: AppAppearance.paletteBlack54,
                      borderRadius: BorderRadius.circular(
                        AppAppearance.radiusXLarge,
                      ),
                    ),
                    child: Padding(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 12,
                        vertical: 6,
                      ),
                      child: Text(
                        '${_currentPage + 1} / ${widget.media.length}',
                        style: const TextStyle(
                          color: AppAppearance.paletteWhite,
                          fontWeight: AppAppearance.fontWeightSemiBold,
                        ),
                      ),
                    ),
                  ),
                ),
                IconButton.filledTonal(
                  tooltip: 'Próxima mídia',
                  onPressed: _currentPage == widget.media.length - 1
                      ? null
                      : () => _controller.nextPage(
                          duration: const Duration(milliseconds: 220),
                          curve: Curves.easeOut,
                        ),
                  icon: const Icon(Icons.chevron_right_rounded),
                ),
              ],
            ),
          ),
      ],
    );
  }
}

class _StorefrontProductVideo extends StatefulWidget {
  const _StorefrontProductVideo({required this.media});

  final StoreProductMedia media;

  @override
  State<_StorefrontProductVideo> createState() =>
      _StorefrontProductVideoState();
}

class _StorefrontProductVideoState extends State<_StorefrontProductVideo> {
  VideoPlayerController? _controller;
  Object? _loadError;

  @override
  void initState() {
    super.initState();
    _initialize();
  }

  Future<void> _initialize() async {
    final controller = VideoPlayerController.networkUrl(
      Uri.parse(widget.media.url),
    );
    _controller = controller;
    try {
      await controller.initialize();
      if (mounted) setState(() {});
    } catch (error) {
      if (mounted) setState(() => _loadError = error);
    }
  }

  Future<void> _retry() async {
    await _controller?.dispose();
    if (!mounted) return;
    setState(() {
      _controller = null;
      _loadError = null;
    });
    await _initialize();
  }

  Future<void> _togglePlayback() async {
    final controller = _controller;
    if (controller == null) return;
    if (controller.value.isPlaying) {
      await controller.pause();
    } else {
      if (controller.value.position >= controller.value.duration) {
        await controller.seekTo(Duration.zero);
      }
      await controller.play();
    }
    if (mounted) setState(() {});
  }

  @override
  void dispose() {
    _controller?.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    if (_loadError != null) {
      return ColoredBox(
        color: AppAppearance.appearanceColorFF101010,
        child: Center(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              const Text(
                'Não foi possível carregar o vídeo.',
                style: TextStyle(color: AppAppearance.paletteWhite),
              ),
              TextButton(
                onPressed: _retry,
                child: const Text('Tentar novamente'),
              ),
            ],
          ),
        ),
      );
    }
    final controller = _controller;
    if (controller == null || !controller.value.isInitialized) {
      return const ColoredBox(
        color: AppAppearance.appearanceColorFF101010,
        child: Center(child: CircularProgressIndicator()),
      );
    }

    return ColoredBox(
      color: AppAppearance.appearanceColorFF101010,
      child: Stack(
        alignment: Alignment.center,
        children: [
          Center(
            child: AspectRatio(
              aspectRatio: controller.value.aspectRatio,
              child: VideoPlayer(controller),
            ),
          ),
          IconButton.filled(
            tooltip: controller.value.isPlaying
                ? 'Pausar vídeo'
                : 'Reproduzir vídeo',
            onPressed: _togglePlayback,
            iconSize: 36,
            icon: Icon(
              controller.value.isPlaying
                  ? Icons.pause_rounded
                  : Icons.play_arrow_rounded,
            ),
          ),
        ],
      ),
    );
  }
}

class StoreCartPage extends StatefulWidget {
  final Future<bool> Function(Uri uri)? launchWhatsApp;
  final String? storeSlug;
  final bool deliveryEnabled;
  final bool? pickupEnabled;
  final bool returnToStoreWhenEmpty;
  final bool showMapTiles;
  final String? storeType;
  final String? storeBrandColor;
  final TokenProvider? tokenProvider;
  final StoreService? storeService;
  final MapsService? mapsService;
  final LocationProvider? locationProvider;

  const StoreCartPage({
    super.key,
    this.launchWhatsApp,
    this.storeSlug,
    this.deliveryEnabled = true,
    this.pickupEnabled,
    this.returnToStoreWhenEmpty = false,
    this.showMapTiles = true,
    this.storeType,
    this.storeBrandColor,
    this.tokenProvider,
    this.storeService,
    this.mapsService,
    this.locationProvider,
  });

  @override
  State<StoreCartPage> createState() => _StoreCartPageState();
}

class _StoreCartPageState extends State<StoreCartPage> {
  final _addressController = TextEditingController();
  final _addressFocusNode = FocusNode();
  final _complementController = TextEditingController();
  final _noteController = TextEditingController();
  final _guestPixEmailController = TextEditingController();
  final String _orderIdempotencyKey = const Uuid().v4();
  late final LocationProvider _locationProvider;
  late final bool _ownsLocationProvider;
  late final StoreService _storeService;
  late final MapsService _mapsService;
  late final TokenProvider _tokenProvider;
  late final String? _originStoreSlug;
  bool _delivery = true;
  bool _deliveryEnabled = true;
  bool _pickupEnabled = false;
  bool _storeAvailabilityLoading = false;
  String? _storeAvailabilityError;
  StoreData? _loadedStore;
  StoreOrderAvailability? _storeOrderAvailability;
  bool _deliveryMethodConfirmed = false;
  bool _editingDeliveryAddress = false;
  bool _editingBuildingChoice = false;
  bool _deliveryAddressConfirmed = false;
  bool _sending = false;
  bool _emptyCartReturnScheduled = false;
  bool _savingDeliveryAddress = false;
  bool _quotingDelivery = false;
  bool _locatingDeliveryAddress = false;
  bool _searchingDeliveryAddress = false;
  int _deliveryQuoteRequestSequence = 0;
  Timer? _deliveryAddressSaveDebounce;
  bool _pixAvailable = false;
  bool? _livesInBuilding;
  StoreDeliveryQuote? _deliveryQuote;
  StoreDeliveryAddressPreference? _savedDeliveryAddress;
  LatLng? _deliveryLocation;
  String? _deliveryAddressError;
  String? _deliveryAddressSaveError;
  String? _deliveryQuoteError;
  Timer? _addressSearchDebounce;
  int _addressSearchSequence = 0;
  List<PlacePrediction> _deliveryAddressSuggestions = const [];
  String _paymentMethod = 'CASH_ON_DELIVERY';
  bool _pointAvailable = false;

  @override
  void initState() {
    super.initState();
    final cart = context.read<StoreCart>();
    final isDiningOrder = cart.diningOrderChannel != 'STORE';
    _originStoreSlug = (widget.storeSlug ?? cart.storeSlug)?.trim();
    final auth = context.read<AuthProvider?>();
    _tokenProvider =
        widget.tokenProvider ??
        widget.storeService?.tokenProvider ??
        () => auth?.token;
    final activeStoreSlug = _activeStoreSlug;
    final hasCartItems = cart.itemCount > 0;
    _deliveryEnabled = isDiningOrder ? false : widget.deliveryEnabled;
    _pickupEnabled = isDiningOrder || activeStoreSlug == null
        ? true
        : widget.pickupEnabled ?? false;
    _storeAvailabilityLoading = activeStoreSlug != null && hasCartItems;
    _delivery =
        !isDiningOrder && (activeStoreSlug == null || widget.deliveryEnabled);
    _paymentMethod = _delivery ? 'CASH_ON_DELIVERY' : 'CASH_AT_PICKUP';
    _storeService =
        widget.storeService ?? StoreService(tokenProvider: _tokenProvider);
    final sharedLocation = context.read<LocationProvider?>();
    _locationProvider =
        widget.locationProvider ?? sharedLocation ?? LocationProvider();
    _ownsLocationProvider =
        widget.locationProvider == null && sharedLocation == null;
    _mapsService =
        widget.mapsService ?? MapsService(tokenProvider: _tokenProvider);
    _addressFocusNode.addListener(_onDeliveryAddressFocusChanged);
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted && _delivery && !_storeAvailabilityLoading) {
        unawaited(_restoreSavedDeliveryAddress());
      }
    });
    if (activeStoreSlug != null && hasCartItems) {
      unawaited(_loadStoreAvailability(activeStoreSlug));
    }
    final storeSlug = activeStoreSlug;
    if (storeSlug != null &&
        (isDiningOrder ||
            auth?.user?.role == 'CLIENT' ||
            (auth == null && _tokenProvider()?.isNotEmpty == true))) {
      _loadPaymentOptions(storeSlug);
    }
  }

  @override
  void dispose() {
    _addressSearchDebounce?.cancel();
    _deliveryAddressSaveDebounce?.cancel();
    _addressSearchSequence++;
    _addressController.dispose();
    _addressFocusNode.removeListener(_onDeliveryAddressFocusChanged);
    _addressFocusNode.dispose();
    _complementController.dispose();
    _noteController.dispose();
    _guestPixEmailController.dispose();
    if (_ownsLocationProvider) _locationProvider.dispose();
    if (widget.mapsService == null) _mapsService.dispose();
    if (widget.storeService == null) _storeService.dispose();
    super.dispose();
  }

  bool get _hasLocationSession {
    final token = _mapsService.tokenProvider?.call();
    return token != null && token.isNotEmpty;
  }

  bool get _hasClientSession {
    final auth = context.read<AuthProvider?>();
    return auth?.user?.role == 'CLIENT' ||
        (auth == null && _tokenProvider()?.isNotEmpty == true);
  }

  String? get _activeStoreSlug =>
      widget.storeSlug ?? context.read<StoreCart>().storeSlug;

  bool get _isDiningOrder =>
      context.read<StoreCart>().diningOrderChannel != 'STORE';

  String? get _storeOrderBlockedMessage {
    if (_activeStoreSlug == null) return null;
    final store = _loadedStore;
    if (store == null) {
      return _storeAvailabilityLoading
          ? null
          : 'Horário não confirmado · pedido indisponível';
    }
    if (!isFoodMenuStore(store) || _storeOrderAvailability?.canOrder == true) {
      return null;
    }
    return _storeOrderAvailability?.message ??
        'Horário não confirmado · pedido indisponível';
  }

  Future<void> _loadStoreAvailability(String storeSlug) async {
    try {
      final store = await _storeService.getStore(storeSlug);
      if (!mounted || _activeStoreSlug != storeSlug) return;
      setState(() {
        _loadedStore = store;
        _storeOrderAvailability = StoreOrderAvailability.resolve(
          openNow: store.openNow,
          openingHours: store.openingHours,
        );
        _deliveryEnabled = _isDiningOrder ? false : store.deliveryEnabled;
        _pickupEnabled = _isDiningOrder || store.pickupEnabled;
        _delivery = !_isDiningOrder && store.deliveryEnabled;
        _deliveryMethodConfirmed = _isDiningOrder;
        _paymentMethod = _delivery ? 'CASH_ON_DELIVERY' : 'CASH_AT_PICKUP';
        _storeAvailabilityLoading = false;
        _storeAvailabilityError = null;
      });
      if (_delivery) unawaited(_restoreSavedDeliveryAddress());
    } catch (error) {
      if (!mounted || _activeStoreSlug != storeSlug) return;
      setState(() {
        _loadedStore = null;
        _storeOrderAvailability = null;
        _deliveryEnabled = _isDiningOrder ? false : widget.deliveryEnabled;
        _pickupEnabled = _isDiningOrder;
        _delivery = !_isDiningOrder && _deliveryEnabled;
        _paymentMethod = _delivery ? 'CASH_ON_DELIVERY' : 'CASH_AT_PICKUP';
        _storeAvailabilityLoading = false;
        _storeAvailabilityError =
            'Não foi possível carregar as opções da loja: $error';
      });
    }
  }

  void _retryStoreAvailability() {
    if (_storeAvailabilityLoading) return;
    final storeSlug = _activeStoreSlug;
    if (storeSlug == null) return;
    setState(() {
      _storeAvailabilityLoading = true;
      _storeAvailabilityError = null;
    });
    unawaited(_loadStoreAvailability(storeSlug));
  }

  void _goBackFromCart() {
    final navigator = Navigator.of(context);
    if (navigator.canPop()) {
      navigator.pop();
      return;
    }
    GoRouter.maybeOf(context)?.go('/client/home');
  }

  void _restoreStoreHomeWhenCartIsEmpty(StoreCart cart) {
    if (!widget.returnToStoreWhenEmpty || !cart.isEmpty || _sending) {
      _emptyCartReturnScheduled = false;
      return;
    }
    final slug = _originStoreSlug;
    if (slug == null || slug.isEmpty || _emptyCartReturnScheduled) return;
    _emptyCartReturnScheduled = true;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      _emptyCartReturnScheduled = false;
      if (!mounted || _sending || !context.read<StoreCart>().isEmpty) return;
      final route = Uri(path: '/$slug').toString();
      final router = GoRouter.maybeOf(context);
      if (router != null) {
        router.go(route);
      } else {
        final navigator = Navigator.of(context);
        if (navigator.canPop()) navigator.pop();
      }
    });
  }

  Future<void> _restoreSavedDeliveryAddress() async {
    if (_hasClientSession) {
      try {
        final saved = await _storeService.getClientStoreDeliveryAddress();
        if (!mounted) return;
        if (saved != null) {
          setState(() {
            _savedDeliveryAddress = saved;
            _addressController.text = saved.address;
            _livesInBuilding = saved.residenceType == 'APARTMENT';
            _complementController.text = saved.complement ?? '';
            _deliveryAddressConfirmed = true;
            _deliveryLocation = saved.latitude == null
                ? null
                : LatLng(saved.latitude!, saved.longitude!);
          });
          final storeSlug = _activeStoreSlug;
          if (storeSlug != null) {
            await _calculateDelivery(address: saved.address);
          }
          return;
        }
      } catch (error) {
        if (!mounted) return;
        setState(() {
          _deliveryAddressError =
              'Não foi possível carregar o endereço salvo: $error';
        });
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text('Não foi possível carregar o endereço salvo: $error'),
          ),
        );
      }
    }
    if (mounted && _hasLocationSession) {
      await _useCurrentDeliveryLocation();
    }
  }

  Future<bool> _saveClientDeliveryAddress() async {
    final address = _addressController.text.trim();
    final apartment = _livesInBuilding;
    if (!_hasClientSession ||
        !_delivery ||
        address.isEmpty ||
        apartment == null) {
      return false;
    }
    _deliveryAddressSaveDebounce?.cancel();
    if (mounted) {
      setState(() {
        _savingDeliveryAddress = true;
        _deliveryAddressSaveError = null;
      });
    }
    try {
      final saved = await _storeService.saveClientStoreDeliveryAddress(
        address: address,
        residenceType: apartment ? 'APARTMENT' : 'HOUSE',
        complement: apartment ? _complementController.text : null,
        latitude: _deliveryLocation?.latitude,
        longitude: _deliveryLocation?.longitude,
      );
      if (!mounted) return true;
      setState(() => _savedDeliveryAddress = saved);
      return true;
    } catch (error) {
      if (!mounted) return false;
      setState(() {
        _deliveryAddressSaveError =
            'Não foi possível salvar para o próximo pedido: $error';
      });
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(
            'Não foi possível salvar o endereço para o próximo pedido: $error',
          ),
        ),
      );
      return false;
    } finally {
      if (mounted) setState(() => _savingDeliveryAddress = false);
    }
  }

  void _selectResidenceType(bool apartment) {
    if (!_hasClientSession || _sending || _savingDeliveryAddress) return;
    setState(() {
      _livesInBuilding = apartment;
      _editingBuildingChoice = false;
      _deliveryAddressSaveError = null;
      if (!apartment) _complementController.clear();
    });
    unawaited(_saveClientDeliveryAddress());
  }

  void _scheduleDeliveryAddressSave() {
    _deliveryAddressSaveDebounce?.cancel();
    _deliveryAddressSaveDebounce = Timer(
      const Duration(milliseconds: 500),
      () => unawaited(_saveClientDeliveryAddress()),
    );
  }

  void _openLoginForDeliveryAddress() {
    context.go(
      Uri(
        path: '/login',
        queryParameters: const {'returnTo': '/cart'},
      ).toString(),
    );
  }

  void _requireLocationSession() {
    setState(() {
      _deliveryAddressError =
          'Entre na sua conta para preencher o endereço pela localização. '
          'Você também pode digitá-lo abaixo.';
    });
  }

  Future<void> _useCurrentDeliveryLocation() async {
    if (!_hasLocationSession) {
      _requireLocationSession();
      return;
    }
    setState(() {
      _locatingDeliveryAddress = true;
      _deliveryAddressError = null;
    });
    try {
      final position = (await _locationProvider.getCurrentLocation()).position;
      await _setDeliveryLocation(LatLng(position.latitude, position.longitude));
    } catch (error) {
      if (!mounted) return;
      setState(() {
        _deliveryAddressError = error.toString().replaceFirst(
          'Exception: ',
          '',
        );
      });
    } finally {
      if (mounted) setState(() => _locatingDeliveryAddress = false);
    }
  }

  void _onDeliveryAddressFocusChanged() {
    if (!mounted) return;
    if (!_addressFocusNode.hasFocus) {
      _addressSearchDebounce?.cancel();
      _addressSearchSequence++;
      setState(() {
        _deliveryAddressSuggestions = const [];
        _searchingDeliveryAddress = false;
      });
      return;
    }
    setState(() {});
  }

  List<RidePaymentMethodOption> _orderPaymentMethods({
    required bool diningOrder,
  }) => [
    if (_pixAvailable && (_deliveryEnabled || _pickupEnabled))
      const RidePaymentMethodOption(
        key: 'PIX',
        label: 'Pix pelo Mercado Pago',
        subtitle: 'Pagamento online pelo Mercado Pago',
        icon: Icons.pix_rounded,
        color: AppAppearance.ridePaymentGreen,
      ),
    if (_delivery && _deliveryEnabled) ...[
      const RidePaymentMethodOption(
        key: 'CASH_ON_DELIVERY',
        label: 'Dinheiro',
        subtitle: 'Pague ao receber o pedido',
        icon: Icons.payments_rounded,
        color: AppAppearance.ridePaymentGreen,
      ),
      if (_pointAvailable)
        const RidePaymentMethodOption(
          key: 'CARD_ON_DELIVERY',
          label: 'Cartão na maquininha Point',
          subtitle: 'Pagamento na maquininha da loja ao receber',
          icon: Icons.credit_card_rounded,
          color: AppAppearance.ridePaymentGreen,
        ),
    ] else if (!_delivery && _pickupEnabled) ...[
      RidePaymentMethodOption(
        key: 'CASH_AT_PICKUP',
        label: 'Dinheiro',
        subtitle: diningOrder
            ? 'Pague à equipe no local'
            : 'Pague ao retirar na loja',
        icon: Icons.payments_rounded,
        color: AppAppearance.ridePaymentGreen,
      ),
      if (!diningOrder || _pointAvailable)
        RidePaymentMethodOption(
          key: 'CARD_AT_PICKUP',
          label: diningOrder ? 'Cartão na maquininha Point' : 'Cartão',
          subtitle: diningOrder
              ? 'Pague à equipe com a maquininha Point'
              : 'Pague com cartão ao retirar na loja',
          icon: Icons.credit_card_rounded,
          color: AppAppearance.ridePaymentGreen,
        ),
    ],
  ];

  void _onDeliveryAddressChanged(String value) {
    final saved = _savedDeliveryAddress;
    final matchesSavedAddress =
        saved != null &&
        _normalizeAddress(value) == _normalizeAddress(saved.address);
    setState(() {
      _deliveryLocation = null;
      _invalidateDeliveryQuote();
      _deliveryAddressError = null;
      _deliveryAddressSuggestions = const [];
      _locatingDeliveryAddress = false;
      _deliveryAddressConfirmed = matchesSavedAddress;
      _livesInBuilding = matchesSavedAddress
          ? saved.residenceType == 'APARTMENT'
          : null;
      _complementController.text = matchesSavedAddress
          ? saved.complement ?? ''
          : '';
      if (matchesSavedAddress &&
          saved.latitude != null &&
          saved.longitude != null) {
        _deliveryLocation = LatLng(saved.latitude!, saved.longitude!);
      }
    });

    _addressSearchDebounce?.cancel();
    final query = value.trim();
    final sequence = ++_addressSearchSequence;
    if (query.length < 3 || !_hasLocationSession) {
      setState(() => _searchingDeliveryAddress = false);
      return;
    }
    setState(() => _searchingDeliveryAddress = true);
    _addressSearchDebounce = Timer(const Duration(milliseconds: 350), () {
      unawaited(_searchDeliveryAddresses(query, sequence));
    });
  }

  Future<void> _searchDeliveryAddresses(String query, int sequence) async {
    try {
      final suggestions = await _mapsService.searchPlaces(
        query,
        language: 'pt-BR',
        biasLat: _deliveryLocation?.latitude,
        biasLng: _deliveryLocation?.longitude,
        radiusMeters: MapsService.defaultSearchRadiusMeters,
      );
      if (!mounted || sequence != _addressSearchSequence) return;
      setState(() {
        _deliveryAddressSuggestions = suggestions
            .where(
              (prediction) => prediction.kind == PlacePredictionKind.address,
            )
            .take(5)
            .toList(growable: false);
        _searchingDeliveryAddress = false;
      });
    } catch (error) {
      if (!mounted || sequence != _addressSearchSequence) return;
      setState(() {
        _searchingDeliveryAddress = false;
        _deliveryAddressSuggestions = const [];
        _deliveryAddressError =
            'Não foi possível carregar sugestões de endereço: $error';
      });
    }
  }

  Future<void> _selectDeliveryAddress(PlacePrediction prediction) async {
    _addressSearchDebounce?.cancel();
    final sequence = ++_addressSearchSequence;
    setState(() {
      _searchingDeliveryAddress = true;
      _deliveryAddressSuggestions = const [];
      _deliveryAddressError = null;
      _invalidateDeliveryQuote();
    });
    try {
      final location =
          prediction.location ??
          await _mapsService.getPlaceDetails(
            prediction.placeId,
            sessionToken: prediction.meta?['sessionToken'] as String?,
          );
      if (!mounted || sequence != _addressSearchSequence) return;
      setState(() {
        _addressController.text =
            location?.formattedAddress ?? prediction.description;
        _deliveryLocation = location == null
            ? null
            : LatLng(location.lat, location.lng);
        _deliveryAddressConfirmed = true;
        _editingDeliveryAddress = false;
        _searchingDeliveryAddress = false;
      });
      _restoreSavedResidenceTypeForAddress(_addressController.text);
      _addressFocusNode.unfocus();
      await _calculateDelivery(address: _addressController.text);
    } catch (error) {
      if (!mounted || sequence != _addressSearchSequence) return;
      setState(() {
        _searchingDeliveryAddress = false;
        _deliveryAddressError =
            'Não foi possível selecionar este endereço: $error';
      });
    }
  }

  Future<void> _chooseDeliveryLocationOnMap() async {
    if (!_hasLocationSession) {
      _requireLocationSession();
      return;
    }
    final selection = await showAppFullscreenModal<DeliveryLocationSelection>(
      context: context,
      builder: (_) => DeliveryLocationPickerDialog(
        initialPosition: _deliveryLocation,
        initialAddress: _deliveryLocation == null
            ? null
            : _addressController.text,
        showMapTiles: widget.showMapTiles,
        reverseGeocode: (position) =>
            _mapsService.reverseGeocode(position.latitude, position.longitude),
      ),
    );
    if (selection != null) {
      await _setDeliveryLocation(
        selection.position,
        resolvedAddress: selection.address,
      );
    }
  }

  Future<void> _setDeliveryLocation(
    LatLng location, {
    String? resolvedAddress,
  }) async {
    if (!_hasLocationSession) {
      _requireLocationSession();
      return;
    }
    _addressSearchDebounce?.cancel();
    final sequence = ++_addressSearchSequence;
    setState(() {
      _locatingDeliveryAddress = true;
      _deliveryAddressError = null;
      _deliveryLocation = null;
      _deliveryAddressSuggestions = const [];
      _searchingDeliveryAddress = false;
      _invalidateDeliveryQuote();
    });
    var acceptedAddress = resolvedAddress;
    try {
      final address =
          acceptedAddress ??
          await _mapsService.reverseGeocode(
            location.latitude,
            location.longitude,
          );
      if (address == null || address.trim().isEmpty) {
        throw Exception('Não foi possível identificar o endereço deste local.');
      }
      if (!mounted || sequence != _addressSearchSequence) return;
      setState(() {
        _deliveryLocation = location;
        _addressController.text = address;
        _deliveryAddressConfirmed = true;
        _editingDeliveryAddress = false;
      });
      _restoreSavedResidenceTypeForAddress(address);
      acceptedAddress = address;
    } catch (error) {
      if (!mounted || sequence != _addressSearchSequence) return;
      setState(() {
        _deliveryAddressError = error.toString().replaceFirst(
          'Exception: ',
          '',
        );
      });
    } finally {
      if (mounted && sequence == _addressSearchSequence) {
        setState(() => _locatingDeliveryAddress = false);
      }
    }
    if (acceptedAddress != null && sequence == _addressSearchSequence) {
      await _calculateDelivery(address: acceptedAddress);
    }
  }

  void _editDeliveryAddress() {
    _addressSearchDebounce?.cancel();
    _addressSearchSequence++;
    setState(() {
      _deliveryLocation = null;
      _deliveryAddressConfirmed = false;
      _livesInBuilding = null;
      _complementController.clear();
      _editingBuildingChoice = false;
      _invalidateDeliveryQuote();
      _deliveryAddressError = null;
      _deliveryAddressSuggestions = const [];
      _searchingDeliveryAddress = false;
    });
    _addressController.clear();
    _addressFocusNode.requestFocus();
  }

  void _showDeliveryAddressEditor() {
    setState(() => _editingDeliveryAddress = true);
  }

  void _restoreSavedResidenceTypeForAddress(String address) {
    final saved = _savedDeliveryAddress;
    final matchesSavedAddress =
        saved != null &&
        _normalizeAddress(address) == _normalizeAddress(saved.address);
    setState(() {
      _livesInBuilding = matchesSavedAddress
          ? saved.residenceType == 'APARTMENT'
          : null;
      _complementController.text = matchesSavedAddress
          ? saved.complement ?? ''
          : '';
      _editingBuildingChoice = false;
    });
  }

  String _normalizeAddress(String address) =>
      address.trim().toLowerCase().replaceAll(RegExp(r'\s+'), ' ');

  void _invalidateDeliveryQuote() {
    _deliveryQuoteRequestSequence++;
    _deliveryQuote = null;
    _quotingDelivery = false;
    _deliveryQuoteError = null;
  }

  void _onDeliveryMethodChanged(bool delivery) {
    if (delivery ? !_deliveryEnabled : !_pickupEnabled) return;
    final shouldRecalculate =
        delivery &&
        !_delivery &&
        _deliveryLocation != null &&
        _addressController.text.trim().isNotEmpty;
    setState(() {
      _delivery = delivery;
      _deliveryMethodConfirmed = true;
      _invalidateDeliveryQuote();
      if (!_delivery &&
          (_paymentMethod == 'CASH_ON_DELIVERY' ||
              _paymentMethod == 'CARD_ON_DELIVERY')) {
        _paymentMethod = 'CASH_AT_PICKUP';
      } else if (_delivery &&
          (_paymentMethod == 'CASH_AT_PICKUP' ||
              _paymentMethod == 'CARD_AT_PICKUP')) {
        _paymentMethod = 'CASH_ON_DELIVERY';
      }
    });
    if (shouldRecalculate) {
      unawaited(_calculateDelivery(address: _addressController.text));
    }
  }

  List<String> get _orderNotes {
    final notes = <String>[
      if (_delivery && _livesInBuilding != null)
        'Tipo de residência: ${_livesInBuilding! ? 'Apartamento' : 'Casa'}',
      if (_delivery && _livesInBuilding == true)
        'Complemento da entrega: ${_complementController.text.trim()}',
      if (_noteController.text.trim().isNotEmpty) _noteController.text.trim(),
    ];
    return notes;
  }

  bool get _hasRequiredDeliveryDetails =>
      _hasClientSession &&
      _deliveryAddressConfirmed &&
      _deliveryLocation != null &&
      _livesInBuilding != null &&
      (_livesInBuilding != true ||
          _complementController.text.trim().isNotEmpty);

  bool _validateDeliveryDetails() {
    if (!_delivery) return true;
    if (!_hasClientSession) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text('Entre para salvar o endereço de entrega.'),
        ),
      );
      _openLoginForDeliveryAddress();
      return false;
    }
    if (!_deliveryAddressConfirmed || _deliveryLocation == null) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text('Selecione o ponto de entrega pelo GPS ou no mapa.'),
        ),
      );
      return false;
    }
    if (_livesInBuilding == null) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Selecione Casa ou Apartamento.')),
      );
      return false;
    }
    if (_livesInBuilding == true && _complementController.text.trim().isEmpty) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Informe o complemento do endereço.')),
      );
      return false;
    }
    return true;
  }

  Widget _checkoutChoiceSummary({
    required Key key,
    required IconData icon,
    required String title,
    required String detail,
    required Key editKey,
    required VoidCallback onEdit,
  }) => Container(
    key: key,
    constraints: const BoxConstraints(minHeight: 68),
    padding: const EdgeInsets.symmetric(
      horizontal: AppAppearance.spacing12,
      vertical: AppAppearance.spacing8,
    ),
    decoration: BoxDecoration(
      color: FreshBuyerStorefrontTheme.card,
      borderRadius: BorderRadius.circular(AppAppearance.radiusCardSmall),
      border: Border.all(color: FreshBuyerStorefrontTheme.border),
    ),
    child: Row(
      children: [
        Icon(icon, color: FreshBuyerStorefrontTheme.ink),
        const SizedBox(width: AppAppearance.spacing12),
        Expanded(
          child: Column(
            mainAxisAlignment: MainAxisAlignment.center,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                title,
                style: const TextStyle(
                  color: FreshBuyerStorefrontTheme.ink,
                  fontWeight: AppAppearance.fontWeightBold,
                ),
              ),
              Text(
                detail,
                maxLines: 2,
                overflow: TextOverflow.ellipsis,
                style: const TextStyle(
                  color: FreshBuyerStorefrontTheme.muted,
                  fontSize: AppAppearance.fontSizeCaption,
                ),
              ),
            ],
          ),
        ),
        TextButton(
          key: editKey,
          onPressed: _sending ? null : onEdit,
          style: AppAppearance.textButtonStyle(
            foregroundColor: FreshBuyerStorefrontTheme.ink,
            minimumSize: const Size(48, 48),
            padding: const EdgeInsets.symmetric(
              horizontal: AppAppearance.spacing8,
            ),
          ),
          child: const Text('Alterar'),
        ),
      ],
    ),
  );

  Widget _receivingMethodOption({
    required bool delivery,
    required String title,
    required String subtitle,
  }) {
    final selected = _delivery == delivery;
    final imageAssetPath = delivery
        ? 'assets/icon/icone2/entrega-de-alimentos.webp'
        : 'assets/icon/icone2/caixa-de-entrega.webp';

    return Semantics(
      key: ValueKey(
        delivery ? 'delivery-method-delivery' : 'delivery-method-pickup',
      ),
      button: true,
      selected: selected,
      label: '$title. $subtitle',
      child: Material(
        color: AppAppearance.paletteTransparent,
        child: InkWell(
          borderRadius: BorderRadius.circular(AppAppearance.radiusCardSmall),
          onTap: _sending ? null : () => _onDeliveryMethodChanged(delivery),
          child: AnimatedContainer(
            duration: const Duration(milliseconds: 160),
            constraints: const BoxConstraints(minHeight: 92),
            padding: const EdgeInsets.all(AppAppearance.spacing10),
            decoration: BoxDecoration(
              color: selected
                  ? AppAppearance.neutralSurface
                  : FreshBuyerStorefrontTheme.card,
              borderRadius: BorderRadius.circular(
                AppAppearance.radiusCardSmall,
              ),
              border: Border.all(
                color: selected
                    ? FreshBuyerStorefrontTheme.ink
                    : FreshBuyerStorefrontTheme.border,
                width: selected ? 1.6 : 1,
              ),
            ),
            child: Row(
              children: [
                if (delivery) ...[
                  _receivingMethodImage(imageAssetPath),
                  const SizedBox(width: AppAppearance.spacing8),
                ],
                Expanded(
                  child: Column(
                    mainAxisAlignment: MainAxisAlignment.center,
                    children: [
                      Text(
                        title,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        textAlign: TextAlign.center,
                        style: const TextStyle(
                          color: FreshBuyerStorefrontTheme.ink,
                          fontSize: AppAppearance.fontSizeBody,
                          fontWeight: AppAppearance.fontWeightExtraBold,
                        ),
                      ),
                      const SizedBox(height: AppAppearance.spacing2),
                      Text(
                        subtitle,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        textAlign: TextAlign.center,
                        style: const TextStyle(
                          color: FreshBuyerStorefrontTheme.muted,
                          fontSize: AppAppearance.fontSizeCaption,
                        ),
                      ),
                    ],
                  ),
                ),
                if (!delivery) ...[
                  const SizedBox(width: AppAppearance.spacing8),
                  _receivingMethodImage(imageAssetPath),
                ],
              ],
            ),
          ),
        ),
      ),
    );
  }

  Widget _receivingMethodImage(String assetPath) => RemoteAssetImage(
    assetPath: assetPath,
    width: 42,
    height: 42,
    fit: BoxFit.contain,
    excludeFromSemantics: true,
    fallbackToLocal: false,
    errorBuilder: (_, _, _) => const SizedBox.shrink(),
  );

  Widget _residenceTypeOption({required bool apartment}) {
    final selected = _livesInBuilding == apartment;
    final title = apartment ? 'Apartamento' : 'Casa';
    final iconAsset = apartment
        ? 'assets/icon/icone2/apartamento.webp'
        : 'assets/icon/icone2/casa-limpa.webp';
    final key = apartment
        ? 'delivery-residence-apartment'
        : 'delivery-residence-house';
    return Semantics(
      key: ValueKey(key),
      button: true,
      selected: selected,
      label: title,
      child: Material(
        color: AppAppearance.paletteTransparent,
        child: InkWell(
          borderRadius: BorderRadius.circular(AppAppearance.radiusCardSmall),
          onTap: _sending || _savingDeliveryAddress
              ? null
              : () => _selectResidenceType(apartment),
          child: AnimatedContainer(
            duration: const Duration(milliseconds: 160),
            constraints: const BoxConstraints(minHeight: 92),
            padding: const EdgeInsets.symmetric(
              horizontal: AppAppearance.spacing8,
              vertical: AppAppearance.spacing10,
            ),
            decoration: BoxDecoration(
              color: selected
                  ? AppAppearance.neutralSurface
                  : FreshBuyerStorefrontTheme.card,
              borderRadius: BorderRadius.circular(
                AppAppearance.radiusCardSmall,
              ),
              border: Border.all(
                color: selected
                    ? FreshBuyerStorefrontTheme.ink
                    : FreshBuyerStorefrontTheme.border,
                width: selected ? AppAppearance.layoutSize2 : 1,
              ),
            ),
            child: AppButtonContent(
              leading: RemoteAssetImage(
                assetPath: iconAsset,
                key: ValueKey(
                  apartment
                      ? 'delivery-residence-icon-apartment'
                      : 'delivery-residence-icon-house',
                ),
                width: AppAppearance.layoutSize36,
                height: AppAppearance.layoutSize36,
                fit: BoxFit.contain,
                excludeFromSemantics: true,
                fallbackToLocal: false,
              ),
              label: Text(
                title,
                textAlign: TextAlign.center,
                style: const TextStyle(
                  color: FreshBuyerStorefrontTheme.ink,
                  fontSize: AppAppearance.fontSizeCaption,
                  fontWeight: AppAppearance.fontWeightExtraBold,
                ),
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
              ),
              trailing: selected
                  ? const Icon(
                      Icons.check_circle_rounded,
                      color: FreshBuyerStorefrontTheme.ink,
                      size: AppAppearance.layoutSize20,
                    )
                  : null,
              gap: AppAppearance.spacing6,
              expandLabel: true,
            ),
          ),
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final cart = context.watch<StoreCart>();
    final isDiningOrder = cart.diningOrderChannel != 'STORE';
    final cartBloc = context.read<StoreCartBloc?>();
    final cartState = cartBloc?.state;
    final syncNotice = cartState?.syncNotice ?? cart.syncNotice;
    final syncError = cartState?.syncError ?? cart.syncError;
    final isSyncing = cartState?.isSyncing ?? cart.isSyncing;
    final hasSyncConflict = cartState?.hasSyncConflict ?? cart.hasSyncConflict;
    _restoreStoreHomeWhenCartIsEmpty(cart);
    final phone = normalizeWhatsAppNumber(cart.storePhone);
    final createsCloudflareOrder = _activeStoreSlug != null;
    final storeType = widget.storeType ?? _loadedStore?.type;
    final storeBrandColor = widget.storeBrandColor ?? _loadedStore?.brandColor;
    final checkoutButtonColor = createsCloudflareOrder
        ? FreshBuyerStorefrontTheme.isPharmacyType(storeType)
              ? FreshBuyerStorefrontTheme.storeBrandColor(
                  storeType: storeType,
                  brandColor: storeBrandColor,
                )
              : FreshBuyerStorefrontTheme.profileTabSelected
        : FreshBuyerStorefrontTheme.brand;
    final orderTotalCents = createsCloudflareOrder
        ? _orderTotalCents(cart)
        : null;
    final auth = context.watch<AuthProvider?>();
    final isClient =
        auth?.user?.role == 'CLIENT' ||
        (auth == null && _tokenProvider()?.isNotEmpty == true);
    return Theme(
      data: FreshBuyerStorefrontTheme.data(
        context,
        brandColor: storeBrandColor,
        storeType: storeType,
      ),
      child: Scaffold(
        backgroundColor: _StorefrontColors.background,
        appBar: AppBar(
          leading: IconButton(
            tooltip: 'Voltar',
            onPressed: _goBackFromCart,
            icon: const Icon(Icons.arrow_back_rounded),
          ),
          title: const Text('Sua sacola'),
          actions: [
            Padding(
              padding: const EdgeInsets.only(right: AppAppearance.spacing8),
              child: RemoteAssetImage(
                assetPath: cart.isEmpty
                    ? 'assets/icon/icone2/remedio.webp'
                    : 'assets/icon/icone2/sacolas-de-compras.webp',
                key: const Key('store-cart-header-icon'),
                width: AppAppearance.layoutSize28,
                height: AppAppearance.layoutSize28,
                fit: BoxFit.contain,
                excludeFromSemantics: true,
              ),
            ),
            if (!cart.isEmpty)
              TextButton(
                onPressed: cartBloc == null
                    ? cart.clear
                    : () => cartBloc.add(const ClearStoreCart()),
                child: const Text('Esvaziar'),
              ),
          ],
        ),
        body: cart.isEmpty
            ? Center(
                child: Padding(
                  padding: EdgeInsets.fromLTRB(
                    AppAppearance.pageGutter(context),
                    AppAppearance.spacing16,
                    AppAppearance.pageGutter(context),
                    AppAppearance.spacing16,
                  ),
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      const Text('Sua sacola está vazia.'),
                      if (syncNotice != null) ...[
                        const SizedBox(height: AppAppearance.layoutSize12),
                        _cartSyncNotice(syncNotice),
                      ],
                    ],
                  ),
                ),
              )
            : ListView(
                padding: EdgeInsets.fromLTRB(
                  AppAppearance.pageGutter(context),
                  AppAppearance.spacing8,
                  AppAppearance.pageGutter(context),
                  AppAppearance.spacing24,
                ),
                children: [
                  if (isSyncing) ...[
                    const LinearProgressIndicator(),
                    const SizedBox(height: AppAppearance.layoutSize8),
                    const Text('Salvando sua sacola...'),
                    const SizedBox(height: AppAppearance.layoutSize12),
                  ],
                  if (syncNotice != null) ...[
                    _cartSyncNotice(syncNotice),
                    const SizedBox(height: AppAppearance.layoutSize12),
                  ],
                  if (syncError != null) ...[
                    Container(
                      padding: const EdgeInsets.all(AppAppearance.spacing12),
                      decoration: BoxDecoration(
                        color: AppAppearance.colorFFFFF3E0,
                        borderRadius: BorderRadius.circular(
                          AppAppearance.radiusMedium,
                        ),
                      ),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            syncError,
                            style: const TextStyle(
                              color: AppAppearance.colorFF8A4B08,
                              fontWeight: AppAppearance.fontWeightSemiBold,
                            ),
                          ),
                          const SizedBox(height: AppAppearance.layoutSize8),
                          if (hasSyncConflict)
                            Wrap(
                              spacing: 8,
                              runSpacing: 8,
                              children: [
                                OutlinedButton(
                                  onPressed: () => cartBloc == null
                                      ? unawaited(cart.useServerCart())
                                      : cartBloc.add(
                                          const UseServerStoreCart(),
                                        ),
                                  style: AppAppearance.outlinedButtonStyle(
                                    minimumSize: const Size(
                                      AppAppearance.layoutSize48,
                                      AppAppearance.layoutSize48,
                                    ),
                                  ),
                                  child: const Text('Usar outra versão'),
                                ),
                                FilledButton(
                                  onPressed: cartBloc == null
                                      ? () => unawaited(
                                          cart.replaceServerCartWithDeviceCart(),
                                        )
                                      : () => cartBloc.add(
                                          const ReplaceServerStoreCart(),
                                        ),
                                  style: AppAppearance.filledButtonStyle(
                                    minimumSize: const Size(
                                      AppAppearance.layoutSize48,
                                      AppAppearance.layoutSize48,
                                    ),
                                  ),
                                  child: const Text('Manter esta sacola'),
                                ),
                              ],
                            )
                          else
                            TextButton.icon(
                              onPressed: cartBloc == null
                                  ? () => unawaited(cart.retrySync())
                                  : () => cartBloc.add(
                                      const RetryStoreCartSync(),
                                    ),
                              style: AppAppearance.textButtonStyle(
                                minimumSize: const Size(
                                  AppAppearance.layoutSize48,
                                  AppAppearance.layoutSize48,
                                ),
                              ),
                              icon: const Icon(Icons.refresh_rounded),
                              label: const Text('Tentar novamente'),
                            ),
                        ],
                      ),
                    ),
                    const SizedBox(height: AppAppearance.layoutSize12),
                  ],
                  if (createsCloudflareOrder &&
                      !isClient &&
                      !isDiningOrder) ...[
                    const ListTile(
                      contentPadding: EdgeInsets.zero,
                      leading: Icon(Icons.lock_outline_rounded),
                      title: Text('Entre para enviar seu pedido'),
                      subtitle: Text(
                        'Você pode explorar e montar a sacola como visitante.',
                      ),
                    ),
                    const SizedBox(height: AppAppearance.layoutSize8),
                  ],
                  Text(
                    cart.storeName,
                    style: const TextStyle(
                      fontSize: AppAppearance.fontSizeTitleLarge,
                      fontWeight: AppAppearance.fontWeightBlack,
                    ),
                  ),
                  if (createsCloudflareOrder &&
                      _storeOrderBlockedMessage != null) ...[
                    const SizedBox(height: AppAppearance.spacing8),
                    Container(
                      key: const ValueKey('closed-store-order-notice'),
                      padding: const EdgeInsets.all(AppAppearance.spacing12),
                      decoration: BoxDecoration(
                        color: AppAppearance.appRed.withValues(alpha: 0.1),
                        borderRadius: BorderRadius.circular(
                          AppAppearance.radiusCardSmall,
                        ),
                      ),
                      child: Row(
                        children: [
                          const Icon(
                            Icons.schedule_rounded,
                            color: AppAppearance.error,
                          ),
                          const SizedBox(width: AppAppearance.spacing8),
                          Expanded(
                            child: Text(
                              _storeOrderBlockedMessage!,
                              style: const TextStyle(
                                color: AppAppearance.error,
                                fontWeight: AppAppearance.fontWeightBold,
                              ),
                            ),
                          ),
                        ],
                      ),
                    ),
                  ],
                  const SizedBox(height: AppAppearance.layoutSize12),
                  for (final (index, line) in cart.lines.indexed)
                    _cartLine(context, cart, index, line),
                  const SizedBox(height: AppAppearance.layoutSize18),
                  const Text(
                    'Como receber?',
                    style: TextStyle(
                      fontSize: AppAppearance.fontSizeLarge,
                      fontWeight: AppAppearance.fontWeightExtraBold,
                    ),
                  ),
                  const SizedBox(height: AppAppearance.layoutSize8),
                  if (isDiningOrder)
                    Container(
                      constraints: const BoxConstraints(minHeight: 68),
                      padding: const EdgeInsets.symmetric(
                        horizontal: AppAppearance.spacing12,
                        vertical: AppAppearance.spacing8,
                      ),
                      decoration: BoxDecoration(
                        color: FreshBuyerStorefrontTheme.card,
                        borderRadius: BorderRadius.circular(
                          AppAppearance.radiusCardSmall,
                        ),
                        border: Border.all(
                          color: FreshBuyerStorefrontTheme.border,
                        ),
                      ),
                      child: ListTile(
                        contentPadding: EdgeInsets.zero,
                        leading: const Icon(Icons.table_restaurant_outlined),
                        title: Text('Mesa: ${cart.diningTableLabel ?? '—'}'),
                        subtitle: Text(
                          cart.diningOrderChannel == 'WAITER'
                              ? 'Pedido registrado pela equipe'
                              : 'Pedido pelo QR da mesa',
                        ),
                      ),
                    )
                  else if (_deliveryMethodConfirmed)
                    _checkoutChoiceSummary(
                      key: const Key('delivery-method-summary'),
                      editKey: const Key('delivery-method-summary-edit'),
                      icon: _delivery
                          ? Icons.delivery_dining_outlined
                          : Icons.storefront_outlined,
                      title: _delivery ? 'Entrega' : 'Retirada',
                      detail: _delivery ? 'No seu endereço' : 'Na loja',
                      onEdit: () =>
                          setState(() => _deliveryMethodConfirmed = false),
                    )
                  else if (createsCloudflareOrder && _storeAvailabilityLoading)
                    const Row(
                      children: [
                        SizedBox(
                          width: AppAppearance.layoutSize18,
                          height: AppAppearance.layoutSize18,
                          child: CircularProgressIndicator(
                            strokeWidth: AppAppearance.layoutSize2,
                          ),
                        ),
                        SizedBox(width: AppAppearance.spacing8),
                        Expanded(child: Text('Carregando opções da loja')),
                      ],
                    )
                  else if (!createsCloudflareOrder)
                    Row(
                      children: [
                        Expanded(
                          child: _receivingMethodOption(
                            delivery: true,
                            title: 'Entrega',
                            subtitle: 'No seu endereço',
                          ),
                        ),
                        const SizedBox(width: AppAppearance.spacing10),
                        Expanded(
                          child: _receivingMethodOption(
                            delivery: false,
                            title: 'Retirada',
                            subtitle: 'Na loja',
                          ),
                        ),
                      ],
                    )
                  else if (_deliveryEnabled || _pickupEnabled)
                    Row(
                      children: [
                        if (_deliveryEnabled)
                          Expanded(
                            child: _receivingMethodOption(
                              delivery: true,
                              title: 'Entrega',
                              subtitle: 'No seu endereço',
                            ),
                          ),
                        if (_deliveryEnabled && _pickupEnabled)
                          const SizedBox(width: AppAppearance.spacing10),
                        if (_pickupEnabled)
                          Expanded(
                            child: _receivingMethodOption(
                              delivery: false,
                              title: 'Retirada',
                              subtitle: 'Na loja',
                            ),
                          ),
                      ],
                    )
                  else ...[
                    Text(
                      _storeAvailabilityError ??
                          'Esta loja não oferece entrega nem retirada.',
                      style: const TextStyle(color: AppAppearance.error),
                    ),
                    if (_storeAvailabilityError != null)
                      TextButton(
                        onPressed: _storeAvailabilityLoading
                            ? null
                            : _retryStoreAvailability,
                        child: const Text('Tentar novamente'),
                      ),
                  ],
                  if (createsCloudflareOrder &&
                      _storeAvailabilityError != null &&
                      (_deliveryEnabled || _pickupEnabled))
                    Padding(
                      padding: const EdgeInsets.only(
                        top: AppAppearance.spacing8,
                      ),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            _storeAvailabilityError!,
                            style: const TextStyle(color: AppAppearance.error),
                          ),
                          TextButton(
                            onPressed: _storeAvailabilityLoading
                                ? null
                                : _retryStoreAvailability,
                            child: const Text('Tentar novamente'),
                          ),
                        ],
                      ),
                    ),
                  if (createsCloudflareOrder &&
                      _orderPaymentMethods(
                        diningOrder: isDiningOrder,
                      ).isNotEmpty) ...[
                    const SizedBox(height: AppAppearance.layoutSize18),
                    IgnorePointer(
                      ignoring: _sending,
                      child: Opacity(
                        opacity: _sending ? 0.6 : 1,
                        child: RidePaymentMethodSelector(
                          key: const ValueKey('store-order-payment-selector'),
                          selectedMethod: _paymentMethod,
                          methods: _orderPaymentMethods(
                            diningOrder: isDiningOrder,
                          ),
                          activeColor: AppAppearance.ink,
                          onChanged: (method) {
                            setState(() => _paymentMethod = method);
                          },
                        ),
                      ),
                    ),
                  ],
                  if (createsCloudflareOrder &&
                      isDiningOrder &&
                      !isClient &&
                      _paymentMethod == 'PIX') ...[
                    const SizedBox(height: AppAppearance.layoutSize12),
                    TextField(
                      key: const ValueKey('guest-dining-pix-email'),
                      controller: _guestPixEmailController,
                      keyboardType: TextInputType.emailAddress,
                      textInputAction: TextInputAction.done,
                      autofillHints: const [AutofillHints.email],
                      decoration: const InputDecoration(
                        labelText: 'E-mail para o comprovante Pix',
                        hintText: 'voce@exemplo.com',
                        border: OutlineInputBorder(),
                      ),
                    ),
                  ],
                  if (_delivery) ...[
                    const SizedBox(height: AppAppearance.layoutSize12),
                    if (_deliveryAddressConfirmed &&
                        _addressController.text.trim().isNotEmpty &&
                        !_editingDeliveryAddress)
                      _checkoutChoiceSummary(
                        key: const Key('delivery-address-summary'),
                        editKey: const Key('delivery-address-summary-edit'),
                        icon: Icons.location_on_outlined,
                        title: 'Endereço de entrega',
                        detail: _addressController.text.trim(),
                        onEdit: _showDeliveryAddressEditor,
                      )
                    else ...[
                      TextField(
                        key: const Key('delivery-address-field'),
                        controller: _addressController,
                        focusNode: _addressFocusNode,
                        maxLength: 200,
                        textInputAction: TextInputAction.next,
                        onChanged: _onDeliveryAddressChanged,
                        decoration: InputDecoration(
                          labelText: 'Endereço para entrega',
                          hintText: 'Rua, número e bairro',
                          border: OutlineInputBorder(),
                          suffixIcon: IconButton(
                            tooltip: 'Usar minha localização',
                            onPressed: _locatingDeliveryAddress || _sending
                                ? null
                                : _useCurrentDeliveryLocation,
                            icon: _locatingDeliveryAddress
                                ? const SizedBox(
                                    width: AppAppearance.layoutSize20,
                                    height: AppAppearance.layoutSize20,
                                    child: CircularProgressIndicator(
                                      strokeWidth: AppAppearance.layoutSize2,
                                    ),
                                  )
                                : const Icon(Icons.my_location),
                          ),
                        ),
                      ),
                      if (_addressFocusNode.hasFocus &&
                          _addressController.text.trim().length >= 3)
                        _buildDeliveryAddressSuggestions(),
                      const SizedBox(height: AppAppearance.layoutSize4),
                      Wrap(
                        spacing: 4,
                        runSpacing: 0,
                        children: [
                          TextButton.icon(
                            onPressed: _sending ? null : _editDeliveryAddress,
                            icon: const Icon(Icons.edit_location_alt_outlined),
                            label: const Text('Escolher outro endereço'),
                          ),
                          TextButton.icon(
                            onPressed: _locatingDeliveryAddress || _sending
                                ? null
                                : _chooseDeliveryLocationOnMap,
                            icon: const Icon(Icons.map_outlined),
                            label: const Text('Selecionar no mapa'),
                          ),
                        ],
                      ),
                      if (_deliveryAddressError != null)
                        Padding(
                          padding: const EdgeInsets.only(
                            bottom: AppAppearance.spacing8,
                          ),
                          child: Text(
                            _deliveryAddressError!,
                            style: TextStyle(
                              color: Theme.of(context).colorScheme.error,
                            ),
                          ),
                        ),
                    ],
                    const SizedBox(height: AppAppearance.layoutSize8),
                    if (_livesInBuilding != null && !_editingBuildingChoice)
                      _checkoutChoiceSummary(
                        key: const Key('delivery-building-summary'),
                        editKey: const Key('delivery-building-summary-edit'),
                        icon: _livesInBuilding!
                            ? Icons.apartment_outlined
                            : Icons.home_outlined,
                        title: 'Tipo do endereço',
                        detail: _livesInBuilding!
                            ? 'Apartamento${_complementController.text.trim().isEmpty ? '' : ' · ${_complementController.text.trim()}'}'
                            : 'Casa',
                        onEdit: () =>
                            setState(() => _editingBuildingChoice = true),
                      )
                    else if (isClient) ...[
                      const Text(
                        'Qual é o tipo do endereço?',
                        style: TextStyle(
                          fontWeight: AppAppearance.fontWeightBold,
                        ),
                      ),
                      const SizedBox(height: AppAppearance.layoutSize4),
                      Row(
                        key: _editingBuildingChoice
                            ? const Key('delivery-building-choice')
                            : const Key('delivery-residence-choice'),
                        children: [
                          Expanded(
                            child: _residenceTypeOption(apartment: false),
                          ),
                          const SizedBox(width: AppAppearance.spacing10),
                          Expanded(
                            child: _residenceTypeOption(apartment: true),
                          ),
                        ],
                      ),
                    ] else ...[
                      Container(
                        key: const Key('delivery-residence-login-required'),
                        padding: const EdgeInsets.all(AppAppearance.spacing12),
                        decoration: BoxDecoration(
                          color: FreshBuyerStorefrontTheme.card,
                          borderRadius: BorderRadius.circular(
                            AppAppearance.radiusCardSmall,
                          ),
                          border: Border.all(
                            color: FreshBuyerStorefrontTheme.border,
                          ),
                        ),
                        child: Row(
                          children: [
                            const Icon(Icons.lock_outline_rounded),
                            const SizedBox(width: AppAppearance.spacing10),
                            const Expanded(
                              child: Text(
                                'Entre na sua conta para escolher e salvar Casa ou Apartamento.',
                              ),
                            ),
                            TextButton(
                              onPressed: _sending
                                  ? null
                                  : _openLoginForDeliveryAddress,
                              style: AppAppearance.textButtonStyle(
                                minimumSize: const Size(
                                  AppAppearance.layoutSize48,
                                  AppAppearance.layoutSize48,
                                ),
                              ),
                              child: const Text('Entrar'),
                            ),
                          ],
                        ),
                      ),
                    ],
                    if (_livesInBuilding == true) ...[
                      const SizedBox(height: AppAppearance.layoutSize8),
                      TextField(
                        key: const Key('delivery-complement-field'),
                        controller: _complementController,
                        maxLength: 120,
                        textInputAction: TextInputAction.next,
                        onChanged: (_) {
                          setState(() {});
                          _scheduleDeliveryAddressSave();
                        },
                        onSubmitted: (_) =>
                            unawaited(_saveClientDeliveryAddress()),
                        decoration: const InputDecoration(
                          labelText: 'Complemento (obrigatório)',
                          hintText: 'Bloco, apartamento ou portaria',
                          border: OutlineInputBorder(),
                        ),
                      ),
                    ],
                    if (_savingDeliveryAddress) ...[
                      const SizedBox(height: AppAppearance.layoutSize8),
                      const Row(
                        children: [
                          SizedBox(
                            width: AppAppearance.layoutSize18,
                            height: AppAppearance.layoutSize18,
                            child: CircularProgressIndicator(
                              strokeWidth: AppAppearance.layoutSize2,
                            ),
                          ),
                          SizedBox(width: AppAppearance.layoutSize8),
                          Text('Salvando para o próximo pedido...'),
                        ],
                      ),
                    ],
                    if (_deliveryAddressSaveError != null) ...[
                      const SizedBox(height: AppAppearance.layoutSize4),
                      Text(
                        _deliveryAddressSaveError!,
                        key: const Key('delivery-address-save-error'),
                        style: TextStyle(
                          color: Theme.of(context).colorScheme.error,
                        ),
                      ),
                      TextButton(
                        onPressed: _savingDeliveryAddress
                            ? null
                            : () => unawaited(_saveClientDeliveryAddress()),
                        child: const Text('Tentar salvar novamente'),
                      ),
                    ],
                    if (_savedDeliveryAddress != null &&
                        _deliveryAddressSaveError == null &&
                        _normalizeAddress(_addressController.text) ==
                            _normalizeAddress(_savedDeliveryAddress!.address))
                      const Padding(
                        padding: EdgeInsets.only(top: AppAppearance.spacing4),
                        child: Text(
                          'Endereço salvo para o próximo pedido.',
                          style: TextStyle(
                            color: FreshBuyerStorefrontTheme.muted,
                            fontSize: AppAppearance.fontSizeCaption,
                          ),
                        ),
                      ),
                    if (createsCloudflareOrder) ...[
                      const SizedBox(height: AppAppearance.layoutSize8),
                      if (_quotingDelivery)
                        Semantics(
                          liveRegion: true,
                          child: const Row(
                            children: [
                              SizedBox(
                                width: AppAppearance.layoutSize18,
                                height: AppAppearance.layoutSize18,
                                child: CircularProgressIndicator(
                                  strokeWidth: AppAppearance.layoutSize2,
                                ),
                              ),
                              SizedBox(width: AppAppearance.layoutSize8),
                              Text('Calculando taxa de entrega...'),
                            ],
                          ),
                        )
                      else if (_deliveryQuoteError != null)
                        Row(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Icon(
                              Icons.error_outline,
                              color: Theme.of(context).colorScheme.error,
                              size: AppAppearance.layoutSize20,
                            ),
                            const SizedBox(width: AppAppearance.layoutSize8),
                            Expanded(
                              child: Text(
                                _deliveryQuoteError!,
                                style: TextStyle(
                                  color: Theme.of(context).colorScheme.error,
                                ),
                              ),
                            ),
                            TextButton(
                              onPressed: _sending
                                  ? null
                                  : () => unawaited(
                                      _calculateDelivery(
                                        address: _addressController.text,
                                      ),
                                    ),
                              child: const Text('Tentar novamente'),
                            ),
                          ],
                        ),
                    ] else
                      const Text(
                        'A loja confirmará a taxa de entrega.',
                        style: TextStyle(color: _StorefrontColors.muted),
                      ),
                  ],
                  const SizedBox(height: AppAppearance.layoutSize12),
                  TextField(
                    controller: _noteController,
                    maxLength: 240,
                    minLines: 2,
                    maxLines: 4,
                    decoration: const InputDecoration(
                      labelText: 'Observação do pedido',
                      hintText: 'Instruções para a loja',
                      border: OutlineInputBorder(),
                    ),
                  ),
                  const SizedBox(height: AppAppearance.layoutSize14),
                  _summary(cart, createsCloudflareOrder),
                  if (!createsCloudflareOrder && phone == null) ...[
                    const SizedBox(height: AppAppearance.layoutSize12),
                    const Text(
                      'Esta loja ainda não tem um número de WhatsApp válido cadastrado.',
                      style: TextStyle(color: AppAppearance.paletteRed),
                    ),
                  ],
                  const SizedBox(height: AppAppearance.layoutSize12),
                  Text(
                    createsCloudflareOrder
                        ? _paymentMethod == 'PIX'
                              ? 'O pedido só será processado após a confirmação do Pix.'
                              : 'O pagamento será feito diretamente ao entregador ou à loja no momento combinado.'
                        : 'O pagamento será combinado diretamente com a loja. Nenhum pagamento é feito pelo aplicativo.',
                    style: const TextStyle(
                      color: _StorefrontColors.muted,
                      fontSize: AppAppearance.fontSizeSmall,
                    ),
                  ),
                ],
              ),
        bottomNavigationBar: cart.isEmpty
            ? null
            : SafeArea(
                minimum: const EdgeInsets.fromLTRB(
                  AppAppearance.spacing16,
                  AppAppearance.spacing8,
                  AppAppearance.spacing16,
                  AppAppearance.spacing12,
                ),
                child: SizedBox(
                  height: AppAppearance.layoutSize54,
                  child: ElevatedButton(
                    style: AppAppearance.elevatedButtonStyle(
                      backgroundColor: checkoutButtonColor,
                      foregroundColor: AppAppearance.paletteWhite,
                      disabledBackgroundColor: AppAppearance.neutralGray,
                      disabledForegroundColor: AppAppearance.muted,
                      padding: const EdgeInsets.symmetric(
                        horizontal: AppAppearance.spacing8,
                      ),
                    ),
                    onPressed:
                        (!createsCloudflareOrder && phone == null) ||
                            (createsCloudflareOrder &&
                                (_storeAvailabilityLoading ||
                                    _storeOrderBlockedMessage != null ||
                                    !(_delivery
                                        ? _deliveryEnabled
                                        : _pickupEnabled))) ||
                            (createsCloudflareOrder &&
                                _delivery &&
                                (_deliveryQuote == null ||
                                    !_hasRequiredDeliveryDetails)) ||
                            (_delivery && !_hasRequiredDeliveryDetails) ||
                            _sending
                        ? null
                        : _sendOrder,
                    child: Row(
                      children: [
                        Expanded(
                          child: Center(
                            child: Row(
                              mainAxisSize: MainAxisSize.min,
                              children: [
                                if (_sending) ...[
                                  const SizedBox(
                                    width: AppAppearance.layoutSize18,
                                    height: AppAppearance.layoutSize18,
                                    child: CircularProgressIndicator(
                                      color: AppAppearance.paletteWhite,
                                      strokeWidth: AppAppearance.layoutSize2,
                                    ),
                                  ),
                                  const SizedBox(width: AppAppearance.spacing8),
                                ],
                                Flexible(
                                  child: Text(
                                    createsCloudflareOrder
                                        ? _storeOrderBlockedMessage == null
                                              ? 'Confirmar pedido'
                                              : 'Indisponível'
                                        : 'Enviar pedido pelo WhatsApp',
                                    maxLines: 1,
                                    overflow: TextOverflow.ellipsis,
                                  ),
                                ),
                              ],
                            ),
                          ),
                        ),
                        if (createsCloudflareOrder) ...[
                          const SizedBox(width: AppAppearance.spacing8),
                          Text(
                            orderTotalCents == null
                                ? 'A calcular'
                                : formatStorePrice(orderTotalCents),
                            style: TextStyle(
                              fontSize: orderTotalCents == null
                                  ? AppAppearance.fontSizeSmall
                                  : AppAppearance.fontSizeDisplaySmall,
                              fontWeight: AppAppearance.fontWeightExtraBold,
                            ),
                          ),
                        ],
                      ],
                    ),
                  ),
                ),
              ),
      ),
    );
  }

  Widget _buildDeliveryAddressSuggestions() {
    final suggestions = _deliveryAddressSuggestions;
    if (_searchingDeliveryAddress) {
      return const Padding(
        padding: EdgeInsets.symmetric(vertical: AppAppearance.spacing8),
        child: Center(
          child: CircularProgressIndicator(
            strokeWidth: AppAppearance.layoutSize2,
          ),
        ),
      );
    }
    if (suggestions.isEmpty) return const SizedBox.shrink();
    return Card(
      margin: const EdgeInsets.only(top: AppAppearance.spacing4),
      child: Column(
        children: [
          for (final (index, suggestion) in suggestions.indexed)
            ListTile(
              key: Key('delivery-address-suggestion-$index'),
              minTileHeight: 52,
              leading: const Icon(Icons.location_on_outlined),
              title: Text(
                suggestion.mainText ?? suggestion.description,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
              ),
              subtitle: suggestion.secondaryText == null
                  ? null
                  : Text(
                      suggestion.secondaryText!,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                    ),
              onTap: _sending
                  ? null
                  : () => unawaited(_selectDeliveryAddress(suggestion)),
            ),
        ],
      ),
    );
  }

  Widget _cartLine(
    BuildContext context,
    StoreCart cart,
    int index,
    StoreCartLine line,
  ) {
    final cartBloc = context.read<StoreCartBloc?>();
    final lineTotal = line.unitPriceCents == null
        ? null
        : line.unitPriceCents! * line.quantity;
    return Card(
      color: FreshBuyerStorefrontTheme.card,
      elevation: AppAppearance.layoutSize0,
      shadowColor: AppAppearance.paletteTransparent,
      surfaceTintColor: AppAppearance.paletteTransparent,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(AppAppearance.radiusMedium),
        side: const BorderSide(
          color: FreshBuyerStorefrontTheme.border,
          width: AppAppearance.layoutSize0_8,
        ),
      ),
      margin: const EdgeInsets.only(bottom: AppAppearance.spacing8),
      child: Padding(
        padding: const EdgeInsets.all(AppAppearance.spacing16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                ClipRRect(
                  borderRadius: BorderRadius.circular(
                    AppAppearance.radiusMedium,
                  ),
                  child: SizedBox(
                    width: AppAppearance.layoutSize76,
                    height: AppAppearance.layoutSize76,
                    child: StorefrontProductImage(
                      productName: line.product.name,
                      category: line.product.category,
                      imageUrl: line.product.image,
                    ),
                  ),
                ),
                const SizedBox(width: AppAppearance.layoutSize12),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        line.product.name,
                        maxLines: 2,
                        overflow: TextOverflow.ellipsis,
                        style: const TextStyle(
                          fontWeight: AppAppearance.fontWeightBold,
                        ),
                      ),
                      if (line.selectedOptions.isNotEmpty) ...[
                        const SizedBox(height: AppAppearance.layoutSize4),
                        Text(
                          line.selectedOptions
                              .map((option) => option.name)
                              .join(', '),
                          style: const TextStyle(
                            color: _StorefrontColors.muted,
                          ),
                        ),
                      ],
                      if (line.note.isNotEmpty) ...[
                        const SizedBox(height: AppAppearance.layoutSize4),
                        Text(
                          'Observação: ${line.note}',
                          style: const TextStyle(
                            color: _StorefrontColors.muted,
                          ),
                        ),
                      ],
                    ],
                  ),
                ),
                const SizedBox(width: AppAppearance.spacing8),
                AppQuantityStepper(
                  key: ValueKey(
                    'cart-line-quantity-${line.product.productKey}',
                  ),
                  value: line.quantity,
                  onDecrement: () => cartBloc == null
                      ? cart.updateQuantity(index, line.quantity - 1)
                      : cartBloc.add(
                          ChangeStoreCartQuantity(
                            index: index,
                            quantity: line.quantity - 1,
                          ),
                        ),
                  onIncrement: line.quantity < 99
                      ? () => cartBloc == null
                            ? cart.updateQuantity(index, line.quantity + 1)
                            : cartBloc.add(
                                ChangeStoreCartQuantity(
                                  index: index,
                                  quantity: line.quantity + 1,
                                ),
                              )
                      : null,
                ),
              ],
            ),
            const SizedBox(height: AppAppearance.layoutSize10),
            Row(
              mainAxisAlignment: MainAxisAlignment.end,
              children: [
                Text(
                  lineTotal == null
                      ? 'Preço a confirmar'
                      : formatStorePrice(lineTotal),
                  style: const TextStyle(
                    fontWeight: AppAppearance.fontWeightExtraBold,
                  ),
                ),
              ],
            ),
          ],
        ),
      ),
    );
  }

  Widget _summary(StoreCart cart, bool createsCloudflareOrder) {
    final subtotal = cart.subtotalCents;
    final fee = _delivery ? _deliveryQuote?.deliveryFeeCents : 0;
    final total = _orderTotalCents(cart);
    return Container(
      padding: const EdgeInsets.all(AppAppearance.spacing18),
      decoration: BoxDecoration(
        color: FreshBuyerStorefrontTheme.card,
        borderRadius: BorderRadius.circular(AppAppearance.radiusMedium),
        border: Border.all(
          color: FreshBuyerStorefrontTheme.border,
          width: AppAppearance.layoutSize0_8,
        ),
      ),
      child: Column(
        children: [
          Row(
            children: [
              const Expanded(child: Text('Subtotal dos itens')),
              Text(
                subtotal == null ? 'A confirmar' : formatStorePrice(subtotal),
                style: const TextStyle(
                  fontWeight: AppAppearance.fontWeightBold,
                ),
              ),
            ],
          ),
          if (_delivery) ...[
            Padding(
              padding: const EdgeInsets.only(top: AppAppearance.spacing8),
              child: Row(
                children: [
                  Expanded(child: Text('Taxa de entrega')),
                  Text(
                    fee == null
                        ? (createsCloudflareOrder
                              ? _quotingDelivery
                                    ? 'Calculando...'
                                    : 'Aguardando endereço'
                              : 'A confirmar')
                        : formatStorePrice(fee),
                  ),
                ],
              ),
            ),
            if (_deliveryQuote?.deliveryDistanceMeters != null)
              Padding(
                padding: const EdgeInsets.only(top: AppAppearance.spacing4),
                child: Row(
                  children: [
                    const Expanded(child: Text('Distância estimada')),
                    Text(
                      '${(_deliveryQuote!.deliveryDistanceMeters! / 1000).toStringAsFixed(1)} km',
                    ),
                  ],
                ),
              ),
          ],
          const Divider(height: AppAppearance.layoutSize24),
          Row(
            children: [
              const Expanded(
                child: Text(
                  'Total',
                  style: TextStyle(
                    fontWeight: AppAppearance.fontWeightExtraBold,
                  ),
                ),
              ),
              Text(
                total == null ? 'A calcular' : formatStorePrice(total),
                style: const TextStyle(
                  fontWeight: AppAppearance.fontWeightExtraBold,
                ),
              ),
            ],
          ),
        ],
      ),
    );
  }

  int? _orderTotalCents(StoreCart cart) {
    final subtotal = cart.subtotalCents;
    final fee = _delivery ? _deliveryQuote?.deliveryFeeCents : 0;
    return subtotal == null || fee == null ? null : subtotal + fee;
  }

  Future<void> _calculateDelivery({required String address}) async {
    final normalizedAddress = address.trim();
    final storeSlug = _activeStoreSlug;
    final location = _deliveryLocation;
    if (storeSlug == null || !_delivery || normalizedAddress.isEmpty) {
      return;
    }
    final sequence = ++_deliveryQuoteRequestSequence;
    setState(() {
      _quotingDelivery = true;
      _deliveryQuote = null;
      _deliveryQuoteError = null;
    });
    if (location == null) {
      setState(() {
        _quotingDelivery = false;
        _deliveryQuoteError =
            'Defina o ponto de entrega pelo GPS ou no mapa para calcular a taxa.';
      });
      return;
    }
    try {
      final quote = await _storeService.createDeliveryQuote(
        slug: storeSlug,
        deliveryAddress: normalizedAddress,
        latitude: location.latitude,
        longitude: location.longitude,
      );
      if (!mounted ||
          sequence != _deliveryQuoteRequestSequence ||
          !_delivery ||
          _addressController.text.trim() != normalizedAddress) {
        return;
      }
      setState(() => _deliveryQuote = quote);
    } catch (error) {
      if (!mounted ||
          sequence != _deliveryQuoteRequestSequence ||
          !_delivery ||
          _addressController.text.trim() != normalizedAddress) {
        return;
      }
      setState(() {
        _deliveryQuoteError = 'Não foi possível calcular a taxa: $error';
      });
    } finally {
      if (mounted && sequence == _deliveryQuoteRequestSequence) {
        setState(() => _quotingDelivery = false);
      }
    }
  }

  Future<void> _sendOrder() async {
    final cart = context.read<StoreCart>();
    if (cart.itemCount < 1) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Adicione ao menos um item à sacola.')),
      );
      return;
    }
    final orderBlockedMessage = _storeOrderBlockedMessage;
    if (orderBlockedMessage != null) {
      ScaffoldMessenger.of(
        context,
      ).showSnackBar(SnackBar(content: Text(orderBlockedMessage)));
      return;
    }
    final storeSlug = widget.storeSlug ?? cart.storeSlug;
    if (storeSlug != null &&
        (_storeAvailabilityLoading ||
            !(_delivery ? _deliveryEnabled : _pickupEnabled))) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text('Esta forma de recebimento não está disponível.'),
        ),
      );
      return;
    }
    final auth = context.read<AuthProvider?>();
    final hasClientSession =
        auth?.user?.role == 'CLIENT' ||
        (auth == null && _tokenProvider()?.isNotEmpty == true);
    final isGuestDiningOrder =
        cart.diningOrderChannel == 'QR' && !hasClientSession;
    if (storeSlug != null && !hasClientSession && !isGuestDiningOrder) {
      if (auth != null) {
        context.go(
          Uri(
            path: '/login',
            queryParameters: const {'returnTo': '/cart'},
          ).toString(),
        );
      }
      return;
    }
    if (_delivery && _addressController.text.trim().isEmpty) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Informe o endereço para entrega.')),
      );
      return;
    }
    if (!_validateDeliveryDetails()) return;
    if (storeSlug != null) {
      if (_delivery && _deliveryQuote == null) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(
            content: Text(
              'Aguarde a localização para calcular a taxa de entrega.',
            ),
          ),
        );
        return;
      }
      if (_delivery) {
        setState(() => _sending = true);
        await _saveClientDeliveryAddress();
        if (!mounted) return;
      }
      await _createCloudflareOrder(cart, storeSlug);
      return;
    }

    if (_delivery) {
      setState(() => _sending = true);
      await _saveClientDeliveryAddress();
      if (!mounted) return;
      setState(() => _sending = false);
    }
    final message = buildStoreOrderMessage(
      cart: cart,
      delivery: _delivery,
      address: _addressController.text,
      note: _noteController.text,
      deliveryType: _delivery && _livesInBuilding == true
          ? 'Apartamento'
          : 'Casa',
      deliveryComplement: _delivery && _livesInBuilding == true
          ? _complementController.text
          : '',
    );
    final uri = buildWhatsAppOrderUri(phone: cart.storePhone, message: message);
    if (uri == null) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('O WhatsApp da loja não é válido.')),
      );
      return;
    }

    setState(() => _sending = true);
    try {
      final launched =
          await (widget.launchWhatsApp ??
              (uri) =>
                  launchUrl(uri, mode: LaunchMode.externalApplication))(uri);
      if (!mounted) return;
      if (!launched) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(
            content: Text('Não foi possível abrir o WhatsApp neste aparelho.'),
          ),
        );
      }
    } on PlatformException {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text('O aparelho não conseguiu abrir o WhatsApp.'),
        ),
      );
    } finally {
      if (mounted) setState(() => _sending = false);
    }
  }

  Future<void> _loadPaymentOptions(String storeSlug) async {
    try {
      final options = await _storeService.getStorePaymentOptions(storeSlug);
      if (mounted) {
        setState(() {
          _pixAvailable = options.pixAvailable;
          _pointAvailable = options.pointAvailable;
          if (!_pointAvailable && _paymentMethod == 'CARD_ON_DELIVERY') {
            _paymentMethod = 'CASH_ON_DELIVERY';
          }
        });
      }
    } catch (error) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text('Não foi possível consultar pagamentos: $error'),
        ),
      );
    }
  }

  Future<void> _createCloudflareOrder(StoreCart cart, String storeSlug) async {
    final isGuestDiningOrder =
        cart.diningOrderChannel == 'QR' && !_hasClientSession;
    final guestEmail = _guestPixEmailController.text.trim();
    if (isGuestDiningOrder &&
        _paymentMethod == 'PIX' &&
        (guestEmail.length > 254 ||
            !RegExp(r'^[^\s@]+@[^\s@]+\.[^\s@]+$').hasMatch(guestEmail))) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text(
            'Informe um e-mail válido para receber o comprovante Pix.',
          ),
        ),
      );
      return;
    }
    setState(() => _sending = true);
    try {
      final receipt = await _storeService.createOrder(
        slug: storeSlug,
        idempotencyKey: _orderIdempotencyKey,
        paymentMethod: _paymentMethod,
        orderChannel: cart.diningOrderChannel,
        tablePublicId: cart.diningTablePublicId,
        deliveryMethod: _delivery ? 'DELIVERY' : 'PICKUP',
        deliveryQuoteId: _delivery ? _deliveryQuote!.id : null,
        deliveryAddress: _delivery ? _addressController.text.trim() : null,
        notes: _orderNotes.join('\n'),
        items: [
          for (final line in cart.lines)
            StoreOrderLineInput(
              productId: line.product.productKey,
              quantity: line.quantity,
              optionIds: line.selectedOptions
                  .map((option) => option.id)
                  .toList(growable: false),
              notes: line.note,
            ),
        ],
      );
      final finalReceipt = _paymentMethod == 'PIX'
          ? await _storeService.createPixPayment(
              slug: storeSlug,
              orderId: receipt.id,
              guestAccessToken: receipt.guestAccessToken,
              guestEmail: isGuestDiningOrder ? guestEmail : null,
            )
          : receipt;
      final storeName = cart.storeName;
      cart.clear();
      if (!mounted) return;
      if (receipt.guestAccessToken != null) {
        context.go(
          '/client/dining-order-confirmation',
          extra: {
            'receipt': finalReceipt,
            'storeName': storeName,
            'storeSlug': storeSlug,
            'guestAccessToken': receipt.guestAccessToken,
          },
        );
      } else {
        context.go('/client/store-orders', extra: finalReceipt.id);
      }
    } catch (error) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text('Não foi possível registrar o pedido: $error')),
      );
    } finally {
      if (mounted) setState(() => _sending = false);
    }
  }
}

class StoreOrderConfirmationPage extends StatefulWidget {
  const StoreOrderConfirmationPage({
    super.key,
    required this.storeName,
    required this.receipt,
    this.storeSlug,
    this.guestAccessToken,
    this.tokenProvider,
    this.storeService,
  });

  final String storeName;
  final StoreOrderReceipt receipt;
  final String? storeSlug;
  final String? guestAccessToken;
  final TokenProvider? tokenProvider;
  final StoreService? storeService;

  @override
  State<StoreOrderConfirmationPage> createState() =>
      _StoreOrderConfirmationPageState();
}

class _StoreOrderConfirmationPageState extends State<StoreOrderConfirmationPage>
    with WidgetsBindingObserver {
  late StoreOrderReceipt _receipt;
  late final StoreService _storeService;
  late final bool _ownsStoreService;
  Timer? _orderPoll;
  bool _refreshingOrder = false;
  int _orderPollCount = 0;
  String? _deliveryPin;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    _receipt = widget.receipt;
    _ownsStoreService = widget.storeService == null;
    _storeService =
        widget.storeService ??
        StoreService(tokenProvider: widget.tokenProvider);
    if (widget.storeSlug != null &&
        !const ['COMPLETED', 'CANCELLED'].contains(_receipt.status) &&
        !const [
          'FAILED',
          'REFUNDED',
          'DISPUTED',
        ].contains(_receipt.paymentStatus)) {
      _orderPoll = Timer.periodic(const Duration(seconds: 30), (_) {
        PerfMonitor.countEvent('timer.store.order_status_tick');
        _refreshOrderStatus();
      });
    }
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    _orderPoll?.cancel();
    if (_ownsStoreService) _storeService.dispose();
    super.dispose();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed) {
      unawaited(_refreshOrderStatus());
      if (_orderPoll == null &&
          mounted &&
          widget.storeSlug != null &&
          !const ['COMPLETED', 'CANCELLED'].contains(_receipt.status) &&
          !const [
            'FAILED',
            'REFUNDED',
            'DISPUTED',
          ].contains(_receipt.paymentStatus)) {
        _orderPoll = Timer.periodic(const Duration(seconds: 30), (_) {
          PerfMonitor.countEvent('timer.store.order_status_tick');
          _refreshOrderStatus();
        });
      }
    } else if (state == AppLifecycleState.paused ||
        state == AppLifecycleState.inactive) {
      _orderPoll?.cancel();
      _orderPoll = null;
    }
  }

  Future<void> _refreshOrderStatus() async {
    if (_refreshingOrder ||
        widget.storeSlug == null ||
        _orderPollCount >= 360) {
      _orderPoll?.cancel();
      return;
    }
    _refreshingOrder = true;
    _orderPollCount += 1;
    try {
      final latest = await _storeService.getOrderPayment(
        slug: widget.storeSlug!,
        orderId: _receipt.id,
        guestAccessToken: widget.guestAccessToken,
      );
      if (!mounted) return;
      setState(() => _receipt = latest);
      if (latest.status == 'OUT_FOR_DELIVERY' && _deliveryPin == null) {
        try {
          final pin = await _storeService.getCustomerDeliveryPin(latest.id);
          if (mounted) setState(() => _deliveryPin = pin);
        } catch (error) {
          debugPrint('Não foi possível carregar o PIN de entrega: $error');
        }
      }
      if (const ['COMPLETED', 'CANCELLED'].contains(_receipt.status) ||
          const [
            'FAILED',
            'REFUNDED',
            'DISPUTED',
          ].contains(_receipt.paymentStatus)) {
        _orderPoll?.cancel();
      }
    } catch (error) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text('Não foi possível atualizar o pedido: $error')),
      );
      _orderPoll?.cancel();
    } finally {
      _refreshingOrder = false;
    }
  }

  Future<void> _copyPixCode() async {
    final code = _receipt.pixQrCode;
    if (code == null) return;
    await Clipboard.setData(ClipboardData(text: code));
    if (!mounted) return;
    ScaffoldMessenger.of(
      context,
    ).showSnackBar(const SnackBar(content: Text('Código Pix copiado.')));
  }

  String get _orderStatusMessage => switch (_receipt.status) {
    'ACCEPTED' => 'Pedido aceito pela loja.',
    'PREPARING' => 'A loja está preparando seu pedido.',
    'READY_FOR_PICKUP' => 'Pedido pronto para retirada.',
    'OUT_FOR_DELIVERY' => 'Pedido saiu para entrega.',
    'COMPLETED' => 'Pedido concluído.',
    'CANCELLED' => 'Pedido cancelado pela loja.',
    _ => 'Aguardando confirmação da loja.',
  };

  String get _paymentStatusMessage {
    if (_receipt.paymentStatus == 'PAID') return 'Pagamento confirmado.';
    if (_receipt.paymentMethod == 'PIX') {
      return _receipt.paymentStatus == 'PENDING'
          ? 'Aguardando confirmação do pagamento Pix.'
          : 'O pagamento Pix não foi concluído. Consulte a loja para continuar.';
    }
    if (_receipt.paymentMethod == 'CARD_ON_DELIVERY') {
      return _receipt.paymentStatus == 'PENDING'
          ? 'Aguardando confirmação na maquininha Point da loja.'
          : 'O cartão será cobrado na maquininha Point durante a entrega.';
    }
    return _receipt.paymentStatus == 'UNPAID'
        ? 'O pagamento será feito no momento combinado.'
        : 'Pagamento: ${_receipt.paymentStatus.toLowerCase()}.';
  }

  @override
  Widget build(BuildContext context) => FreshBuyerStorefrontTheme.wrap(
    context,
    Scaffold(
      appBar: AppBar(title: const Text('Pedido registrado')),
      body: ListView(
        padding: EdgeInsets.fromLTRB(
          AppAppearance.pageGutter(context),
          AppAppearance.spacing24,
          AppAppearance.pageGutter(context),
          AppAppearance.spacing24,
        ),
        children: [
          const SizedBox(height: AppAppearance.layoutSize36),
          Center(
            child: Container(
              width: AppAppearance.layoutSize96,
              height: AppAppearance.layoutSize96,
              decoration: BoxDecoration(
                color: FreshBuyerStorefrontTheme.card,
                borderRadius: BorderRadius.circular(
                  AppAppearance.radiusExtraLarge,
                ),
                border: Border.all(
                  color: FreshBuyerStorefrontTheme.border,
                  width: AppAppearance.layoutSize0_8,
                ),
              ),
              alignment: Alignment.center,
              child: const Icon(
                Icons.check_rounded,
                size: AppAppearance.layoutSize54,
                color: FreshBuyerStorefrontTheme.ink,
              ),
            ),
          ),
          const SizedBox(height: AppAppearance.spacing24),
          Text(
            'Pedido enviado para ${widget.storeName}',
            textAlign: TextAlign.center,
            style: const TextStyle(
              fontSize: AppAppearance.fontSizeTitleLarge,
              fontWeight: AppAppearance.fontWeightExtraBold,
            ),
          ),
          const SizedBox(height: AppAppearance.spacing8),
          Text(
            _orderStatusMessage,
            textAlign: TextAlign.center,
            style: const TextStyle(
              color: FreshBuyerStorefrontTheme.muted,
              height: AppAppearance.layoutSize1_4,
            ),
          ),
          const SizedBox(height: AppAppearance.spacing4),
          Text(
            _paymentStatusMessage,
            textAlign: TextAlign.center,
            style: const TextStyle(
              color: FreshBuyerStorefrontTheme.muted,
              height: AppAppearance.layoutSize1_4,
            ),
          ),
          if (_deliveryPin != null) ...[
            const SizedBox(height: AppAppearance.spacing16),
            Container(
              padding: const EdgeInsets.all(AppAppearance.spacing18),
              decoration: BoxDecoration(
                color: FreshBuyerStorefrontTheme.card,
                borderRadius: BorderRadius.circular(AppAppearance.radiusXLarge),
                border: Border.all(color: FreshBuyerStorefrontTheme.border),
              ),
              child: Column(
                children: [
                  const Text(
                    'Informe este PIN ao entregador',
                    textAlign: TextAlign.center,
                  ),
                  const SizedBox(height: AppAppearance.layoutSize8),
                  Text(
                    _deliveryPin!,
                    style: const TextStyle(
                      fontSize: AppAppearance.fontSizeDisplayExtraLarge,
                      fontWeight: AppAppearance.fontWeightExtraBold,
                      letterSpacing: AppAppearance.letterSpacing6,
                    ),
                  ),
                ],
              ),
            ),
          ],
          if (_receipt.paymentMethod == 'PIX' &&
              _receipt.paymentStatus == 'PENDING' &&
              _receipt.pixQrCode != null) ...[
            const SizedBox(height: AppAppearance.spacing24),
            Container(
              padding: const EdgeInsets.all(AppAppearance.spacing18),
              decoration: BoxDecoration(
                color: FreshBuyerStorefrontTheme.card,
                borderRadius: BorderRadius.circular(AppAppearance.radiusDialog),
                border: Border.all(
                  color: FreshBuyerStorefrontTheme.border,
                  width: AppAppearance.layoutSize0_8,
                ),
              ),
              child: Column(
                children: [
                  if (_receipt.pixQrCodeBase64 != null)
                    Image.memory(
                      base64Decode(_receipt.pixQrCodeBase64!),
                      width: AppAppearance.layoutSize220,
                      height: AppAppearance.layoutSize220,
                      errorBuilder: (_, _, _) => const Icon(
                        Icons.qr_code_2,
                        size: AppAppearance.layoutSize180,
                      ),
                    ),
                  const SizedBox(height: AppAppearance.spacing8),
                  const Text(
                    'Escaneie o QR Code ou copie o código Pix',
                    textAlign: TextAlign.center,
                  ),
                  const SizedBox(height: AppAppearance.spacing8),
                  OutlinedButton.icon(
                    onPressed: _copyPixCode,
                    icon: const Icon(Icons.copy),
                    label: const Text('Copiar código Pix'),
                  ),
                ],
              ),
            ),
          ],
          const SizedBox(height: AppAppearance.spacing24),
          Container(
            padding: const EdgeInsets.all(AppAppearance.spacing18),
            decoration: BoxDecoration(
              color: FreshBuyerStorefrontTheme.card,
              borderRadius: BorderRadius.circular(AppAppearance.radiusDialog),
              border: Border.all(
                color: FreshBuyerStorefrontTheme.border,
                width: AppAppearance.layoutSize0_8,
              ),
            ),
            child: Column(
              children: [
                Text('Pedido: ${_receipt.id}'),
                const SizedBox(height: AppAppearance.spacing8),
                Text(
                  'Subtotal dos itens: ${formatStorePrice(_receipt.totalCents - _receipt.deliveryFeeCents)}',
                  style: const TextStyle(
                    fontWeight: AppAppearance.fontWeightExtraBold,
                  ),
                ),
                if (_receipt.deliveryFeeCents > 0) ...[
                  const SizedBox(height: AppAppearance.spacing8),
                  Text(
                    'Taxa de entrega: ${formatStorePrice(_receipt.deliveryFeeCents)}',
                  ),
                ],
                const SizedBox(height: AppAppearance.spacing8),
                Text(
                  'Total: ${formatStorePrice(_receipt.totalCents)}',
                  style: const TextStyle(
                    fontWeight: AppAppearance.fontWeightExtraBold,
                  ),
                ),
              ],
            ),
          ),
          const SizedBox(height: AppAppearance.spacing24),
          FilledButton(
            onPressed: widget.guestAccessToken == null
                ? () => Navigator.of(context).pop()
                : () => context.go('/client/home'),
            child: const Text('Voltar à loja'),
          ),
        ],
      ),
    ),
  );
}
