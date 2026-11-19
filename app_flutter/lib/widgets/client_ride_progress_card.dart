import 'package:flutter/material.dart';

import '../theme/brand_theme.dart';
import 'ride_progress_card.dart';

class ClientRideProgressCard extends StatelessWidget {
  const ClientRideProgressCard({
    super.key,
    required this.status,
    this.vehicleLabel,
    this.fareAmount,
    this.remainingDistanceKm,
    this.remainingMinutes,
    this.speedKmh,
    this.hasStartPin = false,
    this.paymentStatus,
    this.titleOnly = false,
  });

  final String status;
  final String? vehicleLabel;
  final double? fareAmount;
  final double? remainingDistanceKm;
  final int? remainingMinutes;
  final double? speedKmh;
  final bool hasStartPin;
  final String? paymentStatus;
  final bool titleOnly;

  @override
  Widget build(BuildContext context) {
    final content = _content;
    final hasRideMetrics =
        const {'ACCEPTED', 'MISSED_PICKUP'}.contains(status) &&
        remainingDistanceKm != null &&
        remainingMinutes != null;
    final hasSpeed = speedKmh != null && speedKmh!.isFinite && speedKmh! > 0;
    return RideProgressCard(
      title: content.title,
      description: content.description,
      icon: content.icon,
      accent: content.accent,
      metrics: [
        if (hasRideMetrics)
          RideProgressMetric(
            icon: Icons.route_rounded,
            label: 'Até o embarque',
            value:
                '${remainingDistanceKm!.toStringAsFixed(1).replaceAll('.', ',')} km',
          ),
        if (hasRideMetrics)
          RideProgressMetric(
            icon: Icons.schedule_rounded,
            label: 'Chegada estimada',
            value: '$remainingMinutes min',
          ),
        if (hasRideMetrics && hasSpeed)
          RideProgressMetric(
            icon: Icons.speed_rounded,
            label: 'Velocidade',
            value: '${speedKmh!.toStringAsFixed(0)} km/h',
          ),
      ],
      vehicleLabel: vehicleLabel,
      fareAmount: fareAmount,
      titleOnly: titleOnly,
      cardKey: const ValueKey('client-ride-progress-card'),
      titleKey: const ValueKey('client-ride-progress-title'),
    );
  }

  _RideProgressContent get _content => switch (status) {
    'PAYMENT_AUTHORIZING' => const _RideProgressContent(
      title: 'Aguardando pagamento',
      description: 'A busca por motorista começa após a confirmação.',
      icon: Icons.payments_outlined,
      accent: BrandColors.primary,
    ),
    'PENDING' => const _RideProgressContent(
      title: 'Buscando um motorista',
      description: 'Avisaremos quando um motorista aceitar sua corrida.',
      icon: Icons.radar_rounded,
      accent: BrandColors.primary,
    ),
    'OFFERED' => const _RideProgressContent(
      title: 'Aguardando resposta',
      description: 'Sua solicitação foi enviada a motoristas próximos.',
      icon: Icons.notifications_active_outlined,
      accent: BrandColors.primary,
    ),
    'ACCEPTED' => const _RideProgressContent(
      title: 'Motorista a caminho',
      description: 'Acompanhe a aproximação pelo mapa e confira o veículo.',
      icon: Icons.directions_car_filled_rounded,
      accent: BrandColors.primary,
    ),
    'MISSED_PICKUP' => const _RideProgressContent(
      title: 'Motorista retornando ao ponto',
      description:
          'Ele passou pelo embarque. Acompanhe a posição atualizada no mapa.',
      icon: Icons.u_turn_left_rounded,
      accent: BrandColors.warning,
    ),
    'ARRIVED' => _RideProgressContent(
      title: 'Motorista chegou',
      description: hasStartPin
          ? 'Confira o veículo e informe o PIN antes de embarcar.'
          : 'Aguarde no ponto de embarque e confira o veículo.',
      icon: Icons.location_on_rounded,
      accent: BrandColors.success,
    ),
    'IN_PROGRESS' => const _RideProgressContent(
      title: 'Viagem em andamento',
      description: 'Embarque confirmado. Acompanhe o trajeto até o destino.',
      icon: Icons.navigation_rounded,
      accent: BrandColors.primary,
    ),
    'COMPLETED' => _RideProgressContent(
      title: 'Viagem concluída',
      description: paymentStatus == 'PAID'
          ? 'Pagamento confirmado. Obrigado por viajar conosco.'
          : paymentStatus == 'FAILED'
          ? 'A viagem terminou, mas o pagamento precisa de atenção.'
          : 'Confira o pagamento e avalie sua viagem.',
      icon: Icons.check_circle_outline_rounded,
      accent: BrandColors.success,
    ),
    'CANCELLED' => const _RideProgressContent(
      title: 'Corrida cancelada',
      description: 'Esta corrida foi encerrada. Você pode solicitar outra.',
      icon: Icons.cancel_outlined,
      accent: BrandColors.warning,
    ),
    'EXPIRED' => const _RideProgressContent(
      title: 'Busca encerrada',
      description:
          'Não encontramos um motorista. Você pode tentar solicitar outra corrida.',
      icon: Icons.search_off_rounded,
      accent: BrandColors.muted,
    ),
    _ => const _RideProgressContent(
      title: 'Acompanhando sua corrida',
      description: 'As informações serão atualizadas conforme a viagem avança.',
      icon: Icons.route_rounded,
      accent: BrandColors.primary,
    ),
  };
}

class _RideProgressContent {
  const _RideProgressContent({
    required this.title,
    required this.description,
    required this.icon,
    required this.accent,
  });

  final String title;
  final String description;
  final IconData icon;
  final Color accent;
}
