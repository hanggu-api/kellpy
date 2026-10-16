import 'package:flutter/foundation.dart';

import 'maps_service.dart';
import '../widgets/place_group_config.dart';

class StoreCartLine {
  final PlaceCatalogItem product;
  final List<PlaceMenuOptionData> selectedOptions;
  final int quantity;
  final String note;

  const StoreCartLine({
    required this.product,
    required this.selectedOptions,
    required this.quantity,
    required this.note,
  });

  int? get unitPriceCents {
    final base = product.priceCents ?? parseStorePriceCents(product.price);
    if (base == null) return null;
    return selectedOptions.fold<int>(
      base,
      (total, option) => total + option.priceCents,
    );
  }
}

class StoreCart extends ChangeNotifier {
  String? _ownerUserId;
  String? storeKey;
  String storeName = '';
  String? storePhone;
  final List<StoreCartLine> _lines = [];

  List<StoreCartLine> get lines => List.unmodifiable(_lines);
  int get itemCount => _lines.fold(0, (total, line) => total + line.quantity);
  bool get isEmpty => _lines.isEmpty;

  int? get subtotalCents {
    var total = 0;
    for (final line in _lines) {
      final unitPrice = line.unitPriceCents;
      if (unitPrice == null) return null;
      total += unitPrice * line.quantity;
    }
    return total;
  }

  bool addProduct({
    required String storeKey,
    required String storeName,
    required String? storePhone,
    required PlaceCatalogItem product,
    required List<PlaceMenuOptionData> selectedOptions,
    required int quantity,
    required String note,
  }) {
    if (this.storeKey != null && this.storeKey != storeKey) return false;
    this.storeKey = storeKey;
    this.storeName = storeName;
    this.storePhone = storePhone;
    _lines.add(
      StoreCartLine(
        product: product,
        selectedOptions: List.unmodifiable(selectedOptions),
        quantity: quantity,
        note: note.trim(),
      ),
    );
    notifyListeners();
    return true;
  }

  void updateQuantity(int index, int quantity) {
    if (index < 0 || index >= _lines.length) return;
    if (quantity <= 0) {
      _lines.removeAt(index);
    } else {
      final line = _lines[index];
      _lines[index] = StoreCartLine(
        product: line.product,
        selectedOptions: line.selectedOptions,
        quantity: quantity,
        note: line.note,
      );
    }
    _resetStoreIfEmpty();
    notifyListeners();
  }

  void clear() {
    _lines.clear();
    _resetStoreIfEmpty();
    notifyListeners();
  }

  void synchronizeSession(String? userId) {
    if (_ownerUserId == userId) return;
    _ownerUserId = userId;
    _lines.clear();
    _resetStoreIfEmpty();
    notifyListeners();
  }

  void _resetStoreIfEmpty() {
    if (_lines.isNotEmpty) return;
    storeKey = null;
    storeName = '';
    storePhone = null;
  }
}

int? parseStorePriceCents(String price) {
  final normalized = price
      .trim()
      .replaceFirst(RegExp(r'^R\$\s*', caseSensitive: false), '')
      .replaceAll(RegExp(r'\s'), '');
  if (!RegExp(r'^\d+(?:\.\d{3})*(?:,\d{1,2})?$').hasMatch(normalized)) {
    return null;
  }
  final value = double.tryParse(
    normalized.replaceAll('.', '').replaceAll(',', '.'),
  );
  if (value == null || !value.isFinite || value <= 0 || value > 100000000) {
    return null;
  }
  return (value * 100).round();
}

String formatStorePrice(int cents) =>
    'R\$ ${(cents ~/ 100).toStringAsFixed(0)},${(cents % 100).toString().padLeft(2, '0')}';

String? normalizeWhatsAppNumber(String? phone) {
  if (phone == null) return null;
  final explicitInternational = phone.trim().startsWith('+');
  var digits = phone.replaceAll(RegExp(r'\D'), '');
  if (digits.startsWith('0') && (digits.length == 12 || digits.length == 13)) {
    digits = digits.substring(1);
  }
  if (!explicitInternational && (digits.length == 10 || digits.length == 11)) {
    digits = '55$digits';
  }
  final minLength = explicitInternational ? 8 : 12;
  if (digits.length < minLength || digits.length > 15) return null;
  return digits;
}

Uri? buildWhatsAppOrderUri({required String? phone, required String message}) {
  final number = normalizeWhatsAppNumber(phone);
  if (number == null) return null;
  return Uri.https('wa.me', '/$number', {'text': message});
}

String buildStoreOrderMessage({
  required StoreCart cart,
  required bool delivery,
  String address = '',
  String note = '',
}) {
  final lines = <String>[
    'Olá! Quero fazer um pedido na *${cart.storeName}*.',
    '',
    '*${delivery ? 'Entrega' : 'Retirada'}*',
  ];
  if (delivery) lines.add('*Endereço:* ${address.trim()}');
  lines.addAll(['', '*Itens:*']);

  for (final line in cart.lines) {
    lines.add('- ${line.quantity}x ${line.product.name}');
    if (line.selectedOptions.isNotEmpty) {
      final options = line.selectedOptions
          .map((option) {
            final price = option.priceCents > 0
                ? ' (+${formatStorePrice(option.priceCents)})'
                : '';
            return '${option.name}$price';
          })
          .join(', ');
      lines.add('  Opções: $options');
    }
    if (line.note.isNotEmpty) lines.add('  Observação: ${line.note}');
  }

  final subtotal = cart.subtotalCents;
  lines.add('');
  if (subtotal == null) {
    lines.add('*Subtotal:* confirmar valores com a loja.');
  } else {
    lines.add('*Subtotal dos itens:* ${formatStorePrice(subtotal)}');
  }
  if (delivery) lines.add('*Taxa de entrega:* a confirmar com a loja.');
  if (note.trim().isNotEmpty) {
    lines.add('*Observação do pedido:* ${note.trim()}');
  }
  lines.add('');
  lines.add('Podem confirmar disponibilidade e previsão, por favor?');
  return lines.join('\n');
}
