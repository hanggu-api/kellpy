import 'package:flutter/material.dart';

import '../../theme/app_appearance.dart';

enum ProviderProfileGlyph {
  activity,
  chevron,
  bell,
  car,
  charge,
  check,
  invite,
  logout,
  network,
  profile,
  refresh,
  route,
  shield,
  store,
  wallet,
}

class ProviderProfileIcon extends StatelessWidget {
  const ProviderProfileIcon({
    super.key,
    required this.glyph,
    required this.color,
    this.size = 32,
  });

  final ProviderProfileGlyph glyph;
  final Color color;
  final double size;

  @override
  Widget build(BuildContext context) => CustomPaint(
    size: Size.square(size),
    painter: _ProviderProfileIconPainter(glyph, color),
  );
}

class _ProviderProfileIconPainter extends CustomPainter {
  const _ProviderProfileIconPainter(this.glyph, this.color);

  final ProviderProfileGlyph glyph;
  final Color color;

  @override
  void paint(Canvas canvas, Size size) {
    canvas.save();
    canvas.scale(size.width / 48, size.height / 48);
    final ink = Paint()
      ..color = color
      ..style = PaintingStyle.stroke
      ..strokeWidth = 3.2
      ..strokeCap = StrokeCap.round
      ..strokeJoin = StrokeJoin.round;
    final fill = Paint()
      ..color = color
      ..style = PaintingStyle.fill;
    switch (glyph) {
      case ProviderProfileGlyph.chevron:
        canvas.drawPath(
          Path()
            ..moveTo(18, 8)
            ..lineTo(33, 24)
            ..lineTo(18, 40),
          ink,
        );
      case ProviderProfileGlyph.activity:
        canvas.drawCircle(const Offset(24, 24), 19, ink);
        canvas.drawLine(const Offset(24, 13), const Offset(24, 24), ink);
        canvas.drawLine(const Offset(24, 24), const Offset(32, 29), ink);
      case ProviderProfileGlyph.bell:
        final bell = Path()
          ..moveTo(13, 33)
          ..lineTo(16, 29)
          ..lineTo(16, 21)
          ..cubicTo(16, 10, 32, 8, 33, 21)
          ..lineTo(33, 29)
          ..lineTo(37, 33)
          ..close();
        canvas.drawPath(bell, ink);
        canvas.drawArc(const Rect.fromLTWH(20, 34, 10, 8), 0, 3.14, false, ink);
        canvas.drawCircle(const Offset(24, 7), 2, fill);
      case ProviderProfileGlyph.car:
        final carPaint = Paint()
          ..color = AppAppearance.providerProfileCarIconColor;
        final cutout = Paint()..color = AppAppearance.paletteWhite;
        final body = Path()
          ..moveTo(3, 34)
          ..lineTo(2, 27)
          ..cubicTo(2, 23, 4, 19, 7, 18)
          ..lineTo(9, 18)
          ..lineTo(13, 9)
          ..cubicTo(15, 4, 20, 3, 24, 3)
          ..cubicTo(32, 3, 37, 5, 39, 11)
          ..lineTo(43, 18)
          ..lineTo(46, 18)
          ..cubicTo(48, 20, 48, 25, 48, 29)
          ..lineTo(47, 34)
          ..lineTo(44, 34)
          ..lineTo(42, 40)
          ..lineTo(38, 40)
          ..lineTo(36, 37)
          ..lineTo(12, 37)
          ..lineTo(10, 40)
          ..lineTo(6, 40)
          ..lineTo(4, 34)
          ..close();
        canvas.drawPath(body, carPaint);
        canvas.drawPath(
          Path()
            ..moveTo(10, 16)
            ..lineTo(14, 9)
            ..cubicTo(16, 6, 19, 5, 24, 5)
            ..cubicTo(32, 5, 35, 7, 37, 12)
            ..lineTo(40, 17)
            ..cubicTo(32, 15, 18, 15, 10, 17)
            ..close(),
          cutout,
        );
        for (final x in [9.5, 38.5]) {
          canvas.drawRRect(
            RRect.fromRectAndRadius(
              Rect.fromLTWH(x - 5, 23, 10, 3.5),
              const Radius.circular(AppAppearance.radiusMicro),
            ),
            cutout,
          );
        }
        canvas.drawRRect(
          RRect.fromRectAndRadius(
            const Rect.fromLTWH(14, 29, 20, 4),
            const Radius.circular(AppAppearance.radiusExtraTight),
          ),
          cutout,
        );
      case ProviderProfileGlyph.charge:
        final black = Paint()..color = AppAppearance.paletteBlack;
        final terminalBody = Paint()
          ..color = AppAppearance.providerProfileTerminalBodyColor;
        canvas.drawRRect(
          RRect.fromRectAndRadius(
            const Rect.fromLTWH(1, 1, 23, 43),
            const Radius.circular(AppAppearance.radiusThin),
          ),
          black,
        );
        canvas.drawRRect(
          RRect.fromRectAndRadius(
            const Rect.fromLTWH(2.5, 2.5, 20, 39),
            const Radius.circular(AppAppearance.radiusExtraTight),
          ),
          terminalBody,
        );
        canvas.drawRRect(
          RRect.fromRectAndRadius(
            const Rect.fromLTWH(4, 4, 17, 15),
            const Radius.circular(AppAppearance.radiusMicro),
          ),
          black,
        );
        canvas.drawRRect(
          RRect.fromRectAndRadius(
            const Rect.fromLTWH(5.5, 5.5, 14, 12),
            const Radius.circular(AppAppearance.layoutSize1_5),
          ),
          Paint()..color = AppAppearance.providerProfileTerminalAlertColor,
        );
        for (var row = 0; row < 4; row++) {
          for (var column = 0; column < 3; column++) {
            final rect = Rect.fromLTWH(4 + column * 5.5, 22 + row * 5, 4, 4);
            canvas.drawRRect(
              RRect.fromRectAndRadius(
                rect,
                const Radius.circular(AppAppearance.radiusMinimal),
              ),
              black,
            );
            final buttonColor = row == 3 && column == 2
                ? AppAppearance.providerProfileTerminalKeyHighlight
                : row == 3 && column == 1
                ? AppAppearance.providerProfileTerminalKeyConfirm
                : AppAppearance.providerProfileTerminalKeySurface;
            canvas.drawRRect(
              RRect.fromRectAndRadius(
                rect.deflate(1),
                const Radius.circular(AppAppearance.layoutSize1 / 2),
              ),
              Paint()..color = buttonColor,
            );
          }
        }
        final receipt = Path()
          ..moveTo(6, 42)
          ..lineTo(18, 42)
          ..lineTo(18, 46)
          ..lineTo(16, 45)
          ..lineTo(14, 46)
          ..lineTo(12, 45)
          ..lineTo(10, 46)
          ..lineTo(8, 45)
          ..lineTo(6, 46)
          ..close();
        canvas.drawPath(receipt, black);
        canvas.drawPath(
          receipt,
          Paint()..color = AppAppearance.providerProfileTerminalKeySurface,
        );

        final card = Path()
          ..moveTo(16, 17)
          ..cubicTo(14, 15, 15, 12, 17, 11)
          ..lineTo(31, 3)
          ..cubicTo(33, 2, 36, 3, 37, 5)
          ..lineTo(46, 21)
          ..cubicTo(47, 23, 46, 26, 44, 27)
          ..lineTo(30, 35)
          ..cubicTo(28, 36, 25, 35, 24, 33)
          ..close();
        canvas.drawPath(card, black);
        canvas.drawPath(
          card.shift(const Offset(-1, -1)),
          Paint()..color = AppAppearance.providerProfileTerminalKeySurface,
        );
        final contactless = Paint()
          ..color = AppAppearance.paletteBlack
          ..style = PaintingStyle.stroke
          ..strokeWidth = 1.8
          ..strokeCap = StrokeCap.round;
        canvas.drawArc(
          const Rect.fromLTWH(29, 8, 9, 10),
          -0.85,
          1.7,
          false,
          contactless,
        );
        canvas.drawArc(
          const Rect.fromLTWH(31, 10, 5, 6),
          -0.85,
          1.7,
          false,
          contactless,
        );
        canvas.drawCircle(const Offset(32, 13), 1, black);
        final hand = Path()
          ..moveTo(26, 31)
          ..cubicTo(27, 29, 30, 29, 31, 31)
          ..lineTo(35, 36)
          ..lineTo(36, 32)
          ..cubicTo(36, 29, 39, 28, 40, 31)
          ..lineTo(42, 37)
          ..lineTo(45, 43)
          ..lineTo(37, 48)
          ..lineTo(32, 44)
          ..lineTo(28, 37)
          ..lineTo(24, 35)
          ..cubicTo(22, 34, 23, 31, 26, 31)
          ..close();
        canvas.drawPath(hand, black);
        canvas.drawPath(
          hand.shift(const Offset(-1, -1)),
          Paint()..color = AppAppearance.providerProfilePaymentHandColor,
        );
      case ProviderProfileGlyph.check:
        canvas.drawPath(
          Path()
            ..moveTo(12, 24)
            ..lineTo(21, 33)
            ..lineTo(37, 15),
          Paint()
            ..color = color
            ..style = PaintingStyle.stroke
            ..strokeWidth = 5
            ..strokeCap = StrokeCap.round
            ..strokeJoin = StrokeJoin.round,
        );
      case ProviderProfileGlyph.invite:
        canvas.drawCircle(const Offset(18, 15), 6, ink);
        canvas.drawArc(
          const Rect.fromLTWH(6, 25, 24, 18),
          3.14,
          3.14,
          false,
          ink,
        );
        canvas.drawLine(const Offset(35, 12), const Offset(35, 27), ink);
        canvas.drawLine(const Offset(28, 20), const Offset(42, 20), ink);
      case ProviderProfileGlyph.logout:
        final door = Path()
          ..moveTo(24, 8)
          ..lineTo(13, 8)
          ..quadraticBezierTo(10, 8, 10, 11)
          ..lineTo(10, 37)
          ..quadraticBezierTo(10, 40, 13, 40)
          ..lineTo(24, 40);
        canvas.drawPath(door, ink);
        canvas.drawLine(const Offset(18, 24), const Offset(38, 24), ink);
        canvas.drawLine(const Offset(31, 17), const Offset(38, 24), ink);
        canvas.drawLine(const Offset(31, 31), const Offset(38, 24), ink);
      case ProviderProfileGlyph.network:
        final leftBody = Path()
          ..moveTo(0, 48)
          ..lineTo(0, 39)
          ..cubicTo(0, 33, 3, 29, 8, 27)
          ..lineTo(14, 29)
          ..lineTo(19, 33)
          ..lineTo(21, 48)
          ..close();
        final centerBody = Path()
          ..moveTo(14, 48)
          ..lineTo(14, 42)
          ..cubicTo(14, 36, 17, 33, 20, 31)
          ..cubicTo(16, 29, 15, 26, 15, 23)
          ..cubicTo(15, 18, 19, 15, 24, 15)
          ..cubicTo(29, 15, 33, 19, 33, 24)
          ..cubicTo(33, 27, 32, 30, 29, 32)
          ..cubicTo(33, 34, 35, 38, 35, 44)
          ..lineTo(35, 48)
          ..close();
        final rightBody = Path()
          ..moveTo(27, 34)
          ..lineTo(34, 28)
          ..lineTo(40, 27)
          ..cubicTo(45, 29, 48, 34, 48, 40)
          ..lineTo(48, 48)
          ..lineTo(29, 48)
          ..close();
        canvas.drawPath(
          leftBody,
          Paint()..color = AppAppearance.providerProfileNetworkLeftColor,
        );
        canvas.drawPath(
          rightBody,
          Paint()..color = AppAppearance.providerProfileNetworkRightColor,
        );
        canvas.drawPath(
          centerBody,
          Paint()..color = AppAppearance.providerProfileNetworkCenterColor,
        );
        canvas.drawCircle(
          const Offset(10, 29),
          7,
          Paint()..color = AppAppearance.providerProfileTerminalKeyConfirm,
        );
        canvas.drawCircle(
          const Offset(24, 27),
          7,
          Paint()..color = AppAppearance.providerProfileNetworkCenterHighlight,
        );
        canvas.drawCircle(
          const Offset(38, 29),
          7,
          Paint()..color = AppAppearance.providerProfileTerminalKeyHighlight,
        );
      case ProviderProfileGlyph.profile:
        final head = Paint()..style = PaintingStyle.fill;
        canvas.save();
        canvas.clipRect(const Rect.fromLTRB(0, 0, 24, 24));
        head.color = AppAppearance.providerProfileAvatarLeftColor;
        canvas.drawCircle(const Offset(24, 12), 12, head);
        canvas.restore();
        canvas.save();
        canvas.clipRect(const Rect.fromLTRB(24, 0, 48, 24));
        head.color = AppAppearance.providerProfileAvatarRightColor;
        canvas.drawCircle(const Offset(24, 12), 12, head);
        canvas.restore();

        final shoulders = Path()
          ..moveTo(0, 48)
          ..lineTo(0, 43)
          ..cubicTo(0, 34, 4, 27, 10, 24)
          ..cubicTo(15, 22, 19, 27, 24, 29)
          ..cubicTo(29, 27, 33, 22, 38, 24)
          ..cubicTo(44, 27, 48, 34, 48, 43)
          ..lineTo(48, 48)
          ..close();
        canvas.save();
        canvas.clipRect(const Rect.fromLTRB(0, 24, 24, 48));
        canvas.drawPath(
          shoulders,
          Paint()..color = AppAppearance.providerProfileNetworkLeftAccent,
        );
        canvas.restore();
        canvas.save();
        canvas.clipRect(const Rect.fromLTRB(24, 24, 48, 48));
        canvas.drawPath(
          shoulders,
          Paint()..color = AppAppearance.providerProfileNetworkRightAccent,
        );
        canvas.restore();
      case ProviderProfileGlyph.refresh:
        canvas.drawArc(
          const Rect.fromLTWH(8, 8, 32, 32),
          -2.6,
          2.3,
          false,
          ink,
        );
        canvas.drawPath(
          Path()
            ..moveTo(8, 13)
            ..lineTo(8, 6)
            ..lineTo(15, 8),
          ink,
        );
        canvas.drawArc(const Rect.fromLTWH(8, 8, 32, 32), 0.5, 2.3, false, ink);
        canvas.drawPath(
          Path()
            ..moveTo(40, 35)
            ..lineTo(40, 42)
            ..lineTo(33, 40),
          ink,
        );
      case ProviderProfileGlyph.route:
        canvas.drawLine(const Offset(13, 34), const Offset(34, 14), ink);
        canvas.drawCircle(const Offset(13, 34), 5, fill);
        canvas.drawCircle(const Offset(34, 14), 5, fill);
        canvas.drawCircle(const Offset(35, 35), 5, fill);
        canvas.drawLine(const Offset(18, 34), const Offset(30, 35), ink);
      case ProviderProfileGlyph.shield:
        final shield = Path()
          ..moveTo(24, 5)
          ..lineTo(39, 11)
          ..lineTo(37, 28)
          ..quadraticBezierTo(34, 37, 24, 43)
          ..quadraticBezierTo(14, 37, 11, 28)
          ..lineTo(9, 11)
          ..close();
        canvas.drawPath(shield, ink);
        canvas.drawPath(
          Path()
            ..moveTo(17, 24)
            ..lineTo(22, 29)
            ..lineTo(32, 18),
          ink,
        );
      case ProviderProfileGlyph.store:
        canvas.drawRRect(
          RRect.fromRectAndRadius(
            const Rect.fromLTWH(8, 22, 32, 21),
            const Radius.circular(AppAppearance.radiusExtraTight),
          ),
          fill,
        );
        canvas.drawPath(
          Path()
            ..moveTo(7, 21)
            ..lineTo(11, 10)
            ..lineTo(37, 10)
            ..lineTo(41, 21)
            ..quadraticBezierTo(39, 28, 34, 23)
            ..quadraticBezierTo(30, 28, 26, 23)
            ..quadraticBezierTo(22, 28, 18, 23)
            ..quadraticBezierTo(12, 28, 7, 21)
            ..close(),
          fill,
        );
        canvas.drawRRect(
          RRect.fromRectAndRadius(
            const Rect.fromLTWH(18, 31, 11, 12),
            const Radius.circular(AppAppearance.radiusMinimal),
          ),
          Paint()..color = AppAppearance.paletteWhite,
        );
      case ProviderProfileGlyph.wallet:
        canvas.drawRRect(
          RRect.fromRectAndRadius(
            const Rect.fromLTWH(6, 12, 36, 27),
            const Radius.circular(AppAppearance.radiusTiny),
          ),
          fill,
        );
        canvas.drawRRect(
          RRect.fromRectAndRadius(
            const Rect.fromLTWH(25, 20, 18, 12),
            const Radius.circular(AppAppearance.radiusThin),
          ),
          Paint()..color = AppAppearance.providerProfileWalletCardColor,
        );
        canvas.drawCircle(
          const Offset(31, 26),
          1.8,
          Paint()..color = AppAppearance.paletteWhite,
        );
    }

    canvas.restore();
  }

  @override
  bool shouldRepaint(covariant _ProviderProfileIconPainter oldDelegate) =>
      glyph != oldDelegate.glyph || color != oldDelegate.color;
}

class ProviderProfileIconDisc extends StatelessWidget {
  const ProviderProfileIconDisc({
    super.key,
    required this.glyph,
    this.size = 48,
    this.iconSize = 27,
    this.color = AppAppearance.providerProfileAccent,
  });

  final ProviderProfileGlyph glyph;
  final double size;
  final double iconSize;
  final Color color;

  @override
  Widget build(BuildContext context) => SizedBox(
    width: size,
    height: size,
    child: Center(
      child: ProviderProfileIcon(glyph: glyph, color: color, size: iconSize),
    ),
  );
}

class ProviderSettingsHeader extends StatelessWidget {
  const ProviderSettingsHeader({
    super.key,
    required this.name,
    required this.avatar,
    this.onNotifications,
    required this.onRefresh,
    required this.onInvite,
    this.title = 'Ajustes do motorista',
    this.subtitle = 'Configure sua conta e preferências',
    this.refreshLabel = 'Atualizar perfil',
  });

  final String name;
  final ImageProvider<Object>? avatar;
  final VoidCallback? onNotifications;
  final VoidCallback onRefresh;
  final VoidCallback onInvite;
  final String title;
  final String subtitle;
  final String refreshLabel;

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.only(bottom: 14),
    child: Row(
      children: [
        Container(
          width: 58,
          height: 58,
          padding: const EdgeInsets.all(3),
          decoration: const BoxDecoration(
            shape: BoxShape.circle,
            gradient: SweepGradient(
              colors: [
                AppAppearance.providerProfileAvatarGradientBlue,
                AppAppearance.providerProfileAvatarGradientPurple,
                AppAppearance.providerProfileAvatarGradientPink,
                AppAppearance.providerProfileAvatarGradientGold,
                AppAppearance.providerProfileAvatarGradientGreen,
                AppAppearance.providerProfileAvatarGradientBlue,
              ],
            ),
          ),
          child: CircleAvatar(
            backgroundColor: AppAppearance.providerProfileAvatarSurface,
            backgroundImage: avatar,
            child: avatar == null
                ? Text(
                    name.isEmpty ? 'M' : name.substring(0, 1).toUpperCase(),
                    style: const TextStyle(
                      color: AppAppearance.providerProfileAccent,
                      fontSize: AppAppearance.fontSizeDisplaySmall,
                      fontWeight: AppAppearance.fontWeightBold,
                    ),
                  )
                : null,
          ),
        ),
        const SizedBox(width: 12),
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                title,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: const TextStyle(
                  color: AppAppearance.providerProfilePrimaryText,
                  fontSize: AppAppearance.fontSizeTitleLarge,
                  fontWeight: AppAppearance.fontWeightExtraBold,
                  height: 1.15,
                ),
              ),
              const SizedBox(height: 4),
              Text(
                subtitle,
                maxLines: 2,
                style: const TextStyle(
                  color: AppAppearance.providerProfileSecondaryText,
                  fontSize: AppAppearance.fontSizeSmall,
                  height: 1.2,
                ),
              ),
            ],
          ),
        ),
        const SizedBox(width: 8),
        Padding(
          padding: const EdgeInsets.only(top: 12),
          child: Column(
            children: [
              if (onNotifications != null) ...[
                _HeaderAction(
                  key: const ValueKey('provider-settings-notifications-action'),
                  glyph: ProviderProfileGlyph.bell,
                  label: 'Notificações',
                  onTap: onNotifications!,
                  badge: '3',
                ),
                const SizedBox(height: 7),
              ],
              Row(
                children: [
                  _HeaderAction(
                    key: const ValueKey('provider-settings-refresh-action'),
                    glyph: ProviderProfileGlyph.refresh,
                    label: refreshLabel,
                    onTap: onRefresh,
                  ),
                  const SizedBox(width: 7),
                  _HeaderAction(
                    key: const ValueKey('provider-settings-invite-action'),
                    glyph: ProviderProfileGlyph.invite,
                    label: 'Abrir rede de motoristas',
                    onTap: onInvite,
                  ),
                ],
              ),
            ],
          ),
        ),
      ],
    ),
  );
}

class _HeaderAction extends StatelessWidget {
  const _HeaderAction({
    super.key,
    required this.glyph,
    required this.label,
    required this.onTap,
    this.badge,
    this.size = 44,
  });

  final ProviderProfileGlyph glyph;
  final String label;
  final VoidCallback onTap;
  final String? badge;
  final double size;

  @override
  Widget build(BuildContext context) => SizedBox(
    width: size,
    height: size,
    child: Stack(
      clipBehavior: Clip.none,
      children: [
        Semantics(
          button: true,
          label: label,
          child: Material(
            color: AppAppearance.paletteWhite,
            shape: const CircleBorder(),
            elevation: AppAppearance.layoutSize3,
            shadowColor: AppAppearance.providerProfileActionShadowColor,
            child: InkWell(
              customBorder: const CircleBorder(),
              onTap: onTap,
              child: Center(
                child: ProviderProfileIcon(
                  glyph: glyph,
                  color: AppAppearance.providerProfileActionIcon,
                  size: 23,
                ),
              ),
            ),
          ),
        ),
        if (badge != null)
          Positioned(
            top: -3,
            right: -3,
            child: Container(
              width: 18,
              height: 18,
              alignment: Alignment.center,
              decoration: const BoxDecoration(
                color: AppAppearance.providerProfileBadge,
                shape: BoxShape.circle,
              ),
              child: Text(
                badge!,
                style: const TextStyle(
                  color: AppAppearance.paletteWhite,
                  fontSize: AppAppearance.fontSizeCaptionSmall,
                  fontWeight: AppAppearance.fontWeightBold,
                  height: 1,
                ),
              ),
            ),
          ),
      ],
    ),
  );
}

class ProviderVehicleBanner extends StatelessWidget {
  const ProviderVehicleBanner({
    super.key,
    required this.name,
    required this.avatar,
    required this.rating,
    required this.onNotifications,
    required this.model,
    required this.color,
    required this.plate,
    required this.ready,
    required this.onTap,
    required this.onChangePhoto,
  });

  final String name;
  final ImageProvider<Object>? avatar;
  final String rating;
  final VoidCallback onNotifications;
  final String model;
  final String color;
  final String plate;
  final bool ready;
  final VoidCallback onTap;
  final VoidCallback onChangePhoto;

  @override
  Widget build(BuildContext context) {
    final trimmedName = name.trim();
    final displayName = trimmedName.isEmpty ? 'Motorista' : trimmedName;
    final initial = displayName.substring(0, 1).toUpperCase();
    final vehicleDescription = [
      model.trim(),
      if (color.trim().isNotEmpty) color.trim(),
    ].where((value) => value.isNotEmpty).join(' • ');
    final displayPlate = plate.trim().toUpperCase();
    const radius = AppAppearance.driverRadiusCard;

    return Material(
      color: AppAppearance.paletteTransparent,
      borderRadius: BorderRadius.circular(radius),
      child: InkWell(
        borderRadius: BorderRadius.circular(radius),
        onTap: onTap,
        child: Container(
          padding: const EdgeInsets.all(14),
          decoration: BoxDecoration(
            color: AppAppearance.providerProfileVehicleCardSurface,
            border: Border.all(
              color: AppAppearance.providerProfileVehicleCardBorder,
            ),
            borderRadius: BorderRadius.circular(radius),
          ),
          child: Row(
            children: [
              Semantics(
                button: true,
                label: 'Alterar foto do perfil',
                child: InkWell(
                  key: const ValueKey('provider-vehicle-avatar-edit'),
                  customBorder: const CircleBorder(),
                  onTap: onChangePhoto,
                  child: SizedBox(
                    width: 60,
                    height: 60,
                    child: Stack(
                      clipBehavior: Clip.none,
                      children: [
                        CircleAvatar(
                          radius: 29,
                          backgroundColor:
                              AppAppearance.providerProfileAvatarSurface,
                          backgroundImage: avatar,
                          child: avatar == null
                              ? Text(
                                  initial,
                                  style: const TextStyle(
                                    color: AppAppearance.foodPrimary,
                                    fontSize:
                                        AppAppearance.fontSizeDisplaySmall,
                                    fontWeight: AppAppearance.fontWeightBold,
                                  ),
                                )
                              : null,
                        ),
                        Positioned(
                          right: 0,
                          bottom: 0,
                          child: Container(
                            width: 23,
                            height: 23,
                            decoration: BoxDecoration(
                              color: AppAppearance.foodPrimary,
                              shape: BoxShape.circle,
                              border: Border.all(
                                color: AppAppearance
                                    .providerProfileVehicleCardSurface,
                                width: 2,
                              ),
                            ),
                            child: const Icon(
                              Icons.photo_camera_outlined,
                              color: AppAppearance.paletteWhite,
                              size: 13,
                            ),
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
              ),
              const SizedBox(width: 10),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Text(
                      displayName,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: const TextStyle(
                        color: AppAppearance.providerProfilePrimaryText,
                        fontSize: AppAppearance.fontSizeBodyCompact,
                        fontWeight: AppAppearance.fontWeightBold,
                      ),
                    ),
                    const SizedBox(height: 3),
                    Row(
                      children: [
                        const Icon(
                          Icons.star_rounded,
                          size: 16,
                          color: AppAppearance.providerProfileRatingAccent,
                        ),
                        const SizedBox(width: 3),
                        Text(
                          rating,
                          style: const TextStyle(
                            color: AppAppearance.providerProfileVehicleRating,
                            fontSize: AppAppearance.fontSizeCaption,
                            fontWeight: AppAppearance.fontWeightSemiBold,
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: 7),
                    Row(
                      children: [
                        Expanded(
                          child: Text(
                            vehicleDescription.isEmpty
                                ? 'Veículo não cadastrado'
                                : vehicleDescription,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: const TextStyle(
                              color: AppAppearance.providerProfileSecondaryText,
                              fontSize: AppAppearance.fontSizeCaption,
                              fontWeight: AppAppearance.fontWeightMedium,
                            ),
                          ),
                        ),
                        if (displayPlate.isNotEmpty) ...[
                          const SizedBox(width: 6),
                          Container(
                            padding: const EdgeInsets.symmetric(
                              horizontal: 7,
                              vertical: 4,
                            ),
                            decoration: BoxDecoration(
                              color: AppAppearance.foodPrimary,
                              borderRadius: BorderRadius.circular(
                                AppAppearance.radiusTiny,
                              ),
                            ),
                            child: Text(
                              displayPlate,
                              style: const TextStyle(
                                color: AppAppearance.paletteWhite,
                                fontSize: AppAppearance.fontSizeCaptionSmall,
                                fontWeight: AppAppearance.fontWeightBold,
                                letterSpacing: AppAppearance.letterSpacing0_4,
                              ),
                            ),
                          ),
                        ],
                      ],
                    ),
                  ],
                ),
              ),
              const SizedBox(width: 8),
              SizedBox(
                width: 64,
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    _HeaderAction(
                      key: const ValueKey(
                        'provider-vehicle-notifications-action',
                      ),
                      glyph: ProviderProfileGlyph.bell,
                      label: 'Notificações',
                      onTap: onNotifications,
                      badge: '3',
                      size: 48,
                    ),
                    SizedBox(
                      width: 64,
                      height: 38,
                      child: Stack(
                        children: [
                          Positioned.fill(
                            child: Image.asset(
                              'assets/icon/icone2/hatchback.webp',
                              fit: BoxFit.contain,
                            ),
                          ),
                          if (ready)
                            const Positioned(
                              right: 0,
                              bottom: 0,
                              child: _ReadyMark(size: 21),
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
      ),
    );
  }
}

class ProviderSettingsSectionTitle extends StatelessWidget {
  const ProviderSettingsSectionTitle(this.title, {super.key});

  final String title;

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.fromLTRB(0, 16, 0, 9),
    child: Row(
      children: [
        Container(
          width: 4,
          height: 22,
          decoration: BoxDecoration(
            color: AppAppearance.providerProfileAccent,
            borderRadius: BorderRadius.circular(AppAppearance.radiusThin),
          ),
        ),
        const SizedBox(width: 10),
        Text(
          title,
          style: const TextStyle(
            color: AppAppearance.providerProfilePrimaryText,
            fontSize: AppAppearance.fontSizeTitle,
            fontWeight: AppAppearance.fontWeightExtraBold,
            height: 1.1,
          ),
        ),
      ],
    ),
  );
}

class ProviderSettingsRow extends StatelessWidget {
  const ProviderSettingsRow({
    super.key,
    required this.glyph,
    required this.title,
    required this.onTap,
    this.subtitle,
    this.ready,
    this.tint = AppAppearance.paletteWhite,
    this.destructive = false,
    this.topDivider = false,
  });

  final ProviderProfileGlyph glyph;
  final String title;
  final String? subtitle;
  final VoidCallback onTap;
  final bool? ready;
  final Color tint;
  final bool destructive;
  final bool topDivider;

  @override
  Widget build(BuildContext context) {
    final iconColor = destructive
        ? AppAppearance.providerProfileBadge
        : AppAppearance.providerProfileAccent;
    return Material(
      color: tint,
      child: InkWell(
        onTap: onTap,
        child: Column(
          children: [
            if (topDivider)
              const Padding(
                padding: EdgeInsets.only(left: 14, right: 14),
                child: Divider(
                  height: 1,
                  color: AppAppearance.providerProfileDivider,
                ),
              ),
            ConstrainedBox(
              constraints: const BoxConstraints(minHeight: 62),
              child: Padding(
                padding: const EdgeInsets.symmetric(
                  horizontal: 13,
                  vertical: 8,
                ),
                child: Row(
                  children: [
                    ProviderProfileIconDisc(
                      glyph: glyph,
                      size: 43,
                      iconSize: 25,
                      color: iconColor,
                    ),
                    const SizedBox(width: 12),
                    Expanded(
                      child: Column(
                        mainAxisAlignment: MainAxisAlignment.center,
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            title,
                            style: TextStyle(
                              color: destructive
                                  ? AppAppearance.providerProfileDestructiveText
                                  : AppAppearance.providerProfilePrimaryText,
                              fontSize: AppAppearance.fontSizeBodyCompact,
                              fontWeight: AppAppearance.fontWeightSemiBold,
                              height: 1.15,
                            ),
                          ),
                          if (subtitle != null) ...[
                            const SizedBox(height: 3),
                            Text(
                              subtitle!,
                              maxLines: 2,
                              overflow: TextOverflow.ellipsis,
                              style: const TextStyle(
                                color: AppAppearance.providerProfileMutedText,
                                fontSize: AppAppearance.fontSizeBodyHalf,
                                height: 1.2,
                              ),
                            ),
                          ],
                        ],
                      ),
                    ),
                    if (ready != null) ...[
                      const SizedBox(width: 6),
                      _ReadyMark(size: 21, ready: ready!),
                    ],
                    const SizedBox(width: 6),
                    const ProviderProfileIcon(
                      glyph: ProviderProfileGlyph.chevron,
                      color: AppAppearance.providerProfileChevron,
                      size: 18,
                    ),
                  ],
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _ReadyMark extends StatelessWidget {
  const _ReadyMark({this.size = 21, this.ready = true});

  final double size;
  final bool ready;

  @override
  Widget build(BuildContext context) => Container(
    width: size,
    height: size,
    decoration: BoxDecoration(
      color: ready
          ? AppAppearance.providerProfileReady
          : AppAppearance.providerProfileNotReady,
      shape: BoxShape.circle,
      boxShadow: const [AppAppearance.providerProfileReadyMarkShadow],
    ),
    child: Center(
      child: ProviderProfileIcon(
        glyph: ProviderProfileGlyph.check,
        color: AppAppearance.paletteWhite,
        size: size * 0.7,
      ),
    ),
  );
}
