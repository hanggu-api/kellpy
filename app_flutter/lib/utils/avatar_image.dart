import 'dart:convert';

import 'package:flutter/material.dart';

/// Converte o avatar vindo do backend em [ImageProvider].
///
/// Aceita URL http(s) (login social) e data URL base64 (foto enviada pelo
/// motorista no perfil). Retorna `null` quando não há foto ou o valor é
/// inválido — assim o chamador pode exibir o ícone de fallback.
ImageProvider? avatarImageProvider(String? value) {
  final raw = value?.trim();
  if (raw == null || raw.isEmpty) return null;
  if (raw.startsWith('data:')) {
    final comma = raw.indexOf(',');
    if (comma < 0 || !raw.substring(0, comma).contains(';base64')) return null;
    try {
      return MemoryImage(base64Decode(raw.substring(comma + 1)));
    } on FormatException {
      return null;
    }
  }
  return NetworkImage(raw);
}
