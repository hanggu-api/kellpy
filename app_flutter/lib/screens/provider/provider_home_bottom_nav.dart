import 'package:flutter/material.dart';

import '../../theme/app_appearance.dart';
import '../../widgets/driver_navigation_bar.dart';
import 'provider_profile_visuals.dart';

class ProviderHomeBottomNav extends StatelessWidget {
  const ProviderHomeBottomNav({
    super.key,
    required this.selectedTab,
    required this.pointReady,
    required this.onHomeTap,
    required this.onSocialTap,
    required this.onProfileTap,
    required this.onChargeTap,
  });

  final int selectedTab;
  final bool pointReady;
  final VoidCallback onHomeTap;
  final VoidCallback onSocialTap;
  final VoidCallback onProfileTap;
  final VoidCallback onChargeTap;

  @override
  Widget build(BuildContext context) => DriverNavigationBar(
    destinations: [
      DriverNavigationDestination(
        label: 'Início',
        icon: Icons.map_outlined,
        iconWidget: const ProviderProfileIcon(
          key: ValueKey('provider-home-navigation-icon'),
          glyph: ProviderProfileGlyph.car,
          color: AppAppearance.providerNavigationInactiveIcon,
          size: 30,
        ),
        selected: selectedTab == 0,
        onTap: onHomeTap,
      ),
      DriverNavigationDestination(
        label: 'Cobrar',
        icon: Icons.point_of_sale_outlined,
        semanticLabel: pointReady
            ? 'Cobrar; maquininha pronta'
            : 'Cobrar; maquininha pendente',
        iconWidget: SizedBox(
          key: const ValueKey('provider-charge-navigation-container'),
          width: 38,
          height: 38,
          child: Stack(
            alignment: Alignment.center,
            children: [
              const ProviderProfileIcon(
                key: ValueKey('provider-charge-navigation-icon'),
                glyph: ProviderProfileGlyph.charge,
                color: AppAppearance.providerNavigationInactiveIcon,
                size: 23,
              ),
              if (pointReady)
                const Positioned(top: 1, right: 1, child: _ChargeReadyDot()),
            ],
          ),
        ),
        selectedColor: AppAppearance.providerProfileAccent,
        selected: selectedTab == 1,
        onTap: onChargeTap,
      ),
      DriverNavigationDestination(
        label: 'Perfil',
        icon: Icons.person_outline_rounded,
        iconWidget: const ProviderProfileIcon(
          key: ValueKey('provider-profile-navigation-icon'),
          glyph: ProviderProfileGlyph.profile,
          color: AppAppearance.providerNavigationInactiveIcon,
          size: 30,
        ),
        selectedColor: AppAppearance.providerProfileAccent,
        selected: selectedTab == 3,
        onTap: onProfileTap,
      ),
      DriverNavigationDestination(
        label: 'Rede',
        icon: Icons.people_outline_rounded,
        iconWidget: const ProviderProfileIcon(
          key: ValueKey('provider-network-navigation-icon'),
          glyph: ProviderProfileGlyph.network,
          color: AppAppearance.providerNavigationInactiveIcon,
          size: 25,
        ),
        selectedColor: AppAppearance.providerProfileAccent,
        selected: selectedTab == 4,
        onTap: onSocialTap,
      ),
    ],
    padding: const EdgeInsets.symmetric(
      horizontal: AppAppearance.spacing12,
      vertical: AppAppearance.spacing8,
    ),
  );
}

class _ChargeReadyDot extends StatelessWidget {
  const _ChargeReadyDot();

  @override
  Widget build(BuildContext context) => Container(
    key: const ValueKey('provider-charge-ready-indicator'),
    width: 9,
    height: 9,
    decoration: BoxDecoration(
      color: AppAppearance.positive,
      shape: BoxShape.circle,
      border: Border.all(
        color: Theme.of(context).colorScheme.surface,
        width: 1.5,
      ),
    ),
  );
}
