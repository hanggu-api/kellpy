import 'package:flutter/material.dart';

import '../../theme/brand_theme.dart';
import '../../widgets/payment_method_info.dart';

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
  final VoidCallback onSettingsTap;

  @override
  Widget build(BuildContext context) {
    final pointStatusColor = pointLoading
        ? BrandColors.muted
        : pointReady
        ? BrandColors.positive
        : pointConnected && pointError == null
        ? BrandColors.warning
        : BrandColors.error;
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

    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(999),
        boxShadow: const [
          BoxShadow(
            color: Color(0x1F000000),
            blurRadius: 24,
            offset: Offset(0, 10),
          ),
        ],
      ),
      child: Row(
        children: [
          Expanded(
            flex: 4,
            child: _NavigationItem(
              label: 'Radar',
              icon: Icons.radar,
              selected: selectedTab == 0,
              onTap: onRadarTap,
            ),
          ),
          Expanded(
            flex: 5,
            child: Semantics(
              button: true,
              label: pointStatusLabel,
              hint: 'Abre a cobrança avulsa na maquininha Point',
              child: Material(
                key: const ValueKey('point-charge-nav-button'),
                color: pointSelected ? Colors.black : Colors.transparent,
                borderRadius: BorderRadius.circular(18),
                child: InkWell(
                  borderRadius: BorderRadius.circular(18),
                  onTap: onPointChargeTap,
                  child: SizedBox(
                    width: 110,
                    height: 66,
                    child: Stack(
                      clipBehavior: Clip.none,
                      alignment: Alignment.center,
                      children: [
                        Positioned(
                          top: -12,
                          left: 0,
                          right: 0,
                          height: 48,
                          child: Stack(
                            alignment: Alignment.center,
                            clipBehavior: Clip.none,
                            children: [
                              AnimatedOpacity(
                                duration: const Duration(milliseconds: 180),
                                opacity: pointReady ? 1 : 0.5,
                                child: PaymentMachineIcon(
                                  color: pointSelected
                                      ? Colors.white
                                      : BrandColors.primary,
                                  size: 45,
                                ),
                              ),
                              Positioned(
                                right: 22,
                                bottom: 0,
                                child: Container(
                                  width: 20,
                                  height: 20,
                                  decoration: const BoxDecoration(
                                    color: Colors.white,
                                    shape: BoxShape.circle,
                                  ),
                                  alignment: Alignment.center,
                                  child: pointLoading
                                      ? const SizedBox(
                                          width: 14,
                                          height: 14,
                                          child: CircularProgressIndicator(
                                            strokeWidth: 2,
                                          ),
                                        )
                                      : Icon(
                                          pointStatusIcon,
                                          size: 13,
                                          color: pointStatusColor,
                                        ),
                                ),
                              ),
                            ],
                          ),
                        ),
                        Positioned(
                          left: 0,
                          right: 0,
                          bottom: 0,
                          child: Text(
                            'Cobrar',
                            maxLines: 1,
                            textAlign: TextAlign.center,
                            style: TextStyle(
                              fontSize: 16.5,
                              fontWeight: FontWeight.w800,
                              color: pointSelected
                                  ? Colors.white
                                  : pointReady
                                  ? BrandColors.primary
                                  : BrandColors.muted,
                            ),
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
              ),
            ),
          ),
          Expanded(
            flex: 4,
            child: _NavigationItem(
              label: 'Ajustes',
              icon: Icons.tune,
              selected: selectedTab == 3,
              onTap: onSettingsTap,
            ),
          ),
        ],
      ),
    );
  }
}

class _NavigationItem extends StatelessWidget {
  const _NavigationItem({
    required this.label,
    required this.icon,
    required this.selected,
    required this.onTap,
  });

  final String label;
  final IconData icon;
  final bool selected;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return Material(
      color: Colors.transparent,
      child: InkWell(
        borderRadius: BorderRadius.circular(999),
        onTap: onTap,
        child: Padding(
          padding: const EdgeInsets.symmetric(vertical: 2),
          child: Semantics(
            button: true,
            selected: selected,
            label: label,
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                AnimatedContainer(
                  duration: const Duration(milliseconds: 220),
                  curve: Curves.easeOut,
                  width: 48,
                  height: 48,
                  alignment: Alignment.center,
                  decoration: BoxDecoration(
                    color: selected ? Colors.black : Colors.transparent,
                    shape: BoxShape.circle,
                  ),
                  child: Icon(
                    icon,
                    size: 22,
                    color: selected ? Colors.white : BrandColors.muted,
                  ),
                ),
                const SizedBox(height: 2),
                Text(
                  label,
                  maxLines: 1,
                  overflow: TextOverflow.clip,
                  softWrap: false,
                  style: TextStyle(
                    fontSize: 10,
                    fontWeight: selected ? FontWeight.w700 : FontWeight.w600,
                    color: selected ? Colors.black : BrandColors.muted,
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}
