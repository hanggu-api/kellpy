import 'package:flutter/material.dart';

/// Badge vermelho circular com número (idêntico à imagem de referência).
class DestinationBadge extends StatelessWidget {
  final int number;
  const DestinationBadge({required this.number});

  @override
  Widget build(BuildContext context) => Container(
    width: 24,
    height: 24,
    decoration: const BoxDecoration(
      color: Color(0xFFEB1D36),
      shape: BoxShape.circle,
    ),
    child: Center(
      child: Text(
        number.toString(),
        style: const TextStyle(
          color: Colors.white,
          fontSize: 12,
          fontWeight: FontWeight.bold,
        ),
      ),
    ),
  );
}

/// Chip de preço com ícone de ônibus (idêntico à imagem de referência).
class DestinationBusFare extends StatelessWidget {
  final String label;
  const DestinationBusFare({required this.label});

  @override
  Widget build(BuildContext context) => Container(
    padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
    decoration: BoxDecoration(
      color: const Color(0xFFEB1D36).withValues(alpha: 0.10),
      borderRadius: BorderRadius.circular(6),
    ),
    child: Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        const Icon(
          Icons.directions_bus_rounded,
          size: 14,
          color: Color(0xFFEB1D36),
        ),
        const SizedBox(width: 4),
        Text(
          label,
          style: const TextStyle(
            color: Color(0xFFEB1D36),
            fontSize: 12,
            fontWeight: FontWeight.bold,
          ),
        ),
      ],
    ),
  );
}