import 'package:flutter/foundation.dart' show listEquals;
import 'package:flutter/material.dart';
import 'package:url_launcher/url_launcher.dart';

import '../services/dish_illustration_service.dart';
import '../services/store_cart.dart';
import '../theme/app_appearance.dart';
import '../utils/app_logger.dart';
import 'app_ui/app_button.dart';
import 'app_ui/app_dialog.dart';
import 'optimized_network_image.dart';
import 'place_group_config.dart';
import 'remote_asset_image.dart';

class FreshBuyerCategoryOption {
  const FreshBuyerCategoryOption({
    required this.label,
    this.value,
    this.imageUrl,
    this.imageUrls = const [],
  });

  final String label;
  final String? value;
  final String? imageUrl;
  final List<String> imageUrls;
}

class FreshBuyerStoreIdentity extends StatelessWidget {
  const FreshBuyerStoreIdentity({
    super.key,
    required this.name,
    required this.subtitle,
    this.imageUrl,
    this.status,
    this.imageSize = 58,
  });

  final String name;
  final String subtitle;
  final String? imageUrl;
  final String? status;
  final double imageSize;

  @override
  Widget build(BuildContext context) {
    return Row(
      children: [
        ClipRRect(
          borderRadius: BorderRadius.circular(AppAppearance.radiusLarge),
          child: SizedBox(
            width: imageSize,
            height: imageSize,
            child: imageUrl == null || imageUrl!.isEmpty
                ? const ColoredBox(
                    color: FreshBuyerStorefrontTheme.canvas,
                    child: Icon(
                      Icons.storefront_outlined,
                      size: AppAppearance.layoutSize28,
                    ),
                  )
                : OptimizedNetworkImage.network(
                    imageUrl!,
                    fit: BoxFit.cover,
                    cacheWidth: (imageSize * 3).round(),
                    cacheHeight: (imageSize * 3).round(),
                    errorBuilder: (_, _, _) => const ColoredBox(
                      color: FreshBuyerStorefrontTheme.canvas,
                      child: Icon(
                        Icons.storefront_outlined,
                        size: AppAppearance.layoutSize28,
                      ),
                    ),
                  ),
          ),
        ),
        const SizedBox(width: AppAppearance.layoutSize14),
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                name,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: const TextStyle(
                  fontSize: AppAppearance.fontSizeHeading,
                  fontWeight: AppAppearance.fontWeightBold,
                ),
              ),
              const SizedBox(height: AppAppearance.layoutSize3),
              Text(
                subtitle,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: const TextStyle(
                  color: FreshBuyerStorefrontTheme.muted,
                  fontSize: AppAppearance.fontSizeBody,
                ),
              ),
            ],
          ),
        ),
        if (status != null && status!.isNotEmpty) ...[
          const SizedBox(width: AppAppearance.layoutSize8),
          Flexible(
            child: Container(
              padding: const EdgeInsets.symmetric(
                horizontal: AppAppearance.spacing10,
                vertical: AppAppearance.spacing7,
              ),
              decoration: BoxDecoration(
                color: _isOpenStatus
                    ? FreshBuyerStorefrontTheme.positiveSurface
                    : FreshBuyerStorefrontTheme.canvas,
                borderRadius: BorderRadius.circular(AppAppearance.radiusInput),
              ),
              child: Text(
                status!,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(
                  fontSize: AppAppearance.fontSizeCaption,
                  fontWeight: AppAppearance.fontWeightBold,
                  color: _isOpenStatus
                      ? FreshBuyerStorefrontTheme.positive
                      : FreshBuyerStorefrontTheme.ink,
                ),
              ),
            ),
          ),
        ],
      ],
    );
  }

  bool get _isOpenStatus {
    final normalized = status?.trim().toLowerCase() ?? '';
    return normalized.startsWith('abert') || normalized.startsWith('open');
  }
}

class FreshBuyerSearchField extends StatelessWidget {
  const FreshBuyerSearchField({
    super.key,
    required this.controller,
    required this.query,
    required this.hint,
    required this.onChanged,
    this.onTap,
    this.readOnly = false,
    this.leadingIcon = Icons.search_rounded,
  });

  final TextEditingController controller;
  final String query;
  final String hint;
  final ValueChanged<String> onChanged;
  final VoidCallback? onTap;
  final bool readOnly;
  final IconData leadingIcon;

  @override
  Widget build(BuildContext context) => TextField(
    controller: controller,
    readOnly: readOnly,
    onTap: onTap,
    onChanged: onChanged,
    textInputAction: TextInputAction.search,
    decoration: InputDecoration(
      hintText: hint,
      prefixIcon: Icon(leadingIcon),
      suffixIcon: query.isEmpty
          ? null
          : IconButton(
              tooltip: 'Limpar busca',
              onPressed: () {
                controller.clear();
                onChanged('');
              },
              icon: const Icon(Icons.close_rounded),
            ),
    ),
  );
}

class FreshBuyerSectionTitle extends StatelessWidget {
  const FreshBuyerSectionTitle(
    this.title, {
    super.key,
    this.trailing,
    this.onTapTrailing,
  });

  final String title;
  final String? trailing;
  final VoidCallback? onTapTrailing;

  @override
  Widget build(BuildContext context) => Row(
    children: [
      Expanded(
        child: Text(
          title,
          style: const TextStyle(
            fontSize: AppAppearance.fontSizeHeading,
            fontWeight: AppAppearance.fontWeightBold,
          ),
        ),
      ),
      if (trailing != null && onTapTrailing == null)
        Padding(
          padding: const EdgeInsets.symmetric(
            horizontal: AppAppearance.spacing8,
          ),
          child: Text(
            trailing!,
            style: const TextStyle(
              color: FreshBuyerStorefrontTheme.muted,
              fontSize: AppAppearance.fontSizeSmall,
              fontWeight: AppAppearance.fontWeightSemiBold,
            ),
          ),
        )
      else if (trailing != null)
        TextButton(
          onPressed: onTapTrailing,
          style: AppAppearance.textButtonStyle(
            foregroundColor: FreshBuyerStorefrontTheme.ink,
            minimumSize: const Size(
              AppAppearance.layoutSize48,
              AppAppearance.layoutSize44,
            ),
            padding: const EdgeInsets.symmetric(
              horizontal: AppAppearance.spacing8,
            ),
          ),
          child: Text(
            trailing!,
            style: const TextStyle(fontWeight: AppAppearance.fontWeightBold),
          ),
        ),
    ],
  );
}

class FreshBuyerCategoryCarousel extends StatelessWidget {
  const FreshBuyerCategoryCarousel({
    super.key,
    required this.categories,
    required this.selected,
    required this.onSelected,
    this.allLabel = 'Todas',
    this.allImageUrl,
    this.includeAll = true,
    this.useCircularImages = false,
    this.selectedColor,
  });

  final List<FreshBuyerCategoryOption> categories;
  final String? selected;
  final ValueChanged<String?> onSelected;
  final String allLabel;
  final String? allImageUrl;
  final bool includeAll;
  final bool useCircularImages;
  final Color? selectedColor;

  @override
  Widget build(BuildContext context) {
    if (categories.isEmpty) return const SizedBox.shrink();
    final itemCount = categories.length + (includeAll ? 1 : 0);
    return SizedBox(
      height: useCircularImages ? 92 : 76,
      child: ListView.separated(
        key: const ValueKey('fresh-buyer-category-carousel'),
        scrollDirection: Axis.horizontal,
        itemCount: itemCount,
        separatorBuilder: (_, _) =>
            const SizedBox(width: AppAppearance.layoutSize9),
        itemBuilder: (context, index) {
          final isAll = includeAll && index == 0;
          final category = isAll
              ? null
              : categories[index - (includeAll ? 1 : 0)];
          final value = category?.value;
          final label = category?.label ?? allLabel;
          final imageUrl = isAll ? allImageUrl : category?.imageUrl;
          final imageUrls = isAll
              ? const <String>[]
              : category?.imageUrls ?? const <String>[];
          final isSelected = selected == value;

          return Semantics(
            key: ValueKey('store-category-${value ?? 'all'}'),
            button: true,
            selected: isSelected,
            label: 'Categoria $label',
            child: InkWell(
              borderRadius: BorderRadius.circular(
                AppAppearance.radiusCardSmall,
              ),
              onTap: () => onSelected(value),
              child: SizedBox(
                width: useCircularImages ? 148 : 128,
                child: useCircularImages
                    ? _circularCategory(
                        label,
                        imageUrl,
                        imageUrls,
                        isSelected,
                        value ?? 'all',
                        selectedColor,
                      )
                    : _imageCategory(
                        label,
                        imageUrl,
                        isSelected,
                        isAll,
                        selectedColor,
                      ),
              ),
            ),
          );
        },
      ),
    );
  }

  Widget _circularCategory(
    String label,
    String? imageUrl,
    List<String> imageUrls,
    bool isSelected,
    String categoryKey,
    Color? selectedColor,
  ) => Center(
    child: AppButtonContent(
      leading: AnimatedContainer(
        duration: const Duration(milliseconds: 150),
        width: AppAppearance.layoutSize56,
        height: AppAppearance.layoutSize56,
        decoration: BoxDecoration(
          shape: BoxShape.circle,
          color: isSelected
              ? FreshBuyerStorefrontTheme.canvas
              : AppAppearance.paletteWhite,
          border: Border.all(
            color: isSelected
                ? selectedColor ?? FreshBuyerStorefrontTheme.brand
                : FreshBuyerStorefrontTheme.border,
            width: isSelected ? 2 : 1,
          ),
        ),
        clipBehavior: Clip.antiAlias,
        child: _CategoryPhoto(
          key: ValueKey('category-photo-$categoryKey'),
          categoryLabel: label,
          imageUrls: [?imageUrl, ...imageUrls],
          width: AppAppearance.layoutSize56,
          height: AppAppearance.layoutSize56,
        ),
      ),
      label: Text(
        label,
        maxLines: 2,
        overflow: TextOverflow.ellipsis,
        textAlign: TextAlign.center,
        style: TextStyle(
          fontSize: AppAppearance.fontSizeCaptionSmall,
          height: AppAppearance.layoutSize1_1,
          fontWeight: isSelected
              ? AppAppearance.fontWeightBold
              : AppAppearance.fontWeightMedium,
          color: FreshBuyerStorefrontTheme.ink,
        ),
      ),
      gap: AppAppearance.spacing8,
      expandLabel: true,
    ),
  );

  Widget _imageCategory(
    String label,
    String? imageUrl,
    bool isSelected,
    bool isAll,
    Color? selectedColor,
  ) {
    final image = imageUrl?.trim();
    return AnimatedContainer(
      duration: const Duration(milliseconds: 150),
      padding: const EdgeInsets.symmetric(
        horizontal: AppAppearance.spacing7,
        vertical: AppAppearance.spacing6,
      ),
      decoration: BoxDecoration(
        color: isSelected
            ? FreshBuyerStorefrontTheme.canvas
            : AppAppearance.paletteWhite,
        borderRadius: BorderRadius.circular(AppAppearance.radiusCardSmall),
        border: Border.all(
          color: isSelected
              ? selectedColor ?? FreshBuyerStorefrontTheme.brand
              : FreshBuyerStorefrontTheme.border,
          width: isSelected ? 1.5 : 1,
        ),
      ),
      child: AppButtonContent(
        leading: ClipRRect(
          borderRadius: BorderRadius.circular(AppAppearance.radiusSmallPlus),
          child: _CategoryPhoto(
            key: ValueKey('category-photo-${isAll ? 'all' : label}'),
            categoryLabel: label,
            imageUrls: [?image],
            width: AppAppearance.layoutSize22,
            height: AppAppearance.layoutSize22,
          ),
        ),
        label: Text(
          label,
          maxLines: 1,
          overflow: TextOverflow.ellipsis,
          textAlign: TextAlign.center,
          style: TextStyle(
            fontSize: AppAppearance.fontSizeCaption,
            height: AppAppearance.layoutSize1_1,
            fontWeight: isSelected
                ? AppAppearance.fontWeightExtraBold
                : AppAppearance.fontWeightSemiBold,
            color: selectedColor ?? FreshBuyerStorefrontTheme.brand,
          ),
        ),
        gap: AppAppearance.spacing4,
        expandLabel: true,
      ),
    );
  }
}

class _CategoryPhoto extends StatefulWidget {
  const _CategoryPhoto({
    super.key,
    required this.categoryLabel,
    required this.imageUrls,
    required this.width,
    required this.height,
  });

  final String categoryLabel;
  final List<String> imageUrls;
  final double width;
  final double height;

  @override
  State<_CategoryPhoto> createState() => _CategoryPhotoState();
}

class _CategoryPhotoState extends State<_CategoryPhoto> {
  late List<String> _validImageUrls;
  int _imageIndex = 0;

  @override
  void initState() {
    super.initState();
    _validImageUrls = _validatedImageUrls(widget.imageUrls);
  }

  @override
  void didUpdateWidget(covariant _CategoryPhoto oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (!listEquals(oldWidget.imageUrls, widget.imageUrls) ||
        oldWidget.categoryLabel != widget.categoryLabel) {
      _validImageUrls = _validatedImageUrls(widget.imageUrls);
      _imageIndex = 0;
    }
  }

  @override
  Widget build(BuildContext context) {
    if (_imageIndex >= _validImageUrls.length) return _categoryFallbackImage();
    final attemptedIndex = _imageIndex;
    return OptimizedNetworkImage.network(
      _validImageUrls[attemptedIndex],
      key: ValueKey('category-network-image-$attemptedIndex'),
      width: widget.width,
      height: widget.height,
      fit: BoxFit.cover,
      cacheWidth: (widget.width * 3).round(),
      cacheHeight: (widget.height * 3).round(),
      errorBuilder: (_, _, _) {
        WidgetsBinding.instance.addPostFrameCallback((_) {
          if (!mounted || _imageIndex != attemptedIndex) return;
          setState(() => _imageIndex++);
        });
        return _categoryFallbackImage();
      },
    );
  }

  Widget _categoryFallbackImage() {
    final asset = _categoryFallbackAsset(widget.categoryLabel);
    return RemoteSvgImage(
      assetPath: asset,
      key: ValueKey(
        'category-fallback-${_categoryFallbackKey(widget.categoryLabel)}',
      ),
      width: widget.width,
      height: widget.height,
      fit: BoxFit.cover,
    );
  }

  List<String> _validatedImageUrls(List<String> values) {
    final urls = <String>[];
    for (final value in values) {
      final trimmed = value.trim();
      if (trimmed.isEmpty) continue;
      final uri = Uri.tryParse(trimmed);
      if (uri == null ||
          !uri.hasAuthority ||
          uri.host.isEmpty ||
          !{'http', 'https'}.contains(uri.scheme.toLowerCase())) {
        continue;
      }
      final url = uri.toString();
      if (!urls.contains(url)) urls.add(url);
    }
    return urls;
  }
}

class StorefrontProductImage extends StatefulWidget {
  const StorefrontProductImage({
    super.key,
    required this.productName,
    required this.category,
    this.imageUrl,
    this.fit = BoxFit.cover,
    this.illustrationService,
  });

  final String productName;
  final String category;
  final String? imageUrl;
  final BoxFit fit;
  final DishIllustrationService? illustrationService;

  @override
  State<StorefrontProductImage> createState() => _StorefrontProductImageState();
}

class _StorefrontProductImageState extends State<StorefrontProductImage> {
  List<DishIllustrationImage> _illustrations = const [];
  int _illustrationIndex = 0;
  int _requestGeneration = 0;
  bool _primaryImageFailed = false;
  bool _searching = false;

  DishIllustrationService get _service =>
      widget.illustrationService ?? DishIllustrationService.instance;

  @override
  void initState() {
    super.initState();
    _primaryImageFailed = !_isHttpImage(widget.imageUrl);
    if (_primaryImageFailed) _searchIllustrations();
  }

  @override
  void didUpdateWidget(covariant StorefrontProductImage oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.imageUrl != widget.imageUrl ||
        oldWidget.productName != widget.productName ||
        oldWidget.category != widget.category ||
        oldWidget.illustrationService != widget.illustrationService) {
      _requestGeneration++;
      _illustrations = const [];
      _illustrationIndex = 0;
      _searching = false;
      _primaryImageFailed = !_isHttpImage(widget.imageUrl);
      if (_primaryImageFailed) _searchIllustrations();
    }
  }

  @override
  Widget build(BuildContext context) {
    final primaryUrl = _primaryImageFailed
        ? null
        : _httpImageUrl(widget.imageUrl);
    final illustration =
        primaryUrl == null && _illustrationIndex < _illustrations.length
        ? _illustrations[_illustrationIndex]
        : null;
    final image = illustration?.imageUrl ?? primaryUrl;
    return Stack(
      fit: StackFit.expand,
      children: [
        if (image == null)
          _fallbackImage()
        else
          OptimizedNetworkImage.network(
            image,
            key: ValueKey('product-image-$image'),
            fit: widget.fit,
            errorBuilder: (_, _, _) {
              if (illustration == null) {
                _schedulePrimaryImageFailure(_requestGeneration);
              } else {
                _scheduleIllustrationFailure(
                  _requestGeneration,
                  _illustrationIndex,
                );
              }
              return _fallbackImage();
            },
          ),
        if (illustration != null)
          Positioned(
            left: 0,
            right: 0,
            bottom: 0,
            child: Semantics(
              button: true,
              label: 'Imagem ilustrativa. Toque para ver os créditos.',
              child: GestureDetector(
                onTap: () => _showIllustrationCredit(illustration),
                child: Container(
                  color: AppAppearance.paletteBlack54,
                  padding: const EdgeInsets.symmetric(
                    horizontal: AppAppearance.spacing4,
                    vertical: AppAppearance.spacing2,
                  ),
                  child: const Text(
                    'Imagem ilustrativa  ·  Wikimedia Commons',
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    textAlign: TextAlign.center,
                    style: TextStyle(
                      color: AppAppearance.paletteWhite,
                      fontSize: AppAppearance.fontSizeMicroSmall,
                      fontWeight: AppAppearance.fontWeightSemiBold,
                    ),
                  ),
                ),
              ),
            ),
          ),
        if (_searching && illustration == null)
          const Positioned(
            top: 4,
            right: 4,
            child: SizedBox(
              width: AppAppearance.layoutSize14,
              height: AppAppearance.layoutSize14,
              child: CircularProgressIndicator(
                strokeWidth: AppAppearance.layoutSize2,
              ),
            ),
          ),
      ],
    );
  }

  Widget _fallbackImage() => RemoteSvgImage(
    assetPath: _categoryFallbackAsset(
      '${widget.productName} ${widget.category}',
    ),
    key: ValueKey(
      'category-fallback-${_categoryFallbackKey('${widget.productName} ${widget.category}')}',
    ),
    fit: widget.fit,
  );

  void _schedulePrimaryImageFailure(int generation) {
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted || generation != _requestGeneration || _primaryImageFailed) {
        return;
      }
      setState(() => _primaryImageFailed = true);
      _searchIllustrations();
    });
  }

  void _scheduleIllustrationFailure(int generation, int failedIndex) {
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted ||
          generation != _requestGeneration ||
          failedIndex != _illustrationIndex) {
        return;
      }
      setState(() => _illustrationIndex++);
    });
  }

  Future<void> _searchIllustrations() async {
    if (_searching || widget.productName.trim().length < 2) return;
    final generation = _requestGeneration;
    setState(() => _searching = true);
    try {
      final images = await _service.search(
        name: widget.productName,
        category: widget.category,
      );
      if (!mounted || generation != _requestGeneration) return;
      setState(() {
        _illustrations = images;
        _illustrationIndex = 0;
        _searching = false;
      });
    } catch (error, stack) {
      AppLogger.warn(
        'StorefrontProductImage',
        'Não foi possível carregar uma imagem ilustrativa.',
        error: error,
        stack: stack,
      );
      if (!mounted || generation != _requestGeneration) return;
      setState(() => _searching = false);
    }
  }

  Future<void> _showIllustrationCredit(
    DishIllustrationImage illustration,
  ) async {
    await showAppFullScreenBottomSheet<void>(
      context: context,
      builder: (context) => SafeArea(
        child: Padding(
          padding: const EdgeInsets.fromLTRB(
            AppAppearance.spacing20,
            AppAppearance.spacing4,
            AppAppearance.spacing20,
            AppAppearance.spacing24,
          ),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              const Text(
                'Créditos da imagem ilustrativa',
                style: TextStyle(
                  fontSize: AppAppearance.fontSizeTitle,
                  fontWeight: AppAppearance.fontWeightExtraBold,
                ),
              ),
              const SizedBox(height: AppAppearance.layoutSize12),
              if (illustration.title.isNotEmpty)
                Text('Imagem: ${illustration.title}'),
              if (illustration.artist.isNotEmpty)
                Text('Autor: ${illustration.artist}'),
              if (illustration.license.isNotEmpty)
                Text('Licença: ${illustration.license}'),
              const SizedBox(height: AppAppearance.layoutSize12),
              TextButton.icon(
                onPressed: () async {
                  final source = Uri.tryParse(illustration.sourceUrl);
                  if (source == null ||
                      !await launchUrl(
                        source,
                        mode: LaunchMode.externalApplication,
                      )) {
                    if (!context.mounted) return;
                    ScaffoldMessenger.of(context).showSnackBar(
                      const SnackBar(
                        content: Text(
                          'Não foi possível abrir a fonte da imagem.',
                        ),
                      ),
                    );
                  }
                },
                icon: const Icon(Icons.open_in_new_rounded),
                label: const Text('Abrir página da imagem'),
              ),
              if (illustration.licenseUrl.isNotEmpty)
                TextButton(
                  onPressed: () async {
                    final license = Uri.tryParse(illustration.licenseUrl);
                    if (license == null ||
                        !await launchUrl(
                          license,
                          mode: LaunchMode.externalApplication,
                        )) {
                      if (!context.mounted) return;
                      ScaffoldMessenger.of(context).showSnackBar(
                        const SnackBar(
                          content: Text('Não foi possível abrir a licença.'),
                        ),
                      );
                    }
                  },
                  child: const Text('Ver licença'),
                ),
            ],
          ),
        ),
      ),
    );
  }

  bool _isHttpImage(String? value) => _httpImageUrl(value) != null;

  String? _httpImageUrl(String? value) {
    final trimmed = value?.trim();
    if (trimmed == null || trimmed.isEmpty) return null;
    final uri = Uri.tryParse(trimmed);
    if (uri == null ||
        !uri.hasAuthority ||
        uri.host.isEmpty ||
        !{'http', 'https'}.contains(uri.scheme.toLowerCase())) {
      return null;
    }
    return uri.toString();
  }
}

String _categoryFallbackAsset(String label) {
  final category = _normalizedCategoryLabel(label);
  if (_containsCategoryTerm(category, const ['batata', 'frita', 'fritas'])) {
    return 'assets/fresh_buyer/category_fallbacks/fries.svg';
  }
  if (_containsCategoryTerm(category, const ['hamburg', 'burger', 'lanche'])) {
    return 'assets/fresh_buyer/category_fallbacks/burger.svg';
  }
  if (category.contains('pizza')) {
    return 'assets/fresh_buyer/category_fallbacks/pizza.svg';
  }
  if (_containsCategoryTerm(category, const [
    'bebida',
    'suco',
    'drink',
    'cafe',
  ])) {
    return 'assets/fresh_buyer/category_fallbacks/drink.svg';
  }
  if (_containsCategoryTerm(category, const ['massa', 'macarrao', 'pasta'])) {
    return 'assets/fresh_buyer/category_fallbacks/pasta.svg';
  }
  if (_containsCategoryTerm(category, const [
    'doce',
    'sobremesa',
    'bolo',
    'sorvete',
    'acai',
  ])) {
    return 'assets/fresh_buyer/category_fallbacks/dessert.svg';
  }
  if (category.contains('combo')) {
    return 'assets/fresh_buyer/category_fallbacks/combo.svg';
  }
  if (_containsCategoryTerm(category, const ['farm', 'medic', 'remed'])) {
    return 'assets/fresh_buyer/category_fallbacks/pharmacy.svg';
  }
  return 'assets/fresh_buyer/category_fallbacks/generic.svg';
}

String _normalizedCategoryLabel(String label) => label
    .toLowerCase()
    .replaceAll('á', 'a')
    .replaceAll('ã', 'a')
    .replaceAll('â', 'a')
    .replaceAll('é', 'e')
    .replaceAll('ê', 'e')
    .replaceAll('í', 'i')
    .replaceAll('ó', 'o')
    .replaceAll('ô', 'o')
    .replaceAll('õ', 'o')
    .replaceAll('ú', 'u')
    .replaceAll('ç', 'c');

bool _containsCategoryTerm(String category, List<String> terms) =>
    terms.any(category.contains);

String _categoryFallbackKey(String label) {
  final path = _categoryFallbackAsset(label);
  return path.substring(path.lastIndexOf('/') + 1, path.lastIndexOf('.'));
}

class FreshBuyerOfferCarousel extends StatefulWidget {
  const FreshBuyerOfferCarousel({
    super.key,
    required this.products,
    required this.onProductTap,
    this.illustrationService,
  });

  final List<PlaceCatalogItem> products;
  final ValueChanged<PlaceCatalogItem> onProductTap;
  final DishIllustrationService? illustrationService;

  @override
  State<FreshBuyerOfferCarousel> createState() =>
      _FreshBuyerOfferCarouselState();
}

class _FreshBuyerOfferCarouselState extends State<FreshBuyerOfferCarousel> {
  int _currentPage = 0;

  @override
  Widget build(BuildContext context) {
    if (widget.products.isEmpty) return const SizedBox.shrink();
    return Column(
      children: [
        SizedBox(
          height: AppAppearance.layoutSize188,
          child: PageView.builder(
            itemCount: widget.products.length,
            onPageChanged: (index) => setState(() => _currentPage = index),
            itemBuilder: (context, index) {
              final product = widget.products[index];
              final price =
                  product.priceCents ?? parseStorePriceCents(product.price);
              final originalPrice = product.priceOriginal == null
                  ? null
                  : parseStorePriceCents(product.priceOriginal!);
              final discount = price == null || originalPrice == null
                  ? null
                  : ((originalPrice - price) * 100 / originalPrice).round();
              return Padding(
                padding: const EdgeInsets.only(right: AppAppearance.spacing4),
                child: Material(
                  color: AppAppearance.paletteTransparent,
                  shape: RoundedRectangleBorder(
                    borderRadius: BorderRadius.circular(
                      AppAppearance.radiusSheet,
                    ),
                    side: const BorderSide(
                      color: FreshBuyerStorefrontTheme.border,
                      width: AppAppearance.layoutSize0_8,
                    ),
                  ),
                  clipBehavior: Clip.antiAlias,
                  child: InkWell(
                    onTap: () => widget.onProductTap(product),
                    child: Stack(
                      children: [
                        const Positioned.fill(
                          child: DecoratedBox(
                            key: ValueKey('offer-card-background'),
                            decoration: BoxDecoration(
                              gradient: LinearGradient(
                                begin: Alignment.topLeft,
                                end: Alignment.bottomRight,
                                colors: [
                                  AppAppearance.colorFFFFF3E9,
                                  AppAppearance.colorFFFFFDFC,
                                  AppAppearance.neutralSurface,
                                ],
                                stops: [0, 0.55, 1],
                              ),
                            ),
                          ),
                        ),
                        Positioned(
                          top: -38,
                          right: 24,
                          child: Container(
                            width: AppAppearance.layoutSize132,
                            height: AppAppearance.layoutSize132,
                            decoration: const BoxDecoration(
                              shape: BoxShape.circle,
                              gradient: RadialGradient(
                                colors: [
                                  AppAppearance.color30F97316,
                                  AppAppearance.color00F97316,
                                ],
                              ),
                            ),
                          ),
                        ),
                        Positioned(
                          bottom: -72,
                          left: 62,
                          child: Container(
                            width: AppAppearance.layoutSize176,
                            height: AppAppearance.layoutSize140,
                            decoration: const BoxDecoration(
                              shape: BoxShape.circle,
                              gradient: RadialGradient(
                                colors: [
                                  AppAppearance.color246426D6,
                                  AppAppearance.color006426D6,
                                ],
                              ),
                            ),
                          ),
                        ),
                        Padding(
                          padding: const EdgeInsets.fromLTRB(
                            AppAppearance.spacing22,
                            AppAppearance.spacing16,
                            AppAppearance.spacing16,
                            AppAppearance.spacing16,
                          ),
                          child: Row(
                            children: [
                              Expanded(
                                child: Column(
                                  crossAxisAlignment: CrossAxisAlignment.start,
                                  mainAxisAlignment: MainAxisAlignment.center,
                                  children: [
                                    if (discount != null && discount > 0)
                                      Text(
                                        '$discount% OFF',
                                        maxLines: 1,
                                        style: const TextStyle(
                                          fontSize: AppAppearance
                                              .fontSizeDisplayLarge,
                                          fontWeight:
                                              AppAppearance.fontWeightExtraBold,
                                        ),
                                      ),
                                    const SizedBox(
                                      height: AppAppearance.layoutSize4,
                                    ),
                                    Text(
                                      product.name,
                                      maxLines: 2,
                                      overflow: TextOverflow.ellipsis,
                                      style: const TextStyle(
                                        fontSize: AppAppearance.fontSizeLarge,
                                        fontWeight:
                                            AppAppearance.fontWeightBold,
                                      ),
                                    ),
                                    const SizedBox(
                                      height: AppAppearance.layoutSize6,
                                    ),
                                    Text(
                                      product.price,
                                      maxLines: 1,
                                      overflow: TextOverflow.ellipsis,
                                      style: const TextStyle(
                                        fontSize: AppAppearance.fontSizeBody,
                                        fontWeight:
                                            AppAppearance.fontWeightBold,
                                      ),
                                    ),
                                  ],
                                ),
                              ),
                              const SizedBox(width: AppAppearance.layoutSize12),
                              ClipRRect(
                                borderRadius: BorderRadius.circular(
                                  AppAppearance.radiusXLarge,
                                ),
                                child: SizedBox(
                                  width: AppAppearance.layoutSize126,
                                  height: AppAppearance.layoutSize150,
                                  child: StorefrontProductImage(
                                    productName: product.name,
                                    category: product.category,
                                    imageUrl: product.image,
                                    illustrationService:
                                        widget.illustrationService,
                                  ),
                                ),
                              ),
                            ],
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
              );
            },
          ),
        ),
        if (widget.products.length > 1) ...[
          const SizedBox(height: AppAppearance.layoutSize12),
          Row(
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              for (var index = 0; index < widget.products.length; index++)
                AnimatedContainer(
                  duration: const Duration(milliseconds: 150),
                  margin: const EdgeInsets.symmetric(
                    horizontal: AppAppearance.spacing4,
                  ),
                  width: _currentPage == index ? 16 : 5,
                  height: AppAppearance.layoutSize5,
                  decoration: BoxDecoration(
                    color: _currentPage == index
                        ? FreshBuyerStorefrontTheme.ink
                        : AppAppearance.colorFFBDBDBD,
                    borderRadius: BorderRadius.circular(
                      AppAppearance.radiusThin,
                    ),
                  ),
                ),
            ],
          ),
        ],
      ],
    );
  }
}

class FreshBuyerProductCard extends StatelessWidget {
  const FreshBuyerProductCard({
    super.key,
    required this.product,
    required this.onTap,
    this.backgroundColor,
    this.supportingText,
    this.imageCategory,
    this.illustrationService,
    this.actionTooltip,
    this.onAction,
    this.isActionLoading = false,
    this.actionIcon,
    this.actionColor,
    this.actionLabel,
    this.actionImageUrl,
  });

  final PlaceCatalogItem product;
  final VoidCallback onTap;
  final Color? backgroundColor;
  final String? supportingText;
  final String? imageCategory;
  final DishIllustrationService? illustrationService;
  final String? actionTooltip;
  final VoidCallback? onAction;
  final bool isActionLoading;
  final IconData? actionIcon;
  final Color? actionColor;
  final String? actionLabel;
  final String? actionImageUrl;

  @override
  Widget build(BuildContext context) {
    final currentPrice =
        product.priceCents ?? parseStorePriceCents(product.price);
    final originalPrice = product.priceOriginal == null
        ? null
        : parseStorePriceCents(product.priceOriginal!);
    final hasDiscount =
        currentPrice != null &&
        originalPrice != null &&
        originalPrice > currentPrice;

    return Material(
      color: backgroundColor ?? FreshBuyerStorefrontTheme.card,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(AppAppearance.radiusXLarge),
        side: const BorderSide(
          color: FreshBuyerStorefrontTheme.border,
          width: AppAppearance.layoutSize0_8,
        ),
      ),
      clipBehavior: Clip.antiAlias,
      child: InkWell(
        borderRadius: BorderRadius.circular(AppAppearance.radiusXLarge),
        onTap: onTap,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Stack(
              children: [
                ClipRRect(
                  borderRadius: const BorderRadius.vertical(
                    top: Radius.circular(AppAppearance.radiusXLarge),
                  ),
                  child: AspectRatio(
                    aspectRatio: 1.4,
                    child: StorefrontProductImage(
                      productName: product.name,
                      category: imageCategory ?? product.category,
                      imageUrl: product.image,
                      illustrationService: illustrationService,
                    ),
                  ),
                ),
                if (hasDiscount)
                  Positioned(
                    left: 8,
                    top: 8,
                    child: DecoratedBox(
                      decoration: BoxDecoration(
                        color: FreshBuyerStorefrontTheme.ink,
                        borderRadius: BorderRadius.circular(
                          AppAppearance.radiusMedium,
                        ),
                      ),
                      child: Padding(
                        padding: const EdgeInsets.symmetric(
                          horizontal: AppAppearance.spacing9,
                          vertical: AppAppearance.spacing6,
                        ),
                        child: Text(
                          '${((originalPrice - currentPrice) * 100 / originalPrice).round()}% OFF',
                          style: const TextStyle(
                            color: FreshBuyerStorefrontTheme.surface,
                            fontSize: AppAppearance.fontSizeCaptionSmall,
                            fontWeight: AppAppearance.fontWeightBold,
                          ),
                        ),
                      ),
                    ),
                  ),
              ],
            ),
            const SizedBox(height: AppAppearance.layoutSize8),
            if (product.category.trim().isNotEmpty)
              SizedBox(
                width: double.infinity,
                child: Padding(
                  padding: const EdgeInsets.symmetric(
                    horizontal: AppAppearance.spacing10,
                  ),
                  child: Text(
                    product.category,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    textAlign: TextAlign.start,
                    style: const TextStyle(
                      color: FreshBuyerStorefrontTheme.muted,
                      fontSize: AppAppearance.fontSizeCaption,
                      fontWeight: AppAppearance.fontWeightSemiBold,
                    ),
                  ),
                ),
              ),
            const SizedBox(height: AppAppearance.layoutSize3),
            SizedBox(
              width: double.infinity,
              child: Padding(
                padding: const EdgeInsets.symmetric(
                  horizontal: AppAppearance.spacing10,
                ),
                child: Text(
                  product.name,
                  maxLines: 2,
                  overflow: TextOverflow.ellipsis,
                  textAlign: TextAlign.start,
                  style: const TextStyle(
                    fontSize: AppAppearance.fontSizeBodyCompact,
                    fontWeight: AppAppearance.fontWeightBold,
                  ),
                ),
              ),
            ),
            if (supportingText?.trim().isNotEmpty == true) ...[
              const SizedBox(height: AppAppearance.layoutSize3),
              SizedBox(
                width: double.infinity,
                child: Padding(
                  padding: const EdgeInsets.symmetric(
                    horizontal: AppAppearance.spacing10,
                  ),
                  child: Text(
                    supportingText!,
                    maxLines: 2,
                    overflow: TextOverflow.ellipsis,
                    style: const TextStyle(
                      color: FreshBuyerStorefrontTheme.muted,
                      fontSize: AppAppearance.fontSizeCaption,
                      fontWeight: AppAppearance.fontWeightSemiBold,
                    ),
                  ),
                ),
              ),
            ],
            if (product.ratingAvg != null && product.ratingCount > 0) ...[
              const SizedBox(height: AppAppearance.layoutSize3),
              Row(
                mainAxisAlignment: MainAxisAlignment.start,
                children: [
                  const Icon(
                    Icons.star_rounded,
                    size: AppAppearance.layoutSize15,
                    color: AppAppearance.colorFFE0A100,
                  ),
                  const SizedBox(width: AppAppearance.layoutSize3),
                  Text(
                    '${product.ratingAvg!.toStringAsFixed(1)} '
                    '(${product.ratingCount})',
                    style: const TextStyle(
                      color: FreshBuyerStorefrontTheme.muted,
                      fontSize: AppAppearance.fontSizeCaption,
                      fontWeight: AppAppearance.fontWeightSemiBold,
                    ),
                  ),
                ],
              ),
            ],
            const Spacer(),
            Padding(
              padding: const EdgeInsets.fromLTRB(
                AppAppearance.spacing10,
                AppAppearance.spacing6,
                AppAppearance.spacing10,
                AppAppearance.spacing7,
              ),
              child: Row(
                children: actionLabel == null
                    ? [
                        Expanded(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              _priceText(product, actionColor),
                              if (hasDiscount)
                                Text(
                                  product.priceOriginal!,
                                  maxLines: 1,
                                  overflow: TextOverflow.ellipsis,
                                  style: const TextStyle(
                                    color: FreshBuyerStorefrontTheme.muted,
                                    fontSize: AppAppearance.fontSizeCaption,
                                    decoration:
                                        AppAppearance.textDecorationLineThrough,
                                  ),
                                ),
                            ],
                          ),
                        ),
                        const SizedBox(width: AppAppearance.layoutSize4),
                        actionImageUrl != null
                            ? Image.network(
                                actionImageUrl!,
                                width: AppAppearance.layoutSize56,
                                height: AppAppearance.layoutSize56,
                                fit: BoxFit.contain,
                                errorBuilder: (_, _, _) =>
                                    RemoteAssetImage(
                                  assetPath:
                                      'assets/icon/icone2/sacola-de-compras.webp',
                                  width: AppAppearance.layoutSize56,
                                  height: AppAppearance.layoutSize56,
                                  fallbackToLocal: true,
                                ),
                              )
                            : RemoteAssetImage(
                                assetPath:
                                    'assets/icon/icone2/sacola-de-compras.webp',
                                width: AppAppearance.layoutSize56,
                                height: AppAppearance.layoutSize56,
                                fallbackToLocal: true,
                              ),
                      ]
                    : [
                        Expanded(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.stretch,
                            children: [
                              _priceText(product, actionColor),
                              if (hasDiscount)
                                Text(
                                  product.priceOriginal!,
                                  maxLines: 1,
                                  overflow: TextOverflow.ellipsis,
                                  style: const TextStyle(
                                    color: FreshBuyerStorefrontTheme.muted,
                                    fontSize: AppAppearance.fontSizeCaption,
                                    decoration:
                                        AppAppearance.textDecorationLineThrough,
                                  ),
                                ),
                              const SizedBox(height: AppAppearance.spacing8),
                              SizedBox(
                                height: AppAppearance.layoutSize44,
                                child: FilledButton.icon(
                                  onPressed: isActionLoading
                                      ? null
                                      : onAction ?? onTap,
                                  style: AppAppearance.filledButtonStyle(
                                    backgroundColor:
                                        actionColor ??
                                        FreshBuyerStorefrontTheme.brand,
                                    foregroundColor: AppAppearance.paletteWhite,
                                    minimumSize: const Size(
                                      AppAppearance.layoutSize0,
                                      AppAppearance.layoutSize44,
                                    ),
                                    padding: const EdgeInsets.symmetric(
                                      horizontal: AppAppearance.spacing8,
                                    ),
                                  ),
                                  icon: isActionLoading
                                      ? const SizedBox(
                                          width: AppAppearance.layoutSize16,
                                          height: AppAppearance.layoutSize16,
                                          child: CircularProgressIndicator(
                                            strokeWidth:
                                                AppAppearance.layoutSize2,
                                            color: AppAppearance.paletteWhite,
                                          ),
                                        )
                                      : Icon(
                                          actionIcon ??
                                              Icons.shopping_cart_outlined,
                                          size: AppAppearance.layoutSize18,
                                        ),
                                  label: Text(
                                    actionLabel!,
                                    maxLines: 1,
                                    overflow: TextOverflow.ellipsis,
                                  ),
                                ),
                              ),
                            ],
                          ),
                        ),
                      ],
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _priceText(PlaceCatalogItem product, Color? color) => Text(
    product.price.trim().isEmpty ? 'Preço a confirmar' : product.price,
    maxLines: 1,
    overflow: TextOverflow.ellipsis,
    style: TextStyle(
      color: actionLabel == null ? null : color,
      fontSize: AppAppearance.fontSizeBodyCompact,
      fontWeight: AppAppearance.fontWeightExtraBold,
    ),
  );
}

class FreshBuyerEmptyState extends StatelessWidget {
  const FreshBuyerEmptyState({
    super.key,
    required this.title,
    required this.message,
    required this.icon,
  });

  final String title;
  final String message;
  final IconData icon;

  @override
  Widget build(BuildContext context) => Container(
    width: double.infinity,
    padding: const EdgeInsets.symmetric(
      horizontal: AppAppearance.spacing20,
      vertical: AppAppearance.spacing28,
    ),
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
        Icon(
          icon,
          size: AppAppearance.layoutSize42,
          color: FreshBuyerStorefrontTheme.muted,
        ),
        const SizedBox(height: AppAppearance.layoutSize12),
        Text(
          title,
          textAlign: TextAlign.center,
          style: const TextStyle(
            fontSize: AppAppearance.fontSizeTitle,
            fontWeight: AppAppearance.fontWeightBold,
          ),
        ),
        const SizedBox(height: AppAppearance.layoutSize6),
        Text(
          message,
          textAlign: TextAlign.center,
          style: const TextStyle(
            color: FreshBuyerStorefrontTheme.muted,
            fontSize: AppAppearance.fontSizeBody,
            height: AppAppearance.layoutSize1_4,
          ),
        ),
      ],
    ),
  );
}

IconData storefrontCategoryIcon(String category) {
  final value = category.toLowerCase();
  if (value.contains('farm') ||
      value.contains('medic') ||
      value.contains('remed') ||
      value.contains('saúde')) {
    return Icons.medication_outlined;
  }
  if (value.contains('bebida') ||
      value.contains('drink') ||
      value.contains('suco')) {
    return Icons.local_drink_outlined;
  }
  if (value.contains('lanche') ||
      value.contains('food') ||
      value.contains('comida') ||
      value.contains('restaurante') ||
      value.contains('pizza') ||
      value.contains('refei')) {
    return Icons.restaurant_outlined;
  }
  if (value.contains('gas') ||
      value.contains('fuel') ||
      value.contains('combust') ||
      value.contains('posto')) {
    return Icons.local_gas_station_outlined;
  }
  if (value.contains('hotel') ||
      value.contains('quarto') ||
      value.contains('hosped') ||
      value.contains('pousada')) {
    return Icons.hotel_outlined;
  }
  if (value.contains('servi') || value.contains('agenda')) {
    return Icons.event_available_outlined;
  }
  if (value.contains('roupa') ||
      value.contains('moda') ||
      value.contains('fashion')) {
    return Icons.checkroom_outlined;
  }
  return Icons.category_outlined;
}
