import 'package:flutter/material.dart';
import '../theme/app_appearance.dart';

import '../utils/avatar_image.dart';
import '../theme/brand_theme.dart';
import '../theme/provider_theme.dart';

class OfferPassengerSummary extends StatelessWidget {
  final Map<String, dynamic> passenger;
  final bool compact;
  final double avatarRadius;
  final ValueChanged<ImageProvider<Object>>? onAvatarTap;
  final ImageProvider<Object>? fallbackAvatar;

  const OfferPassengerSummary({
    super.key,
    required this.passenger,
    this.compact = false,
    this.avatarRadius = 32,
    this.onAvatarTap,
    this.fallbackAvatar,
  });

  @override
  Widget build(BuildContext context) {
    final providerTokens = Theme.of(context).extension<ProviderThemeTokens>();
    final name =
        passenger['name'] is String &&
            (passenger['name'] as String).trim().isNotEmpty
        ? (passenger['name'] as String).trim()
        : 'Passageiro';
    final avatar =
        avatarImageProvider(
          passenger['avatarUrl'] is String
              ? passenger['avatarUrl'] as String
              : null,
        ) ??
        fallbackAvatar;
    final completedTrips = _integer(passenger['completedTrips']) ?? 0;
    final rating = _number(passenger['ratingAvg']);
    final ratingCount = _integer(passenger['ratingCount']) ?? 0;
    final registeredAt = DateTime.tryParse(
      '${passenger['createdAt'] ?? ''}',
    )?.toLocal();
    final registrationDate = registeredAt == null
        ? 'Data de cadastro indisponível'
        : 'No app desde ${_formatDate(registeredAt)}';

    if (compact) {
      final canOpenAvatar = avatar != null && onAvatarTap != null;
      final fallback = Icon(
        Icons.person_rounded,
        color: BrandColors.primary,
        size: AppAppearance.layoutSize48,
      );
      return Row(
        children: [
          Semantics(
            key: const ValueKey('passenger-profile-photo'),
            button: canOpenAvatar,
            label: avatar == null
                ? 'Foto de $name indisponível'
                : canOpenAvatar
                ? 'Ver foto de $name'
                : 'Foto de $name',
            onTap: canOpenAvatar ? () => onAvatarTap!(avatar) : null,
            child: ExcludeSemantics(
              child: Material(
                color: BrandColors.primary.withValues(alpha: 0.12),
                shape: const CircleBorder(),
                clipBehavior: Clip.antiAlias,
                child: InkWell(
                  customBorder: const CircleBorder(),
                  onTap: canOpenAvatar ? () => onAvatarTap!(avatar) : null,
                  child: SizedBox(
                    width: avatarRadius * 2,
                    height: avatarRadius * 2,
                    child: avatar == null
                        ? fallback
                        : Image(
                            image: avatar,
                            fit: BoxFit.cover,
                            errorBuilder: (_, _, _) => fallback,
                          ),
                  ),
                ),
              ),
            ),
          ),
          const SizedBox(width: AppAppearance.layoutSize10),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  name,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    color: providerTokens?.ink ?? BrandColors.ink,
                    fontSize: AppAppearance.fontSizeBody,
                    fontWeight: AppAppearance.fontWeightBlack,
                  ),
                ),
                const SizedBox(height: AppAppearance.layoutSize3),
                Wrap(
                  spacing: 12,
                  runSpacing: 2,
                  children: [
                    _PassengerStat(
                      icon: Icons.directions_car_outlined,
                      label:
                          '$completedTrips ${completedTrips == 1 ? 'viagem' : 'viagens'}',
                    ),
                    if (rating != null && ratingCount > 0)
                      _PassengerStat(
                        icon: Icons.star_rounded,
                        label: rating.toStringAsFixed(1).replaceAll('.', ','),
                        iconColor: AppAppearance.rideRatingStar,
                      )
                    else
                      const _PassengerStat(
                        icon: Icons.star_outline_rounded,
                        label: 'Sem avaliações',
                      ),
                  ],
                ),
              ],
            ),
          ),
        ],
      );
    }

    return Container(
      padding: const EdgeInsets.all(AppAppearance.spacing12),
      decoration: BoxDecoration(
        color:
            providerTokens?.surface ?? AppAppearance.rideSummaryProviderSurface,
        borderRadius: BorderRadius.circular(
          providerTokens?.cardRadius ?? AppAppearance.radiusCardSmall,
        ),
      ),
      child: Row(
        children: [
          CircleAvatar(
            radius: 22,
            backgroundImage: avatar,
            child: avatar == null ? const Icon(Icons.person_rounded) : null,
          ),
          const SizedBox(width: AppAppearance.layoutSize12),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  name,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    color: providerTokens?.ink ?? BrandColors.ink,
                    fontSize: AppAppearance.fontSizeBodyLarge,
                    fontWeight: AppAppearance.fontWeightExtraBold,
                  ),
                ),
                const SizedBox(height: AppAppearance.layoutSize3),
                Wrap(
                  spacing: 12,
                  runSpacing: 2,
                  children: [
                    _PassengerStat(
                      icon: Icons.directions_car_outlined,
                      label:
                          '$completedTrips ${completedTrips == 1 ? 'viagem' : 'viagens'}',
                    ),
                    if (rating != null && ratingCount > 0)
                      _PassengerStat(
                        icon: Icons.star_rounded,
                        label:
                            '${rating.toStringAsFixed(1).replaceAll('.', ',')} ($ratingCount)',
                        iconColor: DriverColors.warning,
                      )
                    else
                      const _PassengerStat(
                        icon: Icons.star_outline_rounded,
                        label: 'Sem avaliações',
                      ),
                  ],
                ),
                const SizedBox(height: AppAppearance.layoutSize3),
                Text(
                  registrationDate,
                  style: TextStyle(
                    color: providerTokens?.muted ?? BrandColors.muted,
                    fontSize: AppAppearance.fontSizeCaption,
                  ),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }

  static int? _integer(dynamic value) {
    if (value is int) return value;
    if (value is num) return value.toInt();
    return value is String ? int.tryParse(value) : null;
  }

  static double? _number(dynamic value) {
    if (value is num) return value.toDouble();
    return value is String
        ? double.tryParse(value.trim().replaceAll(',', '.'))
        : null;
  }

  static String _formatDate(DateTime date) =>
      '${date.day.toString().padLeft(2, '0')}/'
      '${date.month.toString().padLeft(2, '0')}/${date.year}';
}

class _PassengerStat extends StatelessWidget {
  final IconData icon;
  final String label;
  final Color iconColor;

  const _PassengerStat({
    required this.icon,
    required this.label,
    this.iconColor = BrandColors.muted,
  });

  @override
  Widget build(BuildContext context) {
    final providerTokens = Theme.of(context).extension<ProviderThemeTokens>();
    return Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        Icon(icon, size: AppAppearance.layoutSize16, color: iconColor),
        const SizedBox(width: AppAppearance.layoutSize3),
        Text(
          label,
          style: TextStyle(
            color: providerTokens?.ink ?? BrandColors.ink,
            fontSize: AppAppearance.fontSizeCaption,
            fontWeight: AppAppearance.fontWeightSemiBold,
          ),
        ),
      ],
    );
  }
}
