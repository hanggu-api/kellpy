const _paymentAccountStatuses = {
  'NOT_CONNECTED',
  'CONNECTING',
  'PENDING_VERIFICATION',
  'ACTION_REQUIRED',
  'READY',
  'RESTRICTED',
  'ERROR',
};
const _paymentAccountContexts = {'driver', 'merchant'};
const _paymentProviders = {'mercadopago', 'stripe'};
const _requirementStatuses = {'PENDING', 'COMPLETE'};

const _walletEntryStatuses = {
  'PENDING',
  'AVAILABLE',
  'BLOCKED',
  'PAID_OUT',
  'REVERSED',
  'FAILED',
};

const _walletEntryKinds = {
  'RIDE_EARNING',
  'DELIVERY_EARNING',
  'STORE_SALE',
  'SERVICE_EARNING',
  'TIP',
  'PLATFORM_FEE',
  'PAYMENT_FEE',
  'REFUND',
  'CHARGEBACK',
  'PAYOUT',
  'ADJUSTMENT',
  'POINT_CHARGE',
};

const _paymentAccountCapabilities = {
  'CHARGE',
  'RECEIVE',
  'PAYOUT',
  'POINT',
  'SAVED_PAYMENT_METHOD',
};

const _paymentAccountActions = {
  'CONNECT',
  'SYNC',
  'SELECT_TERMINAL',
  'OPEN_VERIFICATION',
};

const _walletActions = {'REQUEST_PAYOUT', 'OPEN_ACCOUNT'};

Map<String, dynamic> _map(Object? value, String label) {
  if (value is! Map) {
    throw FormatException('$label está em formato inválido.');
  }
  return Map<String, dynamic>.from(value);
}

String _requiredString(Map<String, dynamic> json, String key) {
  final value = json[key];
  if (value is! String || value.trim().isEmpty) {
    throw FormatException('$key está ausente ou inválido.');
  }
  return value;
}

int _nonNegativeInteger(Map<String, dynamic> json, String key) {
  final value = json[key];
  if (value is! int || value < 0) {
    throw FormatException('$key deve ser um inteiro não negativo.');
  }
  return value;
}

String? _optionalString(Map<String, dynamic> json, String key) {
  final value = json[key];
  if (value == null) return null;
  if (value is! String) throw FormatException('$key está em formato inválido.');
  return value;
}

DateTime _dateTime(Map<String, dynamic> json, String key) {
  final value = _requiredString(json, key);
  final parsed = DateTime.tryParse(value);
  if (parsed == null) throw FormatException('$key está em formato inválido.');
  return parsed;
}

List<String> _knownStrings(Object? value, Set<String> allowed, String label) {
  if (value is! List || !value.every((item) => item is String)) {
    throw FormatException('$label está em formato inválido.');
  }
  return value.whereType<String>().where(allowed.contains).toList();
}

class PaymentAccountRequirement {
  const PaymentAccountRequirement({
    required this.id,
    required this.label,
    required this.status,
    this.action,
  });

  final String id;
  final String label;
  final String status;
  final String? action;

  factory PaymentAccountRequirement.fromJson(Object? value) {
    final json = _map(value, 'Requisito de pagamento');
    final action = _optionalString(json, 'action');
    final status = _requiredString(json, 'status');
    if (!_requirementStatuses.contains(status)) {
      throw const FormatException('Estado do requisito desconhecido.');
    }
    return PaymentAccountRequirement(
      id: _requiredString(json, 'id'),
      label: _requiredString(json, 'label'),
      status: status,
      action: action != null && _paymentAccountActions.contains(action)
          ? action
          : null,
    );
  }
}

class PaymentAccount {
  const PaymentAccount({
    required this.accountId,
    required this.context,
    required this.provider,
    required this.capabilities,
    required this.status,
    required this.requirements,
    required this.actions,
    required this.updatedAt,
  });

  final String accountId;
  final String context;
  final String provider;
  final List<String> capabilities;
  final String status;
  final List<PaymentAccountRequirement> requirements;
  final List<String> actions;
  final DateTime? updatedAt;

  factory PaymentAccount.fromJson(Object? value) {
    final json = _map(value, 'Conta de pagamento');
    final status = _requiredString(json, 'status');
    if (!_paymentAccountStatuses.contains(status) ||
        !_paymentAccountContexts.contains(json['context']) ||
        !_paymentProviders.contains(json['provider'])) {
      throw const FormatException('Estado da conta de pagamento desconhecido.');
    }
    final requirements = json['requirements'];
    if (requirements is! List) {
      throw const FormatException('Requisitos da conta estão inválidos.');
    }
    final rawUpdatedAt = _optionalString(json, 'updatedAt');
    final updatedAt = rawUpdatedAt == null
        ? null
        : DateTime.tryParse(rawUpdatedAt);
    if (rawUpdatedAt != null && updatedAt == null) {
      throw const FormatException('Data da conta de pagamento inválida.');
    }
    return PaymentAccount(
      accountId: _requiredString(json, 'accountId'),
      context: _requiredString(json, 'context'),
      provider: _requiredString(json, 'provider'),
      capabilities: _knownStrings(
        json['capabilities'],
        _paymentAccountCapabilities,
        'Capacidades da conta',
      ),
      status: status,
      requirements: requirements
          .map(PaymentAccountRequirement.fromJson)
          .toList(growable: false),
      actions: _knownStrings(
        json['actions'],
        _paymentAccountActions,
        'Ações da conta',
      ),
      updatedAt: updatedAt,
    );
  }
}

class PaymentAccountCollection {
  const PaymentAccountCollection({
    required this.context,
    required this.accounts,
    required this.updatedAt,
  });

  final String context;
  final List<PaymentAccount> accounts;
  final DateTime updatedAt;

  factory PaymentAccountCollection.fromJson(Object? value) {
    final json = _map(value, 'Contas de pagamento');
    if (json['schemaVersion'] != 1) {
      throw const FormatException(
        'Versão de contas de pagamento incompatível.',
      );
    }
    final accounts = json['accounts'];
    if (accounts is! List) {
      throw const FormatException('Lista de contas está inválida.');
    }
    final context = _requiredString(json, 'context');
    if (!_paymentAccountContexts.contains(context)) {
      throw const FormatException('Contexto de pagamento desconhecido.');
    }
    final parsedAccounts = accounts
        .map(PaymentAccount.fromJson)
        .toList(growable: false);
    if (parsedAccounts.any((account) => account.context != context)) {
      throw const FormatException('Contextos de conta inconsistentes.');
    }
    return PaymentAccountCollection(
      context: context,
      accounts: parsedAccounts,
      updatedAt: _dateTime(json, 'updatedAt'),
    );
  }
}

class WalletSnapshot {
  const WalletSnapshot({
    required this.walletId,
    required this.currency,
    required this.availableCents,
    required this.pendingCents,
    required this.blockedCents,
    required this.actions,
    required this.balanceMeaning,
    required this.payoutTracking,
    required this.updatedAt,
  });

  final String walletId;
  final String currency;
  final int availableCents;
  final int pendingCents;
  final int blockedCents;
  final List<String> actions;
  final String balanceMeaning;
  final String payoutTracking;
  final DateTime updatedAt;

  factory WalletSnapshot.fromJson(Object? value) {
    final json = _map(value, 'Resumo financeiro');
    if (json['schemaVersion'] != 1 ||
        json['currency'] != 'BRL' ||
        json['balanceMeaning'] !=
            'CONFIRMED_DOMAIN_RECEIPTS_NOT_PAYOUT_ELIGIBILITY') {
      throw const FormatException('Resumo financeiro incompatível.');
    }
    final payoutTracking = _requiredString(json, 'payoutTracking');
    if (!{
      'PROVIDER_MANAGED',
      'STRIPE',
      'NOT_CONNECTED',
    }.contains(payoutTracking)) {
      throw const FormatException('Origem do acompanhamento inválida.');
    }
    return WalletSnapshot(
      walletId: _requiredString(json, 'walletId'),
      currency: 'BRL',
      availableCents: _nonNegativeInteger(json, 'availableCents'),
      pendingCents: _nonNegativeInteger(json, 'pendingCents'),
      blockedCents: _nonNegativeInteger(json, 'blockedCents'),
      actions: _knownStrings(
        json['actions'],
        _walletActions,
        'Ações da carteira',
      ),
      balanceMeaning: _requiredString(json, 'balanceMeaning'),
      payoutTracking: payoutTracking,
      updatedAt: _dateTime(json, 'updatedAt'),
    );
  }
}

class WalletEntry {
  const WalletEntry({
    required this.id,
    required this.occurredAt,
    required this.kind,
    required this.status,
    required this.amountCents,
    required this.feeCents,
    required this.netCents,
    required this.referenceType,
    required this.referenceId,
    required this.description,
  });

  final String id;
  final DateTime occurredAt;
  final String kind;
  final String status;
  final int amountCents;
  final int feeCents;
  final int netCents;
  final String referenceType;
  final String referenceId;
  final String description;

  factory WalletEntry.fromJson(Object? value) {
    final json = _map(value, 'Lançamento financeiro');
    final kind = _requiredString(json, 'kind');
    final status = _requiredString(json, 'status');
    if (!_walletEntryKinds.contains(kind) ||
        !_walletEntryStatuses.contains(status) ||
        json['currency'] != 'BRL') {
      throw const FormatException('Lançamento financeiro incompatível.');
    }
    final reference = _map(json['reference'], 'Referência financeira');
    return WalletEntry(
      id: _requiredString(json, 'id'),
      occurredAt: _dateTime(json, 'occurredAt'),
      kind: kind,
      status: status,
      amountCents: _nonNegativeInteger(json, 'amountCents'),
      feeCents: _nonNegativeInteger(json, 'feeCents'),
      netCents: _nonNegativeInteger(json, 'netCents'),
      referenceType: _requiredString(reference, 'type'),
      referenceId: _requiredString(reference, 'id'),
      description: _requiredString(json, 'description'),
    );
  }
}

class WalletEntryPage {
  const WalletEntryPage({
    required this.entries,
    required this.hasMore,
    required this.nextCursor,
  });

  final List<WalletEntry> entries;
  final bool hasMore;
  final String? nextCursor;

  factory WalletEntryPage.fromJson(Object? value) {
    final json = _map(value, 'Extrato financeiro');
    if (json['schemaVersion'] != 1 ||
        json['hasMore'] is! bool ||
        json['entries'] is! List) {
      throw const FormatException('Extrato financeiro incompatível.');
    }
    final nextCursor = _optionalString(json, 'nextCursor');
    if (json['hasMore'] == true && nextCursor == null) {
      throw const FormatException('Cursor do extrato está ausente.');
    }
    return WalletEntryPage(
      entries: (json['entries'] as List)
          .map(WalletEntry.fromJson)
          .toList(growable: false),
      hasMore: json['hasMore'] as bool,
      nextCursor: nextCursor,
    );
  }
}

class WalletPayout {
  const WalletPayout({
    required this.id,
    required this.amountCents,
    required this.currency,
    required this.status,
    required this.arrivalDate,
    required this.createdAt,
  });

  final String id;
  final int amountCents;
  final String currency;
  final String status;
  final DateTime? arrivalDate;
  final DateTime createdAt;

  factory WalletPayout.fromJson(Object? value) {
    final json = _map(value, 'Repasse');
    final currency = _requiredString(json, 'currency');
    final status = _requiredString(json, 'status');
    if (currency != 'brl' ||
        !{
          'PENDING',
          'IN_TRANSIT',
          'PAID_OUT',
          'FAILED',
          'CANCELED',
        }.contains(status)) {
      throw const FormatException('Repasse incompatível.');
    }
    final rawArrivalDate = _optionalString(json, 'arrivalDate');
    final arrivalDate = rawArrivalDate == null
        ? null
        : DateTime.tryParse(rawArrivalDate);
    if (rawArrivalDate != null && arrivalDate == null) {
      throw const FormatException('Data do repasse inválida.');
    }
    return WalletPayout(
      id: _requiredString(json, 'stripePayoutId'),
      amountCents: _nonNegativeInteger(json, 'amountCents'),
      currency: currency,
      status: status,
      arrivalDate: arrivalDate,
      createdAt: _dateTime(json, 'createdAt'),
    );
  }
}

class WalletPayoutPage {
  const WalletPayoutPage({
    required this.trackingAvailable,
    required this.trackingSource,
    required this.message,
    required this.payouts,
    required this.hasMore,
    required this.nextCursor,
    required this.stale,
    required this.syncWarning,
    required this.updatedAt,
  });

  final bool trackingAvailable;
  final String trackingSource;
  final String? message;
  final List<WalletPayout> payouts;
  final bool hasMore;
  final String? nextCursor;
  final bool stale;
  final String? syncWarning;
  final DateTime? updatedAt;

  factory WalletPayoutPage.fromJson(Object? value) {
    final json = _map(value, 'Repasses');
    if (json['schemaVersion'] != 1 ||
        json['trackingAvailable'] is! bool ||
        json['hasMore'] is! bool ||
        json['payouts'] is! List ||
        (json['stale'] != null && json['stale'] is! bool) ||
        !{'STRIPE', 'MERCADOPAGO'}.contains(json['trackingSource'])) {
      throw const FormatException('Acompanhamento de repasses incompatível.');
    }
    final nextCursor = _optionalString(json, 'nextCursor');
    if (json['hasMore'] == true && nextCursor == null) {
      throw const FormatException('Cursor dos repasses está ausente.');
    }
    final rawUpdatedAt = _optionalString(json, 'updatedAt');
    final updatedAt = rawUpdatedAt == null
        ? null
        : DateTime.tryParse(rawUpdatedAt);
    if (rawUpdatedAt != null && updatedAt == null) {
      throw const FormatException('Data de sincronização inválida.');
    }
    return WalletPayoutPage(
      trackingAvailable: json['trackingAvailable'] as bool,
      trackingSource: json['trackingSource'] as String,
      message: _optionalString(json, 'message'),
      payouts: (json['payouts'] as List)
          .map(WalletPayout.fromJson)
          .toList(growable: false),
      hasMore: json['hasMore'] as bool,
      nextCursor: nextCursor,
      stale: json['stale'] as bool? ?? false,
      syncWarning: _optionalString(json, 'syncWarning'),
      updatedAt: updatedAt,
    );
  }
}
