import 'package:flutter/material.dart';

import '../../theme/app_appearance.dart';
import '../../widgets/driver_navigation_bar.dart';

class ProviderHomeBottomNav extends StatelessWidget {
  const ProviderHomeBottomNav({
    super.key,
    required this.selectedTab,
    required this.onHomeTap,
    required this.onRidesTap,
    required this.onEarningsTap,
    required this.onProfileTap,
  });

  final int selectedTab;
  final VoidCallback onHomeTap;
  final VoidCallback onRidesTap;
  final VoidCallback onEarningsTap;
  final VoidCallback onProfileTap;

  @override
  Widget build(BuildContext context) => DriverNavigationBar(
    destinations: [
      DriverNavigationDestination(
        label: 'Início',
        icon: Icons.map_outlined,
        selected: selectedTab == 0,
        onTap: onHomeTap,
      ),
      DriverNavigationDestination(
        label: 'Corridas',
        icon: Icons.route_outlined,
        selected: selectedTab == 2,
        onTap: onRidesTap,
      ),
      DriverNavigationDestination(
        label: 'Ganhos',
        icon: Icons.account_balance_wallet_outlined,
        selected: selectedTab == 1,
        onTap: onEarningsTap,
      ),
      DriverNavigationDestination(
        label: 'Perfil',
        icon: Icons.person_outline_rounded,
        selected: selectedTab == 3,
        onTap: onProfileTap,
      ),
    ],
    padding: const EdgeInsets.symmetric(
      horizontal: AppAppearance.spacing12,
      vertical: AppAppearance.spacing8,
    ),
  );
}
