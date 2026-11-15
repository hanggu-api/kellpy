import 'package:flutter/material.dart';
import '../../theme/app_appearance.dart';

import '../../theme/provider_theme.dart';
import '../../widgets/payment_method_info.dart';
import '../../widgets/driver_navigation_bar.dart';

class ProviderHomeBottomNav extends StatelessWidget {
  const ProviderHomeBottomNav({
    super.key,
    required this.selectedTab,
    required this.pointSelected,
    required this.pointLoading,
    required this.pointReady,
    required this.pointConnected,
    required this.pointError,
    required this.pointMessage,
    required this.onRadarTap,
    required this.onPointChargeTap,
    required this.onNetworkTap,
    required this.onSettingsTap,
  });

  final int selectedTab;
  final bool pointSelected;
  final bool pointLoading;
  final bool pointReady;
  final bool pointConnected;
  final String? pointError;
  final String pointMessage;
  final VoidCallback onRadarTap;
  final VoidCallback onPointChargeTap;
  final VoidCallback onNetworkTap;
  final VoidCallback onSettingsTap;

  @override
  Widget build(BuildContext context) {
    final pointStatusColor = pointLoading
        ? DriverColors.muted
        : pointReady
        ? DriverColors.positive
        : pointConnected && pointError == null
        ? DriverColors.warning
        : DriverColors.error;
    final pointStatusIcon = pointLoading
        ? null
        : pointReady
        ? Icons.check_circle
        : pointConnected && pointError == null
        ? Icons.warning_rounded
        : Icons.error;
    final pointStatusLabel = pointLoading
        ? 'Verificando maquininha Point'
        : pointReady
        ? 'Maquininha Point pronta para cobrar'
        : 'Maquininha Point com pendência: $pointMessage';

    return DriverNavigationBar(
      destinations: [
        DriverNavigationDestination(
          label: 'Radar',
          icon: Icons.radar,
          selected: selectedTab == 0,
          onTap: onRadarTap,
          flex: 4,
        ),
        DriverNavigationDestination(
          label: 'Cobrar',
          icon: Icons.point_of_sale,
          selected: pointSelected,
          onTap: onPointChargeTap,
          semanticLabel: pointStatusLabel,
          semanticHint: 'Abre a cobrança avulsa na maquininha Point',
          flex: 5,
          customChild: Semantics(
            button: true,
            label: pointStatusLabel,
            hint: 'Abre a cobrança avulsa na maquininha Point',
            child: Material(
              key: const ValueKey('point-charge-nav-button'),
              color: pointSelected
                  ? DriverColors.primary
                  : AppAppearance.paletteTransparent,
              borderRadius: BorderRadius.circular(AppAppearance.radiusPill),
              child: InkWell(
                borderRadius: BorderRadius.circular(AppAppearance.radiusPill),
                onTap: onPointChargeTap,
                child: SizedBox(
                  width: AppAppearance.driverNavigationPointWidth,
                  height: AppAppearance.driverNavigationPointHeight,
                  child: Column(
                    mainAxisAlignment: MainAxisAlignment.center,
                    children: [
                      SizedBox(
                        width: AppAppearance.driverNavigationMachineWidth,
                        height: AppAppearance.driverNavigationMachineHeight,
                        child: Stack(
                          alignment: Alignment.center,
                          clipBehavior: Clip.none,
                          children: [
                            AnimatedOpacity(
                              duration: const Duration(milliseconds: 180),
                              opacity: pointReady ? 1 : 0.5,
                              child: PaymentMachineIcon(
                                color: pointSelected
                                    ? AppAppearance.background
                                    : DriverColors.primary,
                                size: AppAppearance.driverNavigationMachineSize,
                              ),
                            ),
                            Positioned(
                              right: AppAppearance.driverNavigationStatusRight,
                              bottom:
                                  AppAppearance.driverNavigationStatusBottom,
                              child: Container(
                                width: AppAppearance.driverNavigationStatusSize,
                                height:
                                    AppAppearance.driverNavigationStatusSize,
                                decoration: const BoxDecoration(
                                  color: AppAppearance.background,
                                  shape: BoxShape.circle,
                                ),
                                alignment: Alignment.center,
                                child: pointLoading
                                    ? const SizedBox(
                                        width: AppAppearance
                                            .driverNavigationStatusProgressSize,
                                        height: AppAppearance
                                            .driverNavigationStatusProgressSize,
                                        child: CircularProgressIndicator(
                                          strokeWidth: AppAppearance
                                              .driverNavigationStatusProgressStroke,
                                        ),
                                      )
                                    : Icon(
                                        pointStatusIcon,
                                        size: AppAppearance
                                            .driverNavigationStatusIconSize,
                                        color: pointStatusColor,
                                      ),
                              ),
                            ),
                          ],
                        ),
                      ),
                      const SizedBox(
                        height: AppAppearance.driverNavigationPointLabelGap,
                      ),
                      Text(
                        'Cobrar',
                        maxLines: 1,
                        textAlign: TextAlign.center,
                        style: TextStyle(
                          fontSize: AppAppearance.fontSizeMicro,
                          fontWeight: AppAppearance.fontWeightBold,
                          color: pointSelected
                              ? AppAppearance.background
                              : DriverColors.muted,
                        ),
                      ),
                    ],
                  ),
                ),
              ),
            ),
          ),
        ),
        DriverNavigationDestination(
          label: 'Rede',
          icon: Icons.groups_rounded,
          selected: selectedTab == 4,
          onTap: onNetworkTap,
          flex: 4,
        ),
        DriverNavigationDestination(
          label: 'Ajustes',
          icon: Icons.tune,
          selected: selectedTab == 3,
          onTap: onSettingsTap,
          flex: 4,
        ),
      ],
    );
  }
}
