import 'package:flutter/material.dart';

import '../theme/app_appearance.dart';
import '../theme/brand_theme.dart';

class RideProgressMetric {
  const RideProgressMetric({
    required this.icon,
    required this.label,
    required this.value,
  });

  final IconData icon;
  final String label;
  final String value;
}

class RideProgressCard extends StatelessWidget {
  const RideProgressCard({
    super.key,
    required this.title,
    required this.description,
    required this.icon,
    required this.accent,
    this.metrics = const [],
    this.vehicleLabel,
    this.fareAmount,
    this.titleOnly = false,
    this.cardKey,
    this.titleKey,
  });

  final String title;
  final String description;
  final IconData icon;
  final Color accent;
  final List<RideProgressMetric> metrics;
  final String? vehicleLabel;
  final double? fareAmount;
  final bool titleOnly;
  final Key? cardKey;
  final Key? titleKey;

  @override
  Widget build(BuildContext context) {
    if (titleOnly && metrics.isEmpty) {
      return Semantics(
        container: true,
        label: title,
        child: Text(
          title,
          key: titleKey,
          style: const TextStyle(
            color: BrandColors.ink,
            fontSize: AppAppearance.fontSizeBodyLarge,
            fontWeight: AppAppearance.fontWeightBlack,
            height: 1.2,
          ),
        ),
      );
    }

    if (titleOnly) {
      final compactLabel = [
        title,
        description,
        ...metrics.map((metric) => '${metric.label}: ${metric.value}'),
      ].join('. ');
      return Semantics(
        container: true,
        label: compactLabel,
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.center,
          children: [
            Expanded(
              flex: 2,
              child: Text(
                title,
                key: titleKey,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: const TextStyle(
                  color: BrandColors.ink,
                  fontSize: AppAppearance.fontSizeBodyLarge,
                  fontWeight: AppAppearance.fontWeightBlack,
                  height: 1.2,
                ),
              ),
            ),
            for (final metric in metrics)
              Expanded(
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Text(
                      metric.value,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      textAlign: TextAlign.center,
                      style: const TextStyle(
                        color: BrandColors.ink,
                        fontSize: AppAppearance.fontSizeSmall,
                        fontWeight: AppAppearance.fontWeightBlack,
                      ),
                    ),
                    Text(
                      metric.label,
                      maxLines: 2,
                      overflow: TextOverflow.ellipsis,
                      textAlign: TextAlign.center,
                      style: const TextStyle(
                        color: BrandColors.muted,
                        fontSize: AppAppearance.fontSizeMicro,
                      ),
                    ),
                  ],
                ),
              ),
          ],
        ),
      );
    }

    return Semantics(
      container: true,
      label: '$title. $description',
      child: Container(
        key: cardKey,
        width: double.infinity,
        padding: const EdgeInsets.all(AppAppearance.spacing16),
        decoration: BoxDecoration(
          color: AppAppearance.rideSummarySurface,
          borderRadius: BorderRadius.circular(AppAppearance.radiusXLarge),
          border: Border.all(color: AppAppearance.inputBorder),
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            if (vehicleLabel != null || fareAmount != null) ...[
              Row(
                children: [
                  if (vehicleLabel != null)
                    Expanded(
                      child: Text(
                        vehicleLabel!,
                        style: const TextStyle(
                          color: BrandColors.muted,
                          fontSize: AppAppearance.fontSizeSmall,
                          fontWeight: AppAppearance.fontWeightExtraBold,
                        ),
                      ),
                    ),
                  if (fareAmount != null)
                    Text(
                      _formatCurrency(fareAmount!),
                      style: const TextStyle(
                        color: BrandColors.ink,
                        fontSize: AppAppearance.fontSizeBodyLarge,
                        fontWeight: AppAppearance.fontWeightBlack,
                      ),
                    ),
                ],
              ),
              const SizedBox(height: AppAppearance.spacing14),
            ],
            Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                SizedBox(
                  width: 44,
                  height: 44,
                  child: Icon(
                    icon,
                    color: accent,
                    size: AppAppearance.iconMedium,
                  ),
                ),
                const SizedBox(width: AppAppearance.spacing12),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        title,
                        key: titleKey,
                        style: const TextStyle(
                          color: BrandColors.ink,
                          fontSize: AppAppearance.fontSizeBodyLarge,
                          fontWeight: AppAppearance.fontWeightBlack,
                          height: 1.2,
                        ),
                      ),
                      const SizedBox(height: AppAppearance.spacing4),
                      Text(
                        description,
                        style: const TextStyle(
                          color: BrandColors.muted,
                          fontSize: AppAppearance.fontSizeSmall,
                          height: 1.35,
                        ),
                      ),
                    ],
                  ),
                ),
              ],
            ),
            if (metrics.isNotEmpty) ...[
              const SizedBox(height: AppAppearance.spacing16),
              Row(children: metrics.map(_metric).toList(growable: false)),
            ],
          ],
        ),
      ),
    );
  }

  Widget _metric(RideProgressMetric metric) => Expanded(
    child: Column(
      children: [
        Icon(
          metric.icon,
          size: AppAppearance.iconSmall,
          color: BrandColors.primary,
        ),
        const SizedBox(height: AppAppearance.spacing4),
        Text(
          metric.value,
          maxLines: 1,
          overflow: TextOverflow.ellipsis,
          style: const TextStyle(
            color: BrandColors.ink,
            fontSize: AppAppearance.fontSizeSmall,
            fontWeight: AppAppearance.fontWeightBlack,
          ),
        ),
        Text(
          metric.label,
          maxLines: 2,
          overflow: TextOverflow.ellipsis,
          textAlign: TextAlign.center,
          style: const TextStyle(
            color: BrandColors.muted,
            fontSize: AppAppearance.fontSizeMicro,
          ),
        ),
      ],
    ),
  );

  static String _formatCurrency(double amount) =>
      'R\$ ${amount.toStringAsFixed(2).replaceAll('.', ',')}';
}
