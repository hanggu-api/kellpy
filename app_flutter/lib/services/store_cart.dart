import 'dart:async';
import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'maps_service.dart';
import 'store_service.dart';
import '../utils/app_logger.dart';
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
  StoreCart({StoreService? storeService, TokenProvider? tokenProvider})
    : _storeService =
          storeService ?? StoreService(tokenProvider: tokenProvider),
      _ownsStoreService = storeService == null;

  static const _guestKey = 'client.store-cart.guest.v1';
  static const _userKeyPrefix = 'client.store-cart.user.v1.';

  final StoreService _storeService;
  final bool _ownsStoreService;
  final List<StoreCartLine> _lines = [];
  Future<void> _writeQueue = Future<void>.value();
  String? _ownerUserId;
  String? storeKey;
  String? storeSlug;
  String storeName = '';
  String? storePhone;
  String diningOrderChannel = 'STORE';
  String? diningTablePublicId;
  String? diningTableLabel;
  int _revision = 0;
  int _sessionGeneration = 0;
  int _changeGeneration = 0;
  bool _sessionInitialized = false;
  bool _isSyncing = false;
  bool _hasSyncConflict = false;
  bool _disposed = false;
  bool _canSyncRemote = true;
  String? _syncError;
  String? _syncNotice;

  List<StoreCartLine> get lines => List.unmodifiable(_lines);
  int get itemCount => _lines.fold(0, (total, line) => total + line.quantity);
  bool get isEmpty => itemCount == 0;
  bool get isSyncing => _isSyncing;
  bool get hasSyncConflict => _hasSyncConflict;
  String? get syncError => _syncError;
  String? get syncNotice => _syncNotice;
  int get revision => _revision;
  String? get catalogFocusRoute {
    final slug = storeSlug?.trim();
    if (isEmpty || slug == null || slug.isEmpty) return null;
    return Uri(
      path: '/$slug',
      queryParameters: const {'cartFocus': '1'},
    ).toString();
  }

  String? get activeRoute => isEmpty ? null : catalogFocusRoute ?? '/cart';

  bool blocksNavigationTo(Uri destination) {
    // A barra principal deve continuar navegável mesmo com itens na sacola.
    // Antes, o redirecionamento global devolvia `activeRoute` para qualquer
    // destino e fazia todos os botões do rodapé parecerem inoperantes.
    const clientNavigationPaths = {
      '/client/home',
      '/client/explore',
      '/client/service-professionals',
      '/client/pharmacies',
      '/client/food',
      '/client/profile',
      '/client/dining-scan',
      '/client/store-staff',
    };
    if (clientNavigationPaths.contains(destination.path)) return false;

    if (isEmpty ||
        const {'/cart', '/login', '/register'}.contains(destination.path) ||
        (destination.path == '/client/home' &&
            destination.queryParameters['cartCatalogUnavailable'] == '1')) {
      return false;
    }

    final slug = storeSlug?.trim().toLowerCase();
    if (slug == null || slug.isEmpty) return true;
    final path = destination.path.toLowerCase();
    return path != '/$slug' && path != '/loja/$slug';
  }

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
    String? storeSlug,
    required String storeName,
    required String? storePhone,
    required PlaceCatalogItem product,
    required List<PlaceMenuOptionData> selectedOptions,
    required int quantity,
    required String note,
  }) {
    if (this.storeKey != null && this.storeKey != storeKey) return false;
    if (quantity < 1 || quantity > 99) return false;
    this.storeKey = storeKey;
    this.storeSlug = storeSlug;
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
    _schedulePersistence();
    notifyListeners();
    return true;
  }

  bool attachDiningTable({
    required String storeKey,
    required String storeSlug,
    required String storeName,
    required String tablePublicId,
    required String tableLabel,
    required String orderChannel,
  }) {
    if (tablePublicId.trim().isEmpty ||
        tableLabel.trim().isEmpty ||
        !const {'QR', 'WAITER'}.contains(orderChannel) ||
        (this.storeKey != null && this.storeKey != storeKey)) {
      return false;
    }
    if (!isEmpty &&
        (diningTablePublicId != tablePublicId ||
            diningOrderChannel != orderChannel)) {
      return false;
    }
    this.storeKey = storeKey;
    this.storeSlug = storeSlug;
    this.storeName = storeName;
    diningOrderChannel = orderChannel;
    diningTablePublicId = tablePublicId;
    diningTableLabel = tableLabel.trim();
    _schedulePersistence();
    notifyListeners();
    return true;
  }

  void updateQuantity(int index, int quantity) {
    if (index < 0 || index >= _lines.length || quantity > 99) return;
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
    _schedulePersistence();
    notifyListeners();
  }

  void clear() {
    _lines.clear();
    _resetStoreIfEmpty();
    _schedulePersistence();
    notifyListeners();
  }

  Future<void> synchronizeSession(String? userId, {bool canSync = true}) {
    final nextUserId = userId;
    if (_sessionInitialized &&
        _ownerUserId == nextUserId &&
        _canSyncRemote == canSync) {
      return Future<void>.value();
    }
    _sessionInitialized = true;
    _ownerUserId = nextUserId;
    _canSyncRemote = canSync;
    final generation = ++_sessionGeneration;
    _isSyncing = true;
    _hasSyncConflict = false;
    _syncError = null;
    _syncNotice = null;
    return _restoreSession(nextUserId, generation);
  }

  Future<void> flushPendingChanges() => _writeQueue;

  Map<String, dynamic>? toJson() {
    if (isEmpty || storeKey == null) return null;
    return {
      'storeKey': storeKey,
      'storeSlug': storeSlug,
      'storeName': storeName,
      'storePhone': storePhone,
      'orderChannel': diningOrderChannel,
      'tablePublicId': diningTablePublicId,
      'tableLabel': diningTableLabel,
      'lines': [
        for (final line in _lines)
          {
            'product': _productToJson(line.product),
            'selectedOptions': [
              for (final option in line.selectedOptions)
                {
                  'id': option.id,
                  'name': option.name,
                  'priceCents': option.priceCents,
                },
            ],
            'quantity': line.quantity,
            'note': line.note,
          },
      ],
    };
  }

  Future<void> retrySync() async {
    if (!_canSyncRemote ||
        _ownerUserId == null ||
        _storeService.tokenProvider == null) {
      return;
    }
    try {
      final cart = toJson();
      if (!_isServerCart(cart)) {
        _setSyncError('Esta sacola ficará salva somente neste aparelho.');
        return;
      }
      final remote = await _storeService.getClientStoreCart();
      final saved = await _storeService.saveClientStoreCart(
        cart: cart,
        revision: remote.revision,
      );
      _revision = saved.revision;
      _syncError = null;
      _hasSyncConflict = false;
      await _saveStoredCart(
        _storageKey(_ownerUserId),
        saved.cart,
        _revision,
        false,
      );
      notifyListeners();
    } catch (error, stack) {
      _recordSyncError(error, stack);
    }
  }

  Future<void> useServerCart() async {
    if (!_canSyncRemote ||
        _ownerUserId == null ||
        _storeService.tokenProvider == null) {
      return;
    }
    try {
      final remote = await _storeService.getClientStoreCart();
      _applyCart(remote.cart);
      _revision = remote.revision;
      _syncError = null;
      _hasSyncConflict = false;
      await _saveStoredCart(
        _storageKey(_ownerUserId),
        remote.cart,
        _revision,
        false,
      );
      notifyListeners();
    } catch (error, stack) {
      _recordSyncError(error, stack);
    }
  }

  Future<void> replaceServerCartWithDeviceCart() async {
    if (!_canSyncRemote ||
        _ownerUserId == null ||
        _storeService.tokenProvider == null) {
      return;
    }
    try {
      final cart = toJson();
      if (!_isServerCart(cart)) {
        _setSyncError('Esta sacola ficará salva somente neste aparelho.');
        return;
      }
      final remote = await _storeService.getClientStoreCart();
      final saved = await _storeService.saveClientStoreCart(
        cart: cart,
        revision: remote.revision,
      );
      _revision = saved.revision;
      _syncError = null;
      _hasSyncConflict = false;
      await _saveStoredCart(
        _storageKey(_ownerUserId),
        saved.cart,
        _revision,
        false,
      );
      notifyListeners();
    } catch (error, stack) {
      _recordSyncError(error, stack);
    }
  }

  Future<void> _restoreSession(String? userId, int generation) async {
    final initialChangeGeneration = _changeGeneration;
    try {
      final preferences = await SharedPreferences.getInstance();
      final storageKey = _storageKey(userId);
      var local = _readStoredCart(preferences.getString(storageKey));
      var localKey = storageKey;
      if (userId != null && local == null) {
        local = _readStoredCart(preferences.getString(_guestKey));
        if (local != null) localKey = _guestKey;
      }
      if (!_isCurrentSession(generation)) return;
      if (initialChangeGeneration != _changeGeneration) return;
      _revision = local?.revision ?? 0;
      _applyCart(local?.cart);
      notifyListeners();

      if (userId == null ||
          !_canSyncRemote ||
          _storeService.tokenProvider == null) {
        return;
      }
      final remote = await _storeService.getClientStoreCart();
      if (!_isCurrentSession(generation)) return;

      if (local?.pendingSync == true) {
        if (_sameCart(local?.cart, remote.cart)) {
          _revision = remote.revision;
          await _saveStoredCart(storageKey, local?.cart, _revision, false);
        } else if (remote.cart == null &&
            local?.cart != null &&
            _isServerCart(local?.cart)) {
          await _uploadCart(local!.cart, remote.revision, userId, generation);
        } else if (remote.cart == null && local?.cart != null) {
          _revision = remote.revision;
          _syncNotice = 'Esta sacola ficará salva somente neste aparelho.';
          await _saveStoredCart(storageKey, local?.cart, _revision, false);
        } else if (remote.cart == null && local?.cart == null) {
          _revision = remote.revision;
          await _saveStoredCart(storageKey, null, _revision, false);
        } else {
          _revision = remote.revision;
          _setSyncError(
            'A sacola foi alterada em outro dispositivo. Escolha qual versão manter.',
            conflict: true,
          );
        }
      } else if (remote.cart != null &&
          local?.cart != null &&
          !_isServerCart(local?.cart)) {
        _revision = remote.revision;
        _setSyncError(
          'A sacola desta loja fica salva neste aparelho. A sacola da sua conta foi preservada.',
          conflict: true,
        );
      } else if (remote.cart != null) {
        if (localKey == _guestKey &&
            local?.cart != null &&
            !_sameCart(local?.cart, remote.cart)) {
          _syncNotice =
              'A sacola da sua conta foi restaurada; a sacola de visitante continua salva neste aparelho.';
        }
        _applyCart(remote.cart);
        _revision = remote.revision;
        await _saveStoredCart(storageKey, remote.cart, _revision, false);
      } else if (local?.cart != null) {
        if (_isServerCart(local?.cart)) {
          await _uploadCart(local!.cart, remote.revision, userId, generation);
        } else {
          _revision = remote.revision;
          _syncNotice = 'Esta sacola ficará salva somente neste aparelho.';
          await _saveStoredCart(storageKey, local?.cart, _revision, false);
        }
        if (localKey == _guestKey &&
            _isServerCart(local?.cart) &&
            _isCurrentSession(generation)) {
          await preferences.remove(_guestKey);
        }
      } else {
        _revision = remote.revision;
        await _saveStoredCart(storageKey, null, _revision, false);
      }
    } catch (error, stack) {
      if (_isCurrentSession(generation)) _recordSyncError(error, stack);
    } finally {
      if (_isCurrentSession(generation)) {
        _isSyncing = false;
        notifyListeners();
      }
    }
  }

  Future<void> _uploadCart(
    Map<String, dynamic>? cart,
    int expectedRevision,
    String userId,
    int generation,
  ) async {
    final saved = await _storeService.saveClientStoreCart(
      cart: cart,
      revision: expectedRevision,
    );
    if (!_isCurrentSession(generation)) return;
    _revision = saved.revision;
    _applyCart(saved.cart);
    _syncError = null;
    _syncNotice = null;
    _hasSyncConflict = false;
    await _saveStoredCart(_storageKey(userId), saved.cart, _revision, false);
  }

  void _schedulePersistence() {
    final sessionGeneration = _sessionGeneration;
    final changeGeneration = ++_changeGeneration;
    final userId = _ownerUserId;
    final cart = toJson();
    final syncRemotely =
        userId != null &&
        _canSyncRemote &&
        _storeService.tokenProvider != null &&
        _isServerCart(cart);
    _syncError = null;
    _syncNotice = null;
    _hasSyncConflict = false;
    _isSyncing = syncRemotely;

    final write = _writeQueue.then((_) async {
      final revision = _revision;
      await _saveStoredCart(_storageKey(userId), cart, revision, syncRemotely);
      if (!syncRemotely || !_isCurrentSession(sessionGeneration)) return;
      final saved = await _storeService.saveClientStoreCart(
        cart: cart,
        revision: revision,
      );
      if (!_isCurrentSession(sessionGeneration)) return;
      _revision = saved.revision;
      _hasSyncConflict = false;
      _syncError = null;
      await _saveStoredCart(_storageKey(userId), saved.cart, _revision, false);
      if (changeGeneration == _changeGeneration) {
        _isSyncing = false;
        notifyListeners();
      }
    });
    _writeQueue = write.then<void>(
      (_) {},
      onError: (Object error, StackTrace stack) {
        if (_isCurrentSession(sessionGeneration)) {
          _recordSyncError(error, stack);
        }
      },
    );
  }

  Future<void> _saveStoredCart(
    String key,
    Map<String, dynamic>? cart,
    int revision,
    bool pendingSync,
  ) async {
    final preferences = await SharedPreferences.getInstance();
    final saved = await preferences.setString(
      key,
      jsonEncode({
        'cart': cart,
        'revision': revision,
        'pendingSync': pendingSync,
      }),
    );
    if (!saved) {
      throw StateError('Não foi possível salvar a sacola neste aparelho.');
    }
  }

  _StoredStoreCart? _readStoredCart(String? raw) {
    if (raw == null) return null;
    final value = jsonDecode(raw);
    if (value is! Map ||
        (value['cart'] != null && value['cart'] is! Map) ||
        value['revision'] is! int ||
        value['pendingSync'] is! bool) {
      throw const FormatException(
        'A sacola salva neste aparelho está inválida.',
      );
    }
    return _StoredStoreCart(
      cart: value['cart'] == null
          ? null
          : Map<String, dynamic>.from(value['cart'] as Map),
      revision: value['revision'] as int,
      pendingSync: value['pendingSync'] as bool,
    );
  }

  void _applyCart(Map<String, dynamic>? cart) {
    if (cart == null) {
      _lines.clear();
      _resetStoreIfEmpty();
      return;
    }
    final rawLines = cart['lines'];
    if (cart['storeKey'] is! String ||
        (cart['storeSlug'] != null && cart['storeSlug'] is! String) ||
        cart['storeName'] is! String ||
        (cart['orderChannel'] != null &&
            !const {'STORE', 'QR', 'WAITER'}.contains(cart['orderChannel'])) ||
        (cart['tablePublicId'] != null && cart['tablePublicId'] is! String) ||
        (cart['tableLabel'] != null && cart['tableLabel'] is! String) ||
        rawLines is! List) {
      throw const FormatException('A sacola salva possui dados inválidos.');
    }
    final orderChannel = cart['orderChannel'] as String? ?? 'STORE';
    final tablePublicId = cart['tablePublicId'] as String?;
    final tableLabel = cart['tableLabel'] as String?;
    if ((orderChannel == 'STORE' &&
            (tablePublicId != null || tableLabel != null)) ||
        (orderChannel != 'STORE' &&
            (tablePublicId == null ||
                tablePublicId.trim().isEmpty ||
                tableLabel == null ||
                tableLabel.trim().isEmpty))) {
      throw const FormatException('A mesa vinculada à sacola está inválida.');
    }
    final restored = <StoreCartLine>[];
    for (final rawLine in rawLines) {
      if (rawLine is! Map ||
          rawLine['product'] is! Map ||
          rawLine['selectedOptions'] is! List ||
          rawLine['quantity'] is! int ||
          rawLine['note'] is! String) {
        throw const FormatException('Um item salvo na sacola está inválido.');
      }
      final options = (rawLine['selectedOptions'] as List)
          .map((option) {
            if (option is! Map) {
              throw const FormatException('Uma opção da sacola está inválida.');
            }
            return PlaceMenuOptionData.fromJson(
              Map<String, dynamic>.from(option),
            );
          })
          .toList(growable: false);
      final quantity = rawLine['quantity'] as int;
      if (quantity < 1 || quantity > 99) {
        throw const FormatException('A quantidade salva na sacola é inválida.');
      }
      restored.add(
        StoreCartLine(
          product: _productFromJson(
            Map<String, dynamic>.from(rawLine['product'] as Map),
          ),
          selectedOptions: List.unmodifiable(options),
          quantity: quantity,
          note: rawLine['note'] as String,
        ),
      );
    }
    _lines
      ..clear()
      ..addAll(restored);
    storeKey = cart['storeKey'] as String;
    storeSlug = cart['storeSlug'] as String?;
    storeName = cart['storeName'] as String;
    storePhone = cart['storePhone'] as String?;
    diningOrderChannel = orderChannel;
    diningTablePublicId = tablePublicId;
    diningTableLabel = tableLabel;
  }

  static String _storageKey(String? userId) =>
      userId == null ? _guestKey : '$_userKeyPrefix$userId';

  static bool _sameCart(
    Map<String, dynamic>? first,
    Map<String, dynamic>? second,
  ) => jsonEncode(first) == jsonEncode(second);

  static bool _isServerCart(Map<String, dynamic>? cart) =>
      cart == null ||
      (cart['storeSlug'] is String &&
          (cart['storeSlug'] as String).trim().isNotEmpty);

  static Map<String, dynamic> _productToJson(PlaceCatalogItem product) => {
    'productKey': product.productKey,
    'name': product.name,
    'description': product.description,
    'image': product.image,
    'price': product.price,
    'priceOriginal': product.priceOriginal,
    'category': product.category,
    'priceCents': product.priceCents,
    'ratingAvg': product.ratingAvg,
    'ratingCount': product.ratingCount,
    'optionGroups': [
      for (final group in product.optionGroups)
        {
          'id': group.id,
          'name': group.name,
          'required': group.required,
          'maxSelections': group.maxSelections,
          'options': [
            for (final option in group.options)
              {
                'id': option.id,
                'name': option.name,
                'priceCents': option.priceCents,
              },
          ],
        },
    ],
  };

  static PlaceCatalogItem _productFromJson(Map<String, dynamic> json) {
    if (json['productKey'] is! String || json['name'] is! String) {
      throw const FormatException('Um produto salvo na sacola está inválido.');
    }
    final groups = json['optionGroups'];
    return PlaceCatalogItem(
      productKey: json['productKey'] as String,
      name: json['name'] as String,
      description: json['description'] as String? ?? '',
      image: json['image'] as String? ?? '',
      price: json['price'] as String? ?? '',
      priceOriginal: json['priceOriginal'] as String?,
      category: json['category'] as String? ?? '',
      priceCents: (json['priceCents'] as num?)?.toInt(),
      ratingAvg: (json['ratingAvg'] as num?)?.toDouble(),
      ratingCount: (json['ratingCount'] as num?)?.toInt() ?? 0,
      optionGroups: groups is List
          ? groups
                .whereType<Map>()
                .map(
                  (group) => PlaceMenuOptionGroupData.fromJson(
                    Map<String, dynamic>.from(group),
                  ),
                )
                .toList(growable: false)
          : const [],
    );
  }

  bool _isCurrentSession(int generation) =>
      !_disposed && generation == _sessionGeneration;

  void _setSyncError(String message, {bool conflict = false}) {
    if (_disposed) return;
    _syncError = message;
    _hasSyncConflict = conflict;
    _isSyncing = false;
    notifyListeners();
  }

  void _recordSyncError(Object error, StackTrace stack) {
    AppLogger.warn(
      'StoreCart',
      'Não foi possível sincronizar a sacola.',
      error: error,
      stack: stack,
    );
    _setSyncError(
      error is StoreApiException
          ? error.message
          : 'Não foi possível sincronizar a sacola. Ela continua salva neste aparelho.',
      conflict: error is StoreApiException && error.statusCode == 409,
    );
  }

  void _resetStoreIfEmpty() {
    if (_lines.isNotEmpty) return;
    storeKey = null;
    storeSlug = null;
    storeName = '';
    storePhone = null;
    diningOrderChannel = 'STORE';
    diningTablePublicId = null;
    diningTableLabel = null;
  }

  @override
  void dispose() {
    _disposed = true;
    _sessionGeneration++;
    if (_ownsStoreService) _storeService.dispose();
    super.dispose();
  }
}

class _StoredStoreCart {
  const _StoredStoreCart({
    required this.cart,
    required this.revision,
    required this.pendingSync,
  });

  final Map<String, dynamic>? cart;
  final int revision;
  final bool pendingSync;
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
  String deliveryType = '',
  String deliveryComplement = '',
}) {
  final lines = <String>[
    'Olá! Quero fazer um pedido na *${cart.storeName}*.',
    '',
    '*${delivery ? 'Entrega' : 'Retirada'}*',
  ];
  if (delivery) {
    if (deliveryType.trim().isNotEmpty) {
      lines.add('*Tipo de endereço:* ${deliveryType.trim()}');
    }
    lines.add('*Endereço:* ${address.trim()}');
    if (deliveryComplement.trim().isNotEmpty) {
      lines.add('*Complemento:* ${deliveryComplement.trim()}');
    }
  }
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
