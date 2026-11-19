import 'package:flutter/material.dart';
import 'package:flowai/theme/app_appearance.dart';

class Skeleton extends StatelessWidget {
  const Skeleton({
    super.key,
    this.width,
    this.height,
    this.borderRadius,
    this.color,
    this.shimmer = true,
    this.backgroundColor,
  });

  final double? width;
  final double? height;
  final BorderRadius? borderRadius;
  final Color? color;
  final bool shimmer;
  final Color? backgroundColor;

  @override
  Widget build(BuildContext context) {
    final bg = color ?? AppAppearance.primary.withValues(alpha: 0.12);
    return Container(
      width: width,
      height: height,
      decoration: BoxDecoration(
        color: backgroundColor ?? bg,
        borderRadius: borderRadius,
      ),
      child: shimmer
          ? ShaderMask(
              blendMode: BlendMode.srcIn,
              shaderCallback: (bounds) => LinearGradient(
                begin: const Alignment(0.0, 0.2),
                end: const Alignment(0.0, 1.0),
                stops: const [0.0, 0.5, 1.0],
                colors: [
                  bg.withValues(alpha: 0.35),
                  bg.withValues(alpha: 0.9),
                  bg.withValues(alpha: 0.35),
                ],
              ).createShader(bounds),
            )
          : null,
    );
  }
}

class SkeletonText extends StatelessWidget {
  const SkeletonText({
    super.key,
    this.lineCount = 1,
    this.widthFactor = 0.7,
    this.height = 14,
    this.spacingVertical = 6,
    this.borderRadius,
  });

  final int lineCount;
  final double widthFactor;
  final double height;
  final double spacingVertical;
  final BorderRadius? borderRadius;

  @override
  Widget build(BuildContext context) {
    return Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.start,
      children: List.generate(
        lineCount,
        (i) => Padding(
          padding: const EdgeInsets.symmetric(vertical: 4),
          child: Skeleton(
            width: double.infinity,
            height: height,
            borderRadius:
                borderRadius ??
                const BorderRadius.horizontal(
                  left: Radius.circular(4),
                  right: Radius.circular(4),
                ),
          ),
        ),
      ),
    );
  }
}

class SkeletonImage extends StatelessWidget {
  const SkeletonImage({super.key, this.width, this.height, this.borderRadius});

  final double? width;
  final double? height;
  final BorderRadius? borderRadius;

  @override
  Widget build(BuildContext context) =>
      Skeleton(width: width, height: height, borderRadius: borderRadius);
}

class StoreListingCardSkeleton extends StatelessWidget {
  const StoreListingCardSkeleton({super.key});

  @override
  Widget build(BuildContext context) {
    return Card(
      margin: EdgeInsets.zero,
      color: AppAppearance.surface,
      clipBehavior: Clip.antiAlias,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(AppAppearance.radiusCardSmall),
        side: const BorderSide(color: AppAppearance.colorFFE7E3EB),
      ),
      child: Padding(
        padding: const EdgeInsets.all(AppAppearance.spacing9),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          mainAxisSize: MainAxisSize.min,
          children: [
            Skeleton(
              width: double.infinity,
              height: 20,
              borderRadius: BorderRadius.circular(AppAppearance.radiusSmall),
            ),
            const SizedBox(height: AppAppearance.layoutSize4),
            Skeleton(
              width: 80,
              height: 13,
              borderRadius: BorderRadius.circular(AppAppearance.radiusSmall),
            ),
            const SizedBox(height: AppAppearance.layoutSize4),
            Row(
              crossAxisAlignment: CrossAxisAlignment.center,
              children: [
                SkeletonImage(
                  width: AppAppearance.layoutSize68,
                  height: AppAppearance.layoutSize68,
                  borderRadius: BorderRadius.circular(
                    AppAppearance.radiusMedium,
                  ),
                ),
                const SizedBox(width: AppAppearance.layoutSize10),
                const Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Skeleton(
                        width: 50,
                        height: 12,
                        borderRadius: BorderRadius.all(
                          Radius.circular(AppAppearance.radiusSmall),
                        ),
                      ),
                      SizedBox(height: AppAppearance.layoutSize2),
                      Skeleton(
                        width: 60,
                        height: 12,
                        borderRadius: BorderRadius.all(
                          Radius.circular(AppAppearance.radiusSmall),
                        ),
                      ),
                      SizedBox(height: AppAppearance.layoutSize2),
                      Skeleton(
                        width: 50,
                        height: 10,
                        borderRadius: BorderRadius.all(
                          Radius.circular(AppAppearance.radiusSmall),
                        ),
                      ),
                      SizedBox(height: AppAppearance.layoutSize2),
                      Skeleton(
                        width: 40,
                        height: 10,
                        borderRadius: BorderRadius.all(
                          Radius.circular(AppAppearance.radiusSmall),
                        ),
                      ),
                      SizedBox(height: AppAppearance.layoutSize5),
                    ],
                  ),
                ),
              ],
            ),
          ],
        ),
      ),
    );
  }
}

class StoreListingCardSkeletonList extends StatelessWidget {
  const StoreListingCardSkeletonList({
    super.key,
    this.itemCount = 6,
    this.scrollDirection = Axis.vertical,
    this.itemWidth = 280,
    this.height = AppAppearance.layoutSize210,
    this.shrinkWrap = false,
  });

  final int itemCount;
  final Axis scrollDirection;
  final double itemWidth;
  final double height;
  final bool shrinkWrap;

  @override
  Widget build(BuildContext context) {
    final list = ListView.separated(
      scrollDirection: scrollDirection,
      shrinkWrap: shrinkWrap,
      physics: shrinkWrap ? const NeverScrollableScrollPhysics() : null,
      itemCount: itemCount,
      itemBuilder: (context, index) {
        final skeleton = StoreListingCardSkeleton(
          key: ValueKey('store-listing-skeleton-$index'),
        );
        if (scrollDirection == Axis.vertical) return skeleton;
        return SizedBox(width: itemWidth, height: height, child: skeleton);
      },
      separatorBuilder: (context, index) => SizedBox(
        height: scrollDirection == Axis.vertical ? 10 : 0,
        width: 10,
      ),
    );

    if (shrinkWrap && scrollDirection == Axis.vertical) return list;
    return SizedBox(height: height, child: list);
  }
}

class SliverStoreListingCardSkeletonList extends StatelessWidget {
  const SliverStoreListingCardSkeletonList({
    super.key,
    this.itemCount = 3,
    this.padding = const EdgeInsets.fromLTRB(20, 0, 20, 20),
  });

  final int itemCount;
  final EdgeInsets padding;

  @override
  Widget build(BuildContext context) => SliverPadding(
    padding: padding,
    sliver: SliverList.separated(
      itemCount: itemCount,
      itemBuilder: (context, index) => StoreListingCardSkeleton(
        key: ValueKey('store-sliver-skeleton-$index'),
      ),
      separatorBuilder: (context, index) =>
          const SizedBox(height: AppAppearance.layoutSize10),
    ),
  );
}

class ClientListCardSkeletonList extends StatelessWidget {
  const ClientListCardSkeletonList({super.key, this.itemCount = 3});

  final int itemCount;

  @override
  Widget build(BuildContext context) => Column(
    mainAxisSize: MainAxisSize.min,
    children: List.generate(
      itemCount,
      (index) => Padding(
        padding: EdgeInsets.only(
          bottom: index == itemCount - 1 ? 0 : AppAppearance.layoutSize10,
        ),
        child: Card(
          key: ValueKey('client-list-skeleton-$index'),
          margin: EdgeInsets.zero,
          child: Padding(
            padding: const EdgeInsets.all(AppAppearance.spacing12),
            child: Row(
              children: [
                SkeletonImage(
                  width: AppAppearance.layoutSize48,
                  height: AppAppearance.layoutSize48,
                  borderRadius: BorderRadius.circular(
                    AppAppearance.radiusMedium,
                  ),
                ),
                const SizedBox(width: AppAppearance.layoutSize12),
                const Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Skeleton(
                        width: double.infinity,
                        height: 14,
                        borderRadius: BorderRadius.all(
                          Radius.circular(AppAppearance.radiusSmall),
                        ),
                      ),
                      SizedBox(height: AppAppearance.layoutSize8),
                      Skeleton(
                        width: double.infinity,
                        height: 11,
                        borderRadius: BorderRadius.all(
                          Radius.circular(AppAppearance.radiusSmall),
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
    ),
  );
}

class ClientScreenSkeleton extends StatelessWidget {
  const ClientScreenSkeleton({super.key, this.itemCount = 3});

  final int itemCount;

  @override
  Widget build(BuildContext context) => ListView(
    padding: const EdgeInsets.all(AppAppearance.spacing20),
    children: [
      const Skeleton(
        width: 180,
        height: 22,
        borderRadius: BorderRadius.all(
          Radius.circular(AppAppearance.radiusSmall),
        ),
      ),
      const SizedBox(height: AppAppearance.layoutSize10),
      const Skeleton(
        width: 240,
        height: 14,
        borderRadius: BorderRadius.all(
          Radius.circular(AppAppearance.radiusSmall),
        ),
      ),
      const SizedBox(height: AppAppearance.layoutSize20),
      ClientListCardSkeletonList(itemCount: itemCount),
    ],
  );
}

class ProductCardSkeleton extends StatelessWidget {
  const ProductCardSkeleton({super.key});

  @override
  Widget build(BuildContext context) => Card(
    margin: EdgeInsets.zero,
    clipBehavior: Clip.antiAlias,
    shape: RoundedRectangleBorder(
      borderRadius: BorderRadius.circular(AppAppearance.radiusCardSmall),
      side: const BorderSide(color: AppAppearance.colorFFE7E3EB),
    ),
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        const AspectRatio(aspectRatio: 1.4, child: SkeletonImage()),
        const Padding(
          padding: EdgeInsets.fromLTRB(
            AppAppearance.spacing12,
            AppAppearance.spacing12,
            AppAppearance.spacing12,
            AppAppearance.spacing8,
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Skeleton(
                width: double.infinity,
                height: 14,
                borderRadius: BorderRadius.all(
                  Radius.circular(AppAppearance.radiusSmall),
                ),
              ),
              SizedBox(height: AppAppearance.layoutSize8),
              Skeleton(
                width: 90,
                height: 12,
                borderRadius: BorderRadius.all(
                  Radius.circular(AppAppearance.radiusSmall),
                ),
              ),
              SizedBox(height: AppAppearance.layoutSize10),
              Skeleton(
                width: 110,
                height: 18,
                borderRadius: BorderRadius.all(
                  Radius.circular(AppAppearance.radiusSmall),
                ),
              ),
            ],
          ),
        ),
      ],
    ),
  );
}

class SliverProductCardSkeletonGrid extends StatelessWidget {
  const SliverProductCardSkeletonGrid({
    super.key,
    required this.itemCount,
    this.padding = const EdgeInsets.fromLTRB(16, 8, 16, 20),
  });

  final int itemCount;
  final EdgeInsets padding;

  @override
  Widget build(BuildContext context) => SliverPadding(
    padding: padding,
    sliver: SliverLayoutBuilder(
      builder: (context, constraints) {
        const crossAxisSpacing = 16.0;
        final cardWidth = (constraints.crossAxisExtent - crossAxisSpacing) / 2;
        return SliverGrid(
          delegate: SliverChildBuilderDelegate(
            (context, index) => const ProductCardSkeleton(),
            childCount: itemCount,
          ),
          gridDelegate: SliverGridDelegateWithFixedCrossAxisCount(
            crossAxisCount: 2,
            crossAxisSpacing: crossAxisSpacing,
            mainAxisSpacing: 20,
            mainAxisExtent: (cardWidth / 1.4 + 210).clamp(320, 600).toDouble(),
          ),
        );
      },
    ),
  );
}
