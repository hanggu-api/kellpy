import 'dart:math' as math;
import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:intl/intl.dart';
import 'package:share_plus/share_plus.dart';
import 'package:flowai/theme/app_appearance.dart';
import 'app_ui/app_dialog.dart';
import '../constants/api_config.dart';
import '../models/promotion_artwork_design.dart';
import '../models/store.dart';
import 'remote_asset_image.dart';

enum _PromotionArtworkFormat { feed, story }

class PromotionArtworkPage extends StatefulWidget {
  const PromotionArtworkPage({
    required this.store,
    required this.product,
    required this.promotion,
    required this.onDesignSaved,
    super.key,
  });

  final StoreData store;
  final StoreProduct product;
  final StorePromotion promotion;
  final Future<void> Function(PromotionArtworkDesign design) onDesignSaved;

  @override
  State<PromotionArtworkPage> createState() => _PromotionArtworkPageState();
}

class _PromotionArtworkPageState extends State<PromotionArtworkPage> {
  final _artworkKey = GlobalKey();
  _PromotionArtworkFormat _format = _PromotionArtworkFormat.feed;
  late PromotionArtworkDesign _design;
  late PromotionArtworkDesign _savedDesign;
  bool _sharing = false;
  bool _savingDesign = false;

  @override
  void initState() {
    super.initState();
    _design = _designFromPromotion();
    _savedDesign = _design;
  }

  PromotionArtworkDesign _designFromPromotion() =>
      PromotionArtworkDesign.fromPromotion(
        widget.promotion.artworkTemplateId,
        backgroundColor: widget.promotion.artworkBackgroundColor,
        textColor: widget.promotion.artworkTextColor,
        accentColor: widget.promotion.artworkAccentColor,
        discountColor: widget.promotion.artworkDiscountColor,
        buttonColor: widget.promotion.artworkButtonColor,
        offerColor: widget.promotion.artworkOfferColor,
      );

  bool get _hasUnsavedDesign =>
      _design.toApiJson().toString() != _savedDesign.toApiJson().toString();

  Future<void> _saveDesign() async {
    if (_savingDesign || !_hasUnsavedDesign) return;
    setState(() => _savingDesign = true);
    try {
      await widget.onDesignSaved(_design);
      if (mounted) {
        setState(() => _savedDesign = _design);
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(content: Text('Modelo e cores salvos na promoção.')),
        );
      }
    } catch (error) {
      if (mounted) {
        setState(() => _design = _savedDesign);
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text('Não foi possível salvar a arte: $error')),
        );
      }
    } finally {
      if (mounted) setState(() => _savingDesign = false);
    }
  }

  Future<void> _chooseTemplate() async {
    final selected = await showAppFullScreenBottomSheet<PromotionArtworkTemplate>(
      context: context,
      builder: (context) => SafeArea(
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(
                AppAppearance.spacing20,
                AppAppearance.spacing20,
                AppAppearance.spacing20,
                AppAppearance.spacing12,
              ),
              child: Text(
                'Escolha um modelo',
                style: Theme.of(context).textTheme.titleLarge,
              ),
            ),
            Expanded(
              child: GridView.builder(
                padding: const EdgeInsets.fromLTRB(
                  AppAppearance.spacing16,
                  AppAppearance.spacing0,
                  AppAppearance.spacing16,
                  AppAppearance.spacing16,
                ),
                gridDelegate: const SliverGridDelegateWithFixedCrossAxisCount(
                  crossAxisCount: 2,
                  mainAxisSpacing: 12,
                  crossAxisSpacing: 12,
                  childAspectRatio: 1.18,
                ),
                itemCount: promotionArtworkTemplates.length,
                itemBuilder: (context, index) {
                  final template = promotionArtworkTemplates[index];
                  final selectedTemplate = template.id == _design.templateId;
                  return Semantics(
                    button: true,
                    selected: selectedTemplate,
                    label: '${template.name}. ${template.description}',
                    child: InkWell(
                      key: ValueKey('promotion-template-${template.id}'),
                      borderRadius: BorderRadius.circular(
                        AppAppearance.radiusCardSmall,
                      ),
                      onTap: () => Navigator.pop(context, template),
                      child: Ink(
                        decoration: BoxDecoration(
                          color: _design.colorFor(
                            PromotionArtworkColorRole.background,
                          ),
                          borderRadius: BorderRadius.circular(
                            AppAppearance.radiusCardSmall,
                          ),
                          border: Border.all(
                            color: selectedTemplate
                                ? Theme.of(context).colorScheme.primary
                                : AppAppearance.colorFFE5E1EA,
                            width: selectedTemplate ? 2 : 1,
                          ),
                        ),
                        child: Padding(
                          padding: const EdgeInsets.all(
                            AppAppearance.spacing12,
                          ),
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Expanded(
                                child: Row(
                                  children: [
                                    Expanded(
                                      child: Text(
                                        '${template.layout + 1}'.padLeft(
                                          2,
                                          '0',
                                        ),
                                        style: TextStyle(
                                          color: _design.colorFor(
                                            PromotionArtworkColorRole.accent,
                                          ),
                                          fontSize:
                                              AppAppearance.fontSizeDisplay,
                                          fontWeight:
                                              AppAppearance.fontWeightBlack,
                                        ),
                                      ),
                                    ),
                                    RemoteSvgImage(
                                      assetPath: _illustrationAsset(
                                        widget.product,
                                      ),
                                      width: AppAppearance.layoutSize52,
                                      height: AppAppearance.layoutSize52,
                                      fit: BoxFit.contain,
                                      semanticsLabel:
                                          'Ilustração de ${widget.product.name}',
                                    ),
                                  ],
                                ),
                              ),
                              Text(
                                template.name,
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: Theme.of(context).textTheme.titleSmall
                                    ?.copyWith(
                                      fontWeight:
                                          AppAppearance.fontWeightExtraBold,
                                    ),
                              ),
                              Text(
                                template.description,
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: Theme.of(context).textTheme.bodySmall,
                              ),
                            ],
                          ),
                        ),
                      ),
                    ),
                  );
                },
              ),
            ),
          ],
        ),
      ),
    );
    if (selected != null && mounted) {
      setState(() => _design = _design.copyWith(templateId: selected.id));
    }
  }

  Future<void> _chooseColors() async {
    final updatedDesign =
        await showAppFullScreenBottomSheet<PromotionArtworkDesign>(
          context: context,
          builder: (context) {
            var draft = _design;
            return StatefulBuilder(
              builder: (context, setSheetState) => SafeArea(
                child: SingleChildScrollView(
                  padding: const EdgeInsets.all(AppAppearance.spacing20),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      Text(
                        'Personalizar cores',
                        style: Theme.of(context).textTheme.titleLarge,
                      ),
                      const SizedBox(height: AppAppearance.layoutSize12),
                      for (final role in PromotionArtworkColorRole.values) ...[
                        Text(
                          role.label,
                          style: Theme.of(context).textTheme.titleSmall,
                        ),
                        const SizedBox(height: AppAppearance.layoutSize4),
                        Wrap(
                          spacing: 4,
                          runSpacing: 4,
                          children: [
                            for (final swatch in role.swatches)
                              Semantics(
                                button: true,
                                selected: draft.colorValueFor(role) == swatch,
                                label: '${role.label}: $swatch',
                                child: InkWell(
                                  key: ValueKey(
                                    'promotion-color-${role.name}-$swatch',
                                  ),
                                  customBorder: const CircleBorder(),
                                  onTap: () => setSheetState(
                                    () => draft = draft.withColor(role, swatch),
                                  ),
                                  child: Padding(
                                    padding: const EdgeInsets.all(
                                      AppAppearance.spacing6,
                                    ),
                                    child: CircleAvatar(
                                      radius: 17,
                                      backgroundColor: Color(
                                        int.parse(
                                              swatch.substring(1),
                                              radix: 16,
                                            ) |
                                            0xFF000000,
                                      ),
                                      child: draft.colorValueFor(role) == swatch
                                          ? const Icon(
                                              Icons.check_rounded,
                                              size: AppAppearance.layoutSize18,
                                              color:
                                                  AppAppearance.paletteBlack87,
                                            )
                                          : null,
                                    ),
                                  ),
                                ),
                              ),
                          ],
                        ),
                        const SizedBox(height: AppAppearance.layoutSize12),
                      ],
                      FilledButton(
                        onPressed: () => Navigator.pop(context, draft),
                        child: const Text('Aplicar cores'),
                      ),
                    ],
                  ),
                ),
              ),
            );
          },
        );
    if (updatedDesign != null && mounted) {
      setState(() => _design = updatedDesign);
    }
  }

  Future<void> _shareArtwork(BuildContext shareContext) async {
    if (_sharing) return;
    final shareRenderObject = shareContext.findRenderObject();
    final sharePositionOrigin = shareRenderObject is RenderBox
        ? shareRenderObject.localToGlobal(Offset.zero) & shareRenderObject.size
        : null;
    setState(() => _sharing = true);
    try {
      await WidgetsBinding.instance.endOfFrame;
      final renderObject = _artworkKey.currentContext?.findRenderObject();
      if (renderObject is! RenderRepaintBoundary ||
          renderObject.size.width <= 0) {
        throw StateError('A prévia da arte ainda não está pronta.');
      }

      final image = await renderObject.toImage(
        pixelRatio: 1080 / renderObject.size.width,
      );
      try {
        final png = await image.toByteData(format: ui.ImageByteFormat.png);
        if (png == null) {
          throw StateError('Não foi possível gerar o arquivo PNG da arte.');
        }
        final fileName = _artworkFileName(widget.store, widget.promotion);
        final storeUrl =
            '${ApiConfig.publicWebBaseUrl}/${Uri.encodeComponent(widget.store.slug)}';
        final formatName = _format == _PromotionArtworkFormat.feed
            ? 'feed'
            : 'stories';
        await SharePlus.instance.share(
          ShareParams(
            files: [
              XFile.fromData(
                png.buffer.asUint8List(png.offsetInBytes, png.lengthInBytes),
                name: '$fileName-$formatName.png',
                mimeType: 'image/png',
              ),
            ],
            text: '${widget.promotion.name}\n${widget.store.name}\n$storeUrl',
            subject: widget.promotion.name,
            sharePositionOrigin: sharePositionOrigin,
          ),
        );
      } finally {
        image.dispose();
      }
    } catch (error) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text('Não foi possível compartilhar a arte: $error'),
          ),
        );
      }
    } finally {
      if (mounted) setState(() => _sharing = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final aspectRatio = _format == _PromotionArtworkFormat.feed ? 1.0 : 9 / 16;
    return Scaffold(
      appBar: AppBar(
        leading: IconButton(
          tooltip: 'Fechar',
          onPressed: () => Navigator.pop(context),
          icon: const Icon(Icons.arrow_back_rounded),
        ),
        title: const Text('Arte da promoção'),
      ),
      body: Column(
        children: [
          const Padding(
            padding: EdgeInsets.fromLTRB(
              AppAppearance.spacing16,
              AppAppearance.spacing8,
              AppAppearance.spacing16,
              AppAppearance.spacing12,
            ),
            child: Text(
              'Arte ilustrada pronta para compartilhar nas redes sociais.',
              textAlign: TextAlign.center,
            ),
          ),
          Padding(
            padding: const EdgeInsets.symmetric(
              horizontal: AppAppearance.spacing16,
            ),
            child: SegmentedButton<_PromotionArtworkFormat>(
              segments: const [
                ButtonSegment(
                  value: _PromotionArtworkFormat.feed,
                  icon: Icon(Icons.crop_square_rounded),
                  label: Text('Feed 1:1'),
                ),
                ButtonSegment(
                  value: _PromotionArtworkFormat.story,
                  icon: Icon(Icons.crop_portrait_rounded),
                  label: Text('Stories 9:16'),
                ),
              ],
              selected: {_format},
              onSelectionChanged: (selection) {
                setState(() => _format = selection.first);
              },
            ),
          ),
          Padding(
            padding: const EdgeInsets.fromLTRB(
              AppAppearance.spacing16,
              AppAppearance.spacing8,
              AppAppearance.spacing16,
              AppAppearance.spacing0,
            ),
            child: Row(
              children: [
                Expanded(
                  child: OutlinedButton.icon(
                    onPressed: _savingDesign ? null : _chooseTemplate,
                    icon: const Icon(Icons.dashboard_customize_outlined),
                    label: Text(
                      promotionArtworkTemplateById(_design.templateId).name,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                    ),
                  ),
                ),
                const SizedBox(width: AppAppearance.layoutSize8),
                OutlinedButton.icon(
                  onPressed: _savingDesign ? null : _chooseColors,
                  icon: const Icon(Icons.palette_outlined),
                  label: const Text('Cores'),
                ),
              ],
            ),
          ),
          Expanded(
            child: LayoutBuilder(
              builder: (context, constraints) {
                final width = math
                    .min(
                      constraints.maxWidth,
                      constraints.maxHeight * aspectRatio,
                    )
                    .toDouble();
                return Center(
                  child: SizedBox(
                    key: const ValueKey('promotion-artwork-preview-size'),
                    width: width,
                    height: width / aspectRatio,
                    child: RepaintBoundary(
                      key: _artworkKey,
                      child: _PromotionArtworkCard(
                        store: widget.store,
                        product: widget.product,
                        promotion: widget.promotion,
                        aspectRatio: aspectRatio,
                        design: _design,
                      ),
                    ),
                  ),
                );
              },
            ),
          ),
        ],
      ),
      bottomNavigationBar: SafeArea(
        top: false,
        child: Padding(
          padding: const EdgeInsets.fromLTRB(
            AppAppearance.spacing16,
            AppAppearance.spacing8,
            AppAppearance.spacing16,
            AppAppearance.spacing16,
          ),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              if (_hasUnsavedDesign)
                FilledButton.tonalIcon(
                  onPressed: _savingDesign ? null : _saveDesign,
                  icon: _savingDesign
                      ? const SizedBox(
                          width: AppAppearance.layoutSize18,
                          height: AppAppearance.layoutSize18,
                          child: CircularProgressIndicator(
                            strokeWidth: AppAppearance.layoutSize2,
                          ),
                        )
                      : const Icon(Icons.save_outlined),
                  label: Text(
                    _savingDesign
                        ? 'Salvando personalização...'
                        : 'Salvar modelo e cores',
                  ),
                ),
              const SizedBox(height: AppAppearance.layoutSize8),
              Builder(
                builder: (shareContext) => FilledButton.icon(
                  onPressed: _sharing || _savingDesign || _hasUnsavedDesign
                      ? null
                      : () => _shareArtwork(shareContext),
                  icon: _sharing
                      ? const SizedBox(
                          width: AppAppearance.layoutSize18,
                          height: AppAppearance.layoutSize18,
                          child: CircularProgressIndicator(
                            strokeWidth: AppAppearance.layoutSize2,
                          ),
                        )
                      : const Icon(Icons.share_rounded),
                  label: Text(
                    _sharing ? 'Preparando arte...' : 'Compartilhar ou salvar',
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _PromotionArtworkCard extends StatelessWidget {
  const _PromotionArtworkCard({
    required this.store,
    required this.product,
    required this.promotion,
    required this.aspectRatio,
    required this.design,
  });

  final StoreData store;
  final StoreProduct product;
  final StorePromotion promotion;
  final double aspectRatio;
  final PromotionArtworkDesign design;

  @override
  Widget build(BuildContext context) {
    return LayoutBuilder(
      builder: (context, constraints) {
        final scale = (constraints.maxWidth / 360).clamp(0.78, 1.2).toDouble();
        final accent = design.colorFor(PromotionArtworkColorRole.accent);
        final background = design.colorFor(
          PromotionArtworkColorRole.background,
        );
        final text = design.colorFor(PromotionArtworkColorRole.text);
        final discount = design.colorFor(PromotionArtworkColorRole.discount);
        final button = design.colorFor(PromotionArtworkColorRole.button);
        final offer = design.colorFor(PromotionArtworkColorRole.offer);
        final template = promotionArtworkTemplateById(design.templateId);
        final family = template.layout ~/ 4;
        final variant = template.layout % 4;
        final priceAfterDiscount = _discountedPriceCents(
          product.priceCents,
          promotion,
        );
        final storeUrl =
            '${ApiConfig.publicWebBaseUrl}/${Uri.encodeComponent(store.slug)}';
        return ClipRRect(
          borderRadius: BorderRadius.circular(
            AppAppearance.radiusDialog * scale,
          ),
          child: DecoratedBox(
            decoration: BoxDecoration(
              color: background,
              border: Border.all(
                color: accent.withValues(alpha: family == 4 ? 0.55 : 0.16),
                width: family == 4 ? 3 * scale : 1,
              ),
            ),
            child: Stack(
              children: [
                Positioned(
                  top: -constraints.maxWidth * 0.18,
                  right: -constraints.maxWidth * 0.08,
                  child: Container(
                    width: constraints.maxWidth * 0.52,
                    height: constraints.maxWidth * 0.52,
                    decoration: BoxDecoration(
                      color: accent.withValues(
                        alpha: family == 3 ? 0.17 : 0.07,
                      ),
                      shape: BoxShape.circle,
                    ),
                  ),
                ),
                Padding(
                  padding: EdgeInsets.all(AppAppearance.spacing20 * scale),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      Row(
                        children: [
                          Icon(
                            Icons.storefront_rounded,
                            color: accent,
                            size: AppAppearance.layoutSize20 * scale,
                          ),
                          SizedBox(width: AppAppearance.layoutSize7 * scale),
                          Expanded(
                            child: Text(
                              store.name,
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: TextStyle(
                                color: text,
                                fontSize:
                                    AppAppearance.fontSizeBodyCompact * scale,
                                fontWeight: AppAppearance.fontWeightExtraBold,
                              ),
                            ),
                          ),
                          SizedBox(width: AppAppearance.layoutSize6 * scale),
                          Container(
                            key: const ValueKey('promotion-artwork-offer'),
                            padding: EdgeInsets.symmetric(
                              horizontal: AppAppearance.spacing9 * scale,
                              vertical: AppAppearance.spacing5 * scale,
                            ),
                            decoration: BoxDecoration(
                              color: offer,
                              borderRadius: BorderRadius.circular(
                                (variant == AppAppearance.radiusMinimal
                                        ? AppAppearance.radiusDialog
                                        : AppAppearance.radiusTight) *
                                    scale,
                              ),
                              border: variant == 2
                                  ? Border.all(
                                      color: AppAppearance.colorFF493800,
                                      width: scale,
                                    )
                                  : null,
                            ),
                            child: Text(
                              'OFERTA',
                              style: TextStyle(
                                color: AppAppearance.colorFF352900,
                                fontSize: AppAppearance.fontSizeMicro * scale,
                                fontWeight: AppAppearance.fontWeightBlack,
                                letterSpacing: AppAppearance.letterSpacing0_8,
                              ),
                            ),
                          ),
                        ],
                      ),
                      SizedBox(height: AppAppearance.layoutSize8 * scale),
                      Expanded(
                        child: _buildArtworkLayout(
                          family: family,
                          variant: variant,
                          scale: scale,
                          maxWidth: constraints.maxWidth,
                          textColor: text,
                          accentColor: accent,
                          backgroundColor: background,
                        ),
                      ),
                      SizedBox(height: AppAppearance.layoutSize8 * scale),
                      Container(
                        key: const ValueKey(
                          'promotion-artwork-discount-background',
                        ),
                        padding: EdgeInsets.symmetric(
                          horizontal: AppAppearance.spacing12 * scale,
                          vertical: AppAppearance.spacing8 * scale,
                        ),
                        decoration: BoxDecoration(
                          color: background,
                          borderRadius: BorderRadius.circular(
                            (family == AppAppearance.radiusMicro
                                    ? AppAppearance.radiusTightest
                                    : AppAppearance.radiusCardSmall) *
                                scale,
                          ),
                          border: Border.all(
                            color: accent.withValues(alpha: 0.2),
                          ),
                        ),
                        child: Row(
                          children: [
                            Expanded(
                              child: Text(
                                _discountLabel(promotion),
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: TextStyle(
                                  color: discount,
                                  fontSize: AppAppearance.fontSize23 * scale,
                                  fontWeight: AppAppearance.fontWeightBlack,
                                ),
                              ),
                            ),
                            SizedBox(width: AppAppearance.layoutSize8 * scale),
                            Column(
                              crossAxisAlignment: CrossAxisAlignment.end,
                              children: [
                                Text(
                                  'DE ${NumberFormat.simpleCurrency(name: 'BRL').format(product.priceCents / 100)}',
                                  style: TextStyle(
                                    color: text.withValues(alpha: 0.68),
                                    fontSize:
                                        AppAppearance.fontSizeMicroSmall *
                                        scale,
                                    decoration:
                                        AppAppearance.textDecorationLineThrough,
                                  ),
                                ),
                                Text(
                                  NumberFormat.simpleCurrency(
                                    name: 'BRL',
                                  ).format(priceAfterDiscount / 100),
                                  style: TextStyle(
                                    color: text,
                                    fontSize:
                                        AppAppearance.fontSizeSmall * scale,
                                    fontWeight: AppAppearance.fontWeightBlack,
                                  ),
                                ),
                              ],
                            ),
                          ],
                        ),
                      ),
                      SizedBox(height: AppAppearance.layoutSize8 * scale),
                      Row(
                        children: [
                          Expanded(
                            child: Container(
                              key: const ValueKey('promotion-artwork-cta'),
                              alignment: Alignment.center,
                              padding: EdgeInsets.symmetric(
                                vertical: AppAppearance.spacing8 * scale,
                              ),
                              decoration: BoxDecoration(
                                color: button,
                                borderRadius: BorderRadius.circular(
                                  (family == AppAppearance.radiusThin
                                          ? AppAppearance.radiusThin
                                          : AppAppearance.radiusMedium) *
                                      scale,
                                ),
                              ),
                              child: Text(
                                'PEÇA AGORA',
                                maxLines: 1,
                                style: TextStyle(
                                  color: AppAppearance.paletteWhite,
                                  fontSize:
                                      AppAppearance.fontSizeCaption * scale,
                                  fontWeight: AppAppearance.fontWeightBlack,
                                  letterSpacing: AppAppearance.letterSpacing0_5,
                                ),
                              ),
                            ),
                          ),
                          SizedBox(width: AppAppearance.layoutSize10 * scale),
                          Expanded(
                            child: Text(
                              'Válida até ${DateFormat('dd/MM').format(promotion.endsAt ?? DateTime.now())}',
                              textAlign: TextAlign.end,
                              maxLines: 1,
                              style: TextStyle(
                                color: text.withValues(alpha: 0.76),
                                fontSize: AppAppearance.fontSizeMicro * scale,
                                fontWeight: AppAppearance.fontWeightSemiBold,
                              ),
                            ),
                          ),
                        ],
                      ),
                      SizedBox(height: AppAppearance.layoutSize5 * scale),
                      Text(
                        storeUrl,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        textAlign: TextAlign.center,
                        style: TextStyle(
                          color: text.withValues(alpha: 0.68),
                          fontSize: AppAppearance.fontSizeSmallest * scale,
                        ),
                      ),
                    ],
                  ),
                ),
              ],
            ),
          ),
        );
      },
    );
  }

  Widget _buildArtworkLayout({
    required int family,
    required int variant,
    required double scale,
    required double maxWidth,
    required Color textColor,
    required Color accentColor,
    required Color backgroundColor,
  }) {
    final centered = variant.isOdd;
    final imageSize = maxWidth * (family == 1 || variant == 3 ? 0.42 : 0.34);
    final productImage = RemoteSvgImage(
      assetPath: _illustrationAsset(product),
      fit: BoxFit.contain,
      width: imageSize,
      height: imageSize,
      key: const ValueKey('promotion-artwork-product-image'),
      semanticsLabel: 'Ilustração de ${product.name}',
    );
    final productCopy = Column(
      mainAxisAlignment: MainAxisAlignment.center,
      crossAxisAlignment: centered
          ? CrossAxisAlignment.center
          : CrossAxisAlignment.start,
      children: [
        Text(
          product.name,
          maxLines: 2,
          overflow: TextOverflow.ellipsis,
          textAlign: centered ? TextAlign.center : TextAlign.start,
          style: TextStyle(
            color: textColor,
            fontSize: (family == 2 ? 29 : 25) * scale,
            height: AppAppearance.layoutSize1_05,
            fontWeight: AppAppearance.fontWeightBlack,
          ),
        ),
        SizedBox(height: AppAppearance.layoutSize5 * scale),
        Text(
          promotion.name,
          maxLines: 2,
          overflow: TextOverflow.ellipsis,
          textAlign: centered ? TextAlign.center : TextAlign.start,
          style: TextStyle(
            color: textColor.withValues(alpha: 0.76),
            fontSize: AppAppearance.fontSizeCaption * scale,
            fontWeight: AppAppearance.fontWeightSemiBold,
          ),
        ),
      ],
    );
    switch (family) {
      case 0:
        final imageFirst = variant == 1 || variant == 3;
        return Row(
          children: [
            if (imageFirst) ...[
              Expanded(flex: 4, child: Center(child: productImage)),
              SizedBox(width: AppAppearance.layoutSize4 * scale),
            ],
            Expanded(flex: 6, child: productCopy),
            if (!imageFirst) ...[
              SizedBox(width: AppAppearance.layoutSize4 * scale),
              Expanded(flex: 4, child: Center(child: productImage)),
            ],
          ],
        );
      case 1:
        return Column(
          mainAxisAlignment: MainAxisAlignment.center,
          children: variant.isEven
              ? [
                  productImage,
                  SizedBox(height: AppAppearance.layoutSize4 * scale),
                  productCopy,
                ]
              : [
                  productCopy,
                  SizedBox(height: AppAppearance.layoutSize4 * scale),
                  productImage,
                ],
        );
      case 2:
        return Row(
          children: [
            Expanded(
              flex: variant < 2 ? 5 : 6,
              child: DecoratedBox(
                decoration: BoxDecoration(
                  color: accentColor.withValues(
                    alpha: variant == 2 ? 0.13 : 0.08,
                  ),
                  borderRadius: BorderRadius.circular(
                    (variant == AppAppearance.radiusExtraTight
                            ? AppAppearance.radiusMaximum
                            : AppAppearance.radiusLarge) *
                        scale,
                  ),
                ),
                child: Center(child: productImage),
              ),
            ),
            SizedBox(width: AppAppearance.layoutSize8 * scale),
            Expanded(flex: 5, child: productCopy),
          ],
        );
      case 3:
        return Column(
          crossAxisAlignment: centered
              ? CrossAxisAlignment.center
              : CrossAxisAlignment.start,
          children: [
            productCopy,
            Expanded(
              child: Align(
                alignment: variant.isEven
                    ? Alignment.center
                    : Alignment.centerRight,
                child: productImage,
              ),
            ),
          ],
        );
      case 4:
        return Row(
          children: [
            if (variant.isOdd) ...[
              Expanded(child: productCopy),
              SizedBox(width: AppAppearance.layoutSize4 * scale),
            ],
            Expanded(
              child: Container(
                alignment: Alignment.center,
                padding: EdgeInsets.all(
                  (variant == AppAppearance.spacing2
                          ? AppAppearance.spacing12
                          : AppAppearance.spacing4) *
                      scale,
                ),
                decoration: BoxDecoration(
                  color: variant == 2
                      ? accentColor.withValues(alpha: 0.1)
                      : backgroundColor,
                  borderRadius: BorderRadius.circular(
                    (variant == AppAppearance.radiusMicro
                            ? AppAppearance.radiusXLarge
                            : AppAppearance.radiusNone) *
                        scale,
                  ),
                ),
                child: productImage,
              ),
            ),
            if (variant.isEven) ...[
              SizedBox(width: AppAppearance.layoutSize4 * scale),
              Expanded(child: productCopy),
            ],
          ],
        );
      default:
        return Row(
          children: [
            Expanded(child: productCopy),
            productImage,
          ],
        );
    }
  }
}

String _illustrationAsset(StoreProduct product) {
  final description = '${product.name} ${product.category ?? ''}'
      .toLowerCase()
      .replaceAll(RegExp('[áàãâ]'), 'a')
      .replaceAll(RegExp('[éê]'), 'e')
      .replaceAll(RegExp('[í]'), 'i')
      .replaceAll(RegExp('[óôõ]'), 'o')
      .replaceAll(RegExp('[ú]'), 'u')
      .replaceAll('ç', 'c');
  final asset = _foodIllustrationName(description);
  return 'assets/fresh_buyer/category_fallbacks/$asset.svg';
}

String _foodIllustrationName(String description) {
  if (description.contains('pizza')) return 'pizza';
  if (description.contains('batata') || description.contains('frit')) {
    return 'fries';
  }
  if (description.contains('hamburg') || description.contains('burger')) {
    return 'burger';
  }
  if (description.contains('refrigerante') ||
      description.contains('suco') ||
      description.contains('bebida') ||
      description.contains('agua') ||
      description.contains('coca') ||
      description.contains('guarana')) {
    return 'drink';
  }
  if (description.contains('bolo') ||
      description.contains('doce') ||
      description.contains('sorvete') ||
      description.contains('sobremesa')) {
    return 'dessert';
  }
  if (description.contains('macarrao') || description.contains('massa')) {
    return 'pasta';
  }
  if (description.contains('farmacia') ||
      description.contains('medicamento') ||
      description.contains('remedio')) {
    return 'pharmacy';
  }
  if (description.contains('combo') || description.contains('lanche')) {
    return 'combo';
  }
  return 'generic';
}

int _discountedPriceCents(int priceCents, StorePromotion promotion) {
  final discountCents = promotion.discountType == 'PERCENT'
      ? priceCents * promotion.discountValue ~/ 100
      : promotion.discountValue;
  final discountedPrice = priceCents - discountCents;
  return discountedPrice < 0 ? 0 : discountedPrice;
}

String _discountLabel(StorePromotion promotion) =>
    promotion.discountType == 'PERCENT'
    ? '${promotion.discountValue}% OFF'
    : '${NumberFormat.simpleCurrency(name: 'BRL').format(promotion.discountValue / 100)} OFF';

String _artworkFileName(StoreData store, StorePromotion promotion) {
  final name = '${store.name}-${promotion.name}'
      .toLowerCase()
      .replaceAll(RegExp(r'[^a-z0-9]+'), '-')
      .replaceAll(RegExp(r'^-+|-+$'), '');
  return name.isEmpty ? 'movemais-promocao' : name;
}
