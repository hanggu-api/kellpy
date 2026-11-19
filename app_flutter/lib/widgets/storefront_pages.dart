import 'dart:async';
import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:go_router/go_router.dart';
import 'package:latlong2/latlong.dart';
import 'package:provider/provider.dart';
import 'package:url_launcher/url_launcher.dart';
import 'package:uuid/uuid.dart';

import '../models/store.dart';
import '../providers/auth_provider.dart';
import '../providers/location_provider.dart';
import '../services/store_cart.dart';
import '../services/maps_service.dart';
import '../services/store_service.dart';
import '../theme/app_appearance.dart';
import 'place_group_config.dart';
import 'fresh_buyer_storefront_widgets.dart';
import 'delivery_location_picker.dart';
import 'ride_payment_method_selector.dart';
import 'app_ui/app_button.dart';
import 'app_ui/app_quantity_stepper.dart';
import 'remote_asset_image.dart';

class _StorefrontColors {
  static const ink = FreshBuyerStorefrontTheme.ink;
  static const muted = FreshBuyerStorefrontTheme.muted;
  static const background = FreshBuyerStorefrontTheme.surface;
}

class StoreProductPage extends StatefulWidget {
  final PlaceCatalogItem product;
  final String storeKey;
  final String? storeSlug;
  final String storeName;
  final String? storePhone;
  final String storeType;
  final bool deliveryEnabled;
  final bool readOnly;

  const StoreProductPage({
    super.key,
    required this.product,
    required this.storeKey,
    this.storeSlug,
    required this.storeName,
    required this.storePhone,
    this.storeType = 'retail',
    this.deliveryEnabled = true,
    this.readOnly = false,
  });

  @override
  State<StoreProductPage> createState() => _StoreProductPageState();
}

class _StoreProductPageState extends State<StoreProductPage> {
  final Map<String, Set<String>> _selectedOptions = {};
  final _noteController = TextEditingController();
  int _quantity = 1;

  @override
  void dispose() {
    _noteController.dispose();
    super.dispose();
  }

  bool get _isFoodStore {
    final normalizedType = widget.storeType.trim().toLowerCase();
    return normalizedType.contains('food') ||
        normalizedType.contains('restaurant') ||
        normalizedType.contains('restaurante');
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

  int? get _unitPriceCents {
    final base =
        widget.product.priceCents ?? parseStorePriceCents(widget.product.price);
    if (base == null) return null;
    return _options.fold<int>(base, (sum, option) => sum + option.priceCents);
  }

  @override
  Widget build(BuildContext context) {
    final product = widget.product;
    final unitPrice = _unitPriceCents;
    final total = unitPrice == null ? null : unitPrice * _quantity;
    return FreshBuyerStorefrontTheme.wrap(
      context,
      Scaffold(
        backgroundColor: _StorefrontColors.background,
        body: CustomScrollView(
          slivers: [
            SliverAppBar(
              pinned: true,
              expandedHeight: 340,
              title: const Text('Detalhes do produto'),
              flexibleSpace: FlexibleSpaceBar(
                background: Stack(
                  fit: StackFit.expand,
                  children: [
                    StorefrontProductImage(
                      productName: product.name,
                      category: product.category,
                      imageUrl: product.image,
                    ),
                    const DecoratedBox(
                      decoration: BoxDecoration(
                        gradient: LinearGradient(
                          begin: Alignment.topCenter,
                          end: Alignment.center,
                          colors: [
                            AppAppearance.colorBFFFFFFF,
                            AppAppearance.color00FFFFFF,
                          ],
                        ),
                      ),
                    ),
                  ],
                ),
              ),
            ),
            SliverPadding(
              padding: EdgeInsets.fromLTRB(
                AppAppearance.pageGutter(context),
                AppAppearance.spacing22,
                AppAppearance.pageGutter(context),
                AppAppearance.spacing30,
              ),
              sliver: SliverList(
                delegate: SliverChildListDelegate([
                  if (product.category.trim().isNotEmpty)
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
                    style: const TextStyle(
                      fontSize: AppAppearance.fontSizeDisplayLargeHeading,
                      fontWeight: AppAppearance.fontWeightExtraBold,
                      color: _StorefrontColors.ink,
                    ),
                  ),
                  if (product.description.isNotEmpty) ...[
                    const SizedBox(height: AppAppearance.layoutSize12),
                    Text(
                      product.description,
                      style: const TextStyle(
                        fontSize: AppAppearance.fontSizeBodyLarge,
                        height: AppAppearance.layoutSize1_5,
                        color: _StorefrontColors.muted,
                      ),
                    ),
                  ],
                  const SizedBox(height: AppAppearance.layoutSize16),
                  Row(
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
                          padding: const EdgeInsets.only(
                            bottom: AppAppearance.spacing3,
                          ),
                          child: Text(
                            product.priceOriginal!,
                            style: const TextStyle(
                              color: _StorefrontColors.muted,
                              fontSize: AppAppearance.fontSizeBody,
                              decoration:
                                  AppAppearance.textDecorationLineThrough,
                            ),
                          ),
                        ),
                      ],
                    ],
                  ),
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
                child: Row(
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
                            key: const ValueKey('product-quantity-control'),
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
                    Expanded(
                      child: SizedBox(
                        key: const ValueKey('add-to-cart-action'),
                        height: AppAppearance.layoutSize58,
                        child: ElevatedButton(
                          key: const ValueKey('add-to-cart-button'),
                          onPressed: _hasValidSelections ? _addToCart : null,
                          style: AppAppearance.elevatedButtonStyle(
                            backgroundColor:
                                FreshBuyerStorefrontTheme.storeTypeColor(
                                  widget.storeType,
                                ),
                            foregroundColor: AppAppearance.paletteWhite,
                            padding: const EdgeInsets.symmetric(
                              horizontal: AppAppearance.spacing8,
                              vertical: AppAppearance.spacing4,
                            ),
                          ),
                          child: Text(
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
                      ),
                    ),
                  ],
                ),
              ),
      ),
    );
  }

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
      final replace = await showDialog<bool>(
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
          tokenProvider: tokenProvider,
          returnToStoreWhenEmpty: true,
        ),
      ),
    );
  }
}

class StoreCartBar extends StatelessWidget {
  final String storeKey;
  final String? storeSlug;
  final bool deliveryEnabled;
  final TokenProvider? tokenProvider;
  final bool compactFooter;

  const StoreCartBar({
    super.key,
    required this.storeKey,
    this.storeSlug,
    this.deliveryEnabled = true,
    this.tokenProvider,
    this.compactFooter = false,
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
      );
    }

    return Semantics(
      button: true,
      label: 'Ver sacola com $itemLabel, $totalLabel',
      child: SizedBox(
        height: AppAppearance.layoutSize58,
        child: FilledButton(
          style: AppAppearance.filledButtonStyle(
            backgroundColor: FreshBuyerStorefrontTheme.profileTabSelected,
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
    this.tokenProvider,
  });

  final StoreCart cart;
  final String? storeSlug;
  final bool deliveryEnabled;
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

class StoreCartPage extends StatefulWidget {
  final Future<bool> Function(Uri uri)? launchWhatsApp;
  final String? storeSlug;
  final bool deliveryEnabled;
  final bool returnToStoreWhenEmpty;
  final TokenProvider? tokenProvider;
  final StoreService? storeService;
  final MapsService? mapsService;
  final LocationProvider? locationProvider;

  const StoreCartPage({
    super.key,
    this.launchWhatsApp,
    this.storeSlug,
    this.deliveryEnabled = true,
    this.returnToStoreWhenEmpty = false,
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
  final String _orderIdempotencyKey = const Uuid().v4();
  late final LocationProvider _locationProvider;
  late final StoreService _storeService;
  late final MapsService _mapsService;
  late final TokenProvider _tokenProvider;
  late final String? _originStoreSlug;
  bool _delivery = true;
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
    _originStoreSlug = (widget.storeSlug ?? context.read<StoreCart>().storeSlug)
        ?.trim();
    final auth = context.read<AuthProvider?>();
    _tokenProvider =
        widget.tokenProvider ??
        widget.storeService?.tokenProvider ??
        () => auth?.token;
    _delivery = _activeStoreSlug == null || widget.deliveryEnabled;
    _paymentMethod = _delivery ? 'CASH_ON_DELIVERY' : 'CASH_AT_PICKUP';
    _storeService =
        widget.storeService ?? StoreService(tokenProvider: _tokenProvider);
    _locationProvider = widget.locationProvider ?? LocationProvider();
    _mapsService =
        widget.mapsService ?? MapsService(tokenProvider: _tokenProvider);
    _addressFocusNode.addListener(_onDeliveryAddressFocusChanged);
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted && _delivery) {
        unawaited(_restoreSavedDeliveryAddress());
      }
    });
    final storeSlug = _activeStoreSlug;
    if (storeSlug != null &&
        (auth?.user?.role == 'CLIENT' ||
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
    if (widget.locationProvider == null) _locationProvider.dispose();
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
      final position = await _locationProvider.getCurrentPosition();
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

  List<RidePaymentMethodOption> _orderPaymentMethods() => [
    if (_pixAvailable)
      const RidePaymentMethodOption(
        key: 'PIX',
        label: 'Pix pelo Mercado Pago',
        subtitle: 'Pagamento online pelo Mercado Pago',
        icon: Icons.pix_rounded,
        color: AppAppearance.ridePaymentGreen,
      ),
    if (_delivery) ...[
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
    ] else ...[
      const RidePaymentMethodOption(
        key: 'CASH_AT_PICKUP',
        label: 'Dinheiro',
        subtitle: 'Pague ao retirar na loja',
        icon: Icons.payments_rounded,
        color: AppAppearance.ridePaymentGreen,
      ),
      const RidePaymentMethodOption(
        key: 'CARD_AT_PICKUP',
        label: 'Cartão',
        subtitle: 'Pague com cartão ao retirar na loja',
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
    final selection = await showDialog<DeliveryLocationSelection>(
      context: context,
      builder: (_) => DeliveryLocationPickerDialog(
        initialPosition: _deliveryLocation,
        initialAddress: _deliveryLocation == null
            ? null
            : _addressController.text,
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
        ? 'assets/icon/entrega-de-alimentos (1).webp'
        : 'assets/icon/caixa-de-entrega.webp';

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
        ? 'assets/icon/apartamento.webp'
        : 'assets/icon/casa-limpa.webp';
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
                width: AppAppearance.layoutSize42,
                height: AppAppearance.layoutSize42,
                fit: BoxFit.contain,
                excludeFromSemantics: true,
                fallbackToLocal: false,
              ),
              label: Text(
                title,
                textAlign: TextAlign.center,
                style: const TextStyle(
                  color: FreshBuyerStorefrontTheme.ink,
                  fontSize: AppAppearance.fontSizeBody,
                  fontWeight: AppAppearance.fontWeightExtraBold,
                ),
              ),
              trailing: selected
                  ? const Icon(
                      Icons.check_circle_rounded,
                      color: FreshBuyerStorefrontTheme.ink,
                    )
                  : null,
              gap: AppAppearance.spacing8,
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
    _restoreStoreHomeWhenCartIsEmpty(cart);
    final phone = normalizeWhatsAppNumber(cart.storePhone);
    final createsCloudflareOrder = _activeStoreSlug != null;
    final orderTotalCents = createsCloudflareOrder
        ? _orderTotalCents(cart)
        : null;
    final auth = context.watch<AuthProvider?>();
    final isClient =
        auth?.user?.role == 'CLIENT' ||
        (auth == null && _tokenProvider()?.isNotEmpty == true);
    return FreshBuyerStorefrontTheme.wrap(
      context,
      Scaffold(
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
              child: Image.asset(
                cart.isEmpty
                    ? 'assets/icon/remedio.webp'
                    : 'assets/icon/sacolas-de-compras.webp',
                key: const Key('store-cart-header-icon'),
                width: AppAppearance.layoutSize28,
                height: AppAppearance.layoutSize28,
                fit: BoxFit.contain,
                excludeFromSemantics: true,
              ),
            ),
            if (!cart.isEmpty)
              TextButton(onPressed: cart.clear, child: const Text('Esvaziar')),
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
                      if (cart.syncNotice != null) ...[
                        const SizedBox(height: AppAppearance.layoutSize12),
                        _cartSyncNotice(cart.syncNotice!),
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
                  if (cart.isSyncing) ...[
                    const LinearProgressIndicator(),
                    const SizedBox(height: AppAppearance.layoutSize8),
                    const Text('Salvando sua sacola...'),
                    const SizedBox(height: AppAppearance.layoutSize12),
                  ],
                  if (cart.syncNotice != null) ...[
                    _cartSyncNotice(cart.syncNotice!),
                    const SizedBox(height: AppAppearance.layoutSize12),
                  ],
                  if (cart.syncError != null) ...[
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
                            cart.syncError!,
                            style: const TextStyle(
                              color: AppAppearance.colorFF8A4B08,
                              fontWeight: AppAppearance.fontWeightSemiBold,
                            ),
                          ),
                          const SizedBox(height: AppAppearance.layoutSize8),
                          if (cart.hasSyncConflict)
                            Wrap(
                              spacing: 8,
                              runSpacing: 8,
                              children: [
                                OutlinedButton(
                                  onPressed: () =>
                                      unawaited(cart.useServerCart()),
                                  style: AppAppearance.outlinedButtonStyle(
                                    minimumSize: const Size(
                                      AppAppearance.layoutSize48,
                                      AppAppearance.layoutSize48,
                                    ),
                                  ),
                                  child: const Text('Usar outra versão'),
                                ),
                                FilledButton(
                                  onPressed: () => unawaited(
                                    cart.replaceServerCartWithDeviceCart(),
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
                              onPressed: () => unawaited(cart.retrySync()),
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
                  if (createsCloudflareOrder && !isClient) ...[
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
                  if (_deliveryMethodConfirmed)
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
                  else if (!createsCloudflareOrder || widget.deliveryEnabled)
                    Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        _receivingMethodOption(
                          delivery: true,
                          title: 'Entrega',
                          subtitle: 'No seu endereço',
                        ),
                        const SizedBox(width: AppAppearance.spacing10),
                        _receivingMethodOption(
                          delivery: false,
                          title: 'Retirada',
                          subtitle: 'Na loja',
                        ),
                      ],
                    )
                  else ...[
                    _receivingMethodOption(
                      delivery: false,
                      title: 'Retirada',
                      subtitle: 'Esta loja não faz entregas',
                    ),
                  ],
                  if (createsCloudflareOrder) ...[
                    const SizedBox(height: AppAppearance.layoutSize18),
                    IgnorePointer(
                      ignoring: _sending,
                      child: Opacity(
                        opacity: _sending ? 0.6 : 1,
                        child: RidePaymentMethodSelector(
                          key: const ValueKey('store-order-payment-selector'),
                          selectedMethod: _paymentMethod,
                          methods: _orderPaymentMethods(),
                          activeColor: AppAppearance.ink,
                          onChanged: (method) {
                            setState(() => _paymentMethod = method);
                          },
                        ),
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
                      backgroundColor: createsCloudflareOrder
                          ? FreshBuyerStorefrontTheme.profileTabSelected
                          : FreshBuyerStorefrontTheme.brand,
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
                                        ? 'Confirmar pedido'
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
                  onDecrement: () =>
                      cart.updateQuantity(index, line.quantity - 1),
                  onIncrement: line.quantity < 99
                      ? () => cart.updateQuantity(index, line.quantity + 1)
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
    if (storeSlug == null || !_delivery || normalizedAddress.isEmpty) {
      return;
    }
    final sequence = ++_deliveryQuoteRequestSequence;
    setState(() {
      _quotingDelivery = true;
      _deliveryQuote = null;
      _deliveryQuoteError = null;
    });
    try {
      final quote = await _storeService.createDeliveryQuote(
        slug: storeSlug,
        deliveryAddress: normalizedAddress,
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
    final storeSlug = widget.storeSlug ?? cart.storeSlug;
    final auth = context.read<AuthProvider?>();
    final hasClientSession =
        auth?.user?.role == 'CLIENT' ||
        (auth == null && _tokenProvider()?.isNotEmpty == true);
    if (storeSlug != null && !hasClientSession) {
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
    setState(() => _sending = true);
    try {
      final receipt = await _storeService.createOrder(
        slug: storeSlug,
        idempotencyKey: _orderIdempotencyKey,
        paymentMethod: _paymentMethod,
        deliveryMethod: _delivery ? 'DELIVERY' : 'PICKUP',
        deliveryQuoteId: _delivery ? _deliveryQuote!.id : null,
        deliveryAddress: _delivery ? _addressController.text.trim() : null,
        notes: _orderNotes.join('\n'),
        items: [
          for (final line in cart.lines)
            StoreOrderLineInput(
              productId: line.product.productKey,
              quantity: line.quantity,
              notes: [
                if (line.selectedOptions.isNotEmpty)
                  'Opções: ${line.selectedOptions.map((option) => option.name).join(', ')}',
                if (line.note.isNotEmpty) 'Observação: ${line.note}',
              ].join('\n'),
            ),
        ],
      );
      final finalReceipt = _paymentMethod == 'PIX'
          ? await _storeService.createPixPayment(
              slug: storeSlug,
              orderId: receipt.id,
            )
          : receipt;
      final storeName = cart.storeName;
      cart.clear();
      if (!mounted) return;
      await Navigator.of(context).pushReplacement(
        MaterialPageRoute<void>(
          builder: (_) => StoreOrderConfirmationPage(
            storeName: storeName,
            receipt: finalReceipt,
            storeSlug: storeSlug,
            tokenProvider: _tokenProvider,
            storeService: widget.storeService,
          ),
        ),
      );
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
    this.tokenProvider,
    this.storeService,
  });

  final String storeName;
  final StoreOrderReceipt receipt;
  final String? storeSlug;
  final TokenProvider? tokenProvider;
  final StoreService? storeService;

  @override
  State<StoreOrderConfirmationPage> createState() =>
      _StoreOrderConfirmationPageState();
}

class _StoreOrderConfirmationPageState
    extends State<StoreOrderConfirmationPage> {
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
      _orderPoll = Timer.periodic(
        const Duration(seconds: 10),
        (_) => _refreshOrderStatus(),
      );
    }
  }

  @override
  void dispose() {
    _orderPoll?.cancel();
    if (_ownsStoreService) _storeService.dispose();
    super.dispose();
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
            onPressed: () => Navigator.of(context).pop(),
            child: const Text('Voltar à loja'),
          ),
        ],
      ),
    ),
  );
}
