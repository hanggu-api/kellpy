String normalizeBrazilianVehiclePlate(String value) {
  final compact = value.trim().toUpperCase().replaceAll(RegExp(r'[\s-]'), '');
  if (RegExp(r'^[A-Z]{3}[0-9]{4}$').hasMatch(compact)) {
    return '${compact.substring(0, 3)}-${compact.substring(3)}';
  }
  return compact;
}

bool isValidBrazilianVehiclePlate(String value) {
  final compact = value.trim().toUpperCase().replaceAll(RegExp(r'[\s-]'), '');
  return RegExp(
    r'^(?:[A-Z]{3}[0-9][A-Z][0-9]{2}|[A-Z]{3}[0-9]{4})$',
  ).hasMatch(compact);
}

String? brazilianVehiclePlateFormatError(String value) {
  if (value.trim().isEmpty || isValidBrazilianVehiclePlate(value)) return null;
  return 'Formato inválido. Use ABC1D23 (Mercosul) ou ABC-1234 (antigo).';
}
