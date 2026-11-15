import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:provider/provider.dart';
import 'package:url_launcher/url_launcher.dart';

import '../services/store_cart.dart';
import '../services/maps_service.dart';
import '../services/store_service.dart';
import 'place_group_config.dart';

class _StorefrontColors {
  static const ink = Color(0xFF3F3F41);
  static const muted = Color(0xFF7A7676);
  static const background = Color(0xFFFFFFFF);
  static const imageFallback = Color(0xFFEDEEF0);
}

class StoreProductPage extends StatefulWidget {
  final PlaceCatalogItem product;
  final String storeKey;
  final String storeName;
  final String? storePhone;
  final String? storeSlug;
  final String? storeType;
  final bool deliveryEnabled;
  final bool readOnly;

  const StoreProductPage({
    super.key,
    required this.product,
    required this.storeKey,
    required this.storeName,
    required this.storePhone,
    this.storeSlug,
    this.storeType,
    this.deliveryEnabled = true,
    this.readOnly = false,
  });

  @override
  State<StoreProductPage> createState() => _StoreProductPageState();
}

class _StoreProductPageState extends State<StoreProductPage> {
  final Map<String, Set<String>> _selectedOptions = {};
  final _noteController = TextEditingController();
  int _quantity = 1;

  @override
  void dispose() {
    _noteController.dispose();
    super.dispose();
  }

  List<PlaceMenuOptionData> get _options => [
    for (final group in widget.product.optionGroups)
      for (final option in group.options)
        if (_selectedOptions[group.id]?.contains(option.id) == true) option,
  ];

  bool get _hasValidSelections => widget.product.optionGroups.every((group) {
    final selected = _selectedOptions[group.id] ?? const <String>{};
    return (!group.required || selected.isNotEmpty) &&
        selected.length <= group.maxSelections;
  });

  int? get _unitPriceCents {
    final base =
        widget.product.priceCents ?? parseStorePriceCents(widget.product.price);
    if (base == null) return null;
    return _options.fold<int>(base, (sum, option) => sum + option.priceCents);
  }

  @override
  Widget build(BuildContext context) {
    final product = widget.product;
    final unitPrice = _unitPriceCents;
    final total = unitPrice == null ? null : unitPrice * _quantity;
    return Scaffold(
      backgroundColor: _StorefrontColors.background,
      appBar: AppBar(title: const Text('Personalizar produto')),
      body: ListView(
        padding: const EdgeInsets.fromLTRB(20, 8, 20, 24),
        children: [
          if (product.image.isNotEmpty)
            ClipRRect(
              borderRadius: BorderRadius.circular(20),
              child: AspectRatio(
                aspectRatio: 1.2,
                child: Image.network(
                  product.image,
                  fit: BoxFit.cover,
                  errorBuilder: (_, _, _) => _imageFallback(),
                ),
              ),
            )
          else
            ClipRRect(
              borderRadius: BorderRadius.circular(20),
              child: AspectRatio(aspectRatio: 1.2, child: _imageFallback()),
            ),
          const SizedBox(height: 18),
          Text(
            product.name,
            style: const TextStyle(
              fontSize: 22,
              fontWeight: FontWeight.w900,
              color: _StorefrontColors.ink,
            ),
          ),
          if (product.description.isNotEmpty) ...[
            const SizedBox(height: 8),
            Text(
              product.description,
              style: const TextStyle(
                fontSize: 15,
                height: 1.4,
                color: _StorefrontColors.muted,
              ),
            ),
          ],
          const SizedBox(height: 12),
          Text(
            unitPrice == null
                ? 'Preço a confirmar'
                : formatStorePrice(unitPrice),
            style: const TextStyle(fontSize: 20, fontWeight: FontWeight.w900),
          ),
          for (final group in product.optionGroups) ...[
            const SizedBox(height: 20),
            _optionGroup(group),
          ],
          const SizedBox(height: 20),
          const Text(
            'Observação',
            style: TextStyle(fontSize: 16, fontWeight: FontWeight.w800),
          ),
          const SizedBox(height: 8),
          TextField(
            controller: _noteController,
            maxLength: 240,
            minLines: 2,
            maxLines: 4,
            decoration: const InputDecoration(
              hintText: 'Algum detalhe para este produto?',
              border: OutlineInputBorder(),
            ),
          ),
          const SizedBox(height: 12),
          Row(
            children: [
              const Expanded(
                child: Text(
                  'Quantidade',
                  style: TextStyle(fontSize: 16, fontWeight: FontWeight.w800),
                ),
              ),
              IconButton(
                tooltip: 'Diminuir quantidade',
                onPressed: _quantity > 1
                    ? () => setState(() => _quantity--)
                    : null,
                icon: const Icon(Icons.remove_circle_outline),
              ),
              Text(
                '$_quantity',
                style: const TextStyle(
                  fontSize: 18,
                  fontWeight: FontWeight.w800,
                ),
              ),
              IconButton(
                tooltip: 'Aumentar quantidade',
                onPressed: _quantity < 99
                    ? () => setState(() => _quantity++)
                    : null,
                icon: const Icon(Icons.add_circle_outline),
              ),
            ],
          ),
        ],
      ),
      bottomNavigationBar: SafeArea(
        minimum: const EdgeInsets.fromLTRB(16, 8, 16, 12),
        child: SizedBox(
          height: 52,
          child: ElevatedButton(
            key: const ValueKey('add-to-cart-button'),
            onPressed: _hasValidSelections && !widget.readOnly
                ? _addToCart
                : null,
            style: widget.storeType == null
                ? null
                : ElevatedButton.styleFrom(
                    backgroundColor: _storeTypeColor(widget.storeType!),
                  ),
            child: Text(
              total == null
                  ? 'Adicionar à sacola'
                  : 'Adicionar à sacola • ${formatStorePrice(total)}',
              textAlign: TextAlign.center,
            ),
          ),
        ),
      ),
    );
  }

  Color _storeTypeColor(String type) => switch (type.toLowerCase()) {
    'market' => const Color(0xFF2563EB),
    'food' || 'restaurant' => const Color(0xFFF97316),
    'pet' => const Color(0xFF7C3AED),
    'pharmacy' => const Color(0xFFEF4444),
    'retail' => const Color(0xFF059669),
    _ => Theme.of(context).colorScheme.primary,
  };

  Widget _optionGroup(PlaceMenuOptionGroupData group) {
    final selected = _selectedOptions[group.id] ?? const <String>{};
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          group.name,
          style: const TextStyle(fontSize: 16, fontWeight: FontWeight.w800),
        ),
        const SizedBox(height: 2),
        Text(
          group.required
              ? 'Obrigatório • escolha até ${group.maxSelections}'
              : 'Opcional • escolha até ${group.maxSelections}',
          style: const TextStyle(fontSize: 13, color: _StorefrontColors.muted),
        ),
        const SizedBox(height: 6),
        if (group.maxSelections == 1)
          RadioGroup<String>(
            groupValue: selected.isEmpty ? null : selected.first,
            onChanged: (value) {
              setState(() {
                _selectedOptions[group.id] = value == null
                    ? <String>{}
                    : <String>{value};
              });
            },
            child: Column(
              children: [
                for (final option in group.options)
                  RadioListTile<String>(
                    contentPadding: EdgeInsets.zero,
                    title: Text(option.name),
                    secondary: option.priceCents > 0
                        ? Text('+${formatStorePrice(option.priceCents)}')
                        : null,
                    value: option.id,
                  ),
              ],
            ),
          )
        else
          for (final option in group.options)
            CheckboxListTile(
              contentPadding: EdgeInsets.zero,
              title: Text(option.name),
              subtitle: option.priceCents > 0
                  ? Text('+${formatStorePrice(option.priceCents)}')
                  : null,
              value: selected.contains(option.id),
              onChanged: (checked) => _toggleOption(group, option, checked),
            ),
      ],
    );
  }

  void _toggleOption(
    PlaceMenuOptionGroupData group,
    PlaceMenuOptionData option,
    bool? checked,
  ) {
    setState(() {
      final selected = Set<String>.from(
        _selectedOptions[group.id] ?? const <String>{},
      );
      if (checked == true) {
        if (selected.length >= group.maxSelections) return;
        selected.add(option.id);
      } else {
        selected.remove(option.id);
      }
      _selectedOptions[group.id] = selected;
    });
  }

  Widget _imageFallback() => Container(
    color: _StorefrontColors.imageFallback,
    alignment: Alignment.center,
    child: const Icon(
      Icons.storefront_rounded,
      size: 56,
      color: _StorefrontColors.ink,
    ),
  );

  Future<void> _addToCart() async {
    final cart = context.read<StoreCart>();
    if (cart.storeKey != null && cart.storeKey != widget.storeKey) {
      final replace = await showDialog<bool>(
        context: context,
        builder: (context) => AlertDialog(
          title: const Text('Trocar de loja?'),
          content: const Text(
            'A sacola atual contém itens de outra loja. Deseja esvaziá-la e continuar?',
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(context, false),
              child: const Text('Cancelar'),
            ),
            FilledButton(
              onPressed: () => Navigator.pop(context, true),
              child: const Text('Trocar'),
            ),
          ],
        ),
      );
      if (replace != true || !mounted) return;
      cart.clear();
    }

    final added = cart.addProduct(
      storeKey: widget.storeKey,
      storeSlug: widget.storeSlug,
      storeName: widget.storeName,
      storePhone: widget.storePhone,
      product: widget.product,
      selectedOptions: _options,
      quantity: _quantity,
      note: _noteController.text,
    );
    if (!added) return;
    if (!mounted) return;
    ScaffoldMessenger.of(
      context,
    ).showSnackBar(const SnackBar(content: Text('Adicionado à sacola')));
    Navigator.of(context).pop();
  }
}

class StoreCartBar extends StatelessWidget {
  final String storeKey;
  final String? storeSlug;
  final bool deliveryEnabled;
  final TokenProvider? tokenProvider;
  final StoreService? storeService;
  final bool compactFooter;

  const StoreCartBar({
    super.key,
    required this.storeKey,
    this.storeSlug,
    this.deliveryEnabled = true,
    this.tokenProvider,
    this.storeService,
    this.compactFooter = false,
  });

  @override
  Widget build(BuildContext context) {
    final cart = Provider.of<StoreCart?>(context);
    if (cart == null || cart.isEmpty || cart.storeKey != storeKey) {
      return const SizedBox.shrink();
    }
    final subtotal = cart.subtotalCents;
    return SafeArea(
      minimum: EdgeInsets.fromLTRB(
        16,
        compactFooter ? 4 : 8,
        16,
        compactFooter ? 4 : 12,
      ),
      child: SizedBox(
        height: 54,
        child: ElevatedButton(
          onPressed: () => Navigator.of(context).push(
            MaterialPageRoute<void>(
              builder: (_) => StoreCartPage(
                storeSlug: storeSlug ?? cart.storeSlug,
                deliveryEnabled: deliveryEnabled,
                tokenProvider: tokenProvider,
                storeService: storeService,
              ),
            ),
          ),
          child: Row(
            children: [
              const Icon(Icons.shopping_bag_outlined),
              const SizedBox(width: 10),
              Expanded(child: Text('Ver sacola • ${cart.itemCount} itens')),
              if (subtotal != null) Text(formatStorePrice(subtotal)),
            ],
          ),
        ),
      ),
    );
  }
}

class StoreCartPage extends StatefulWidget {
  final Future<bool> Function(Uri uri)? launchWhatsApp;
  final String? storeSlug;
  final bool deliveryEnabled;
  final TokenProvider? tokenProvider;
  final StoreService? storeService;

  const StoreCartPage({
    super.key,
    this.launchWhatsApp,
    this.storeSlug,
    this.deliveryEnabled = true,
    this.tokenProvider,
    this.storeService,
  });

  @override
  State<StoreCartPage> createState() => _StoreCartPageState();
}

class _StoreCartPageState extends State<StoreCartPage> {
  final _addressController = TextEditingController();
  final _noteController = TextEditingController();
  bool _delivery = true;
  bool _sending = false;

  @override
  void initState() {
    super.initState();
    _delivery = widget.deliveryEnabled;
  }

  @override
  void dispose() {
    _addressController.dispose();
    _noteController.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final cart = context.watch<StoreCart>();
    final phone = normalizeWhatsAppNumber(cart.storePhone);
    return Scaffold(
      backgroundColor: _StorefrontColors.background,
      appBar: AppBar(
        title: const Text('Sua sacola'),
        actions: [
          if (!cart.isEmpty)
            IconButton(
              tooltip: 'Esvaziar sacola',
              onPressed: cart.clear,
              icon: const Icon(Icons.delete_outline),
            ),
        ],
      ),
      body: cart.isEmpty
          ? const Center(child: Text('Sua sacola está vazia.'))
          : ListView(
              padding: const EdgeInsets.fromLTRB(16, 8, 16, 24),
              children: [
                Text(
                  cart.storeName,
                  style: const TextStyle(
                    fontSize: 19,
                    fontWeight: FontWeight.w900,
                  ),
                ),
                const SizedBox(height: 12),
                for (final (index, line) in cart.lines.indexed)
                  _cartLine(context, cart, index, line),
                const SizedBox(height: 18),
                const Text(
                  'Como receber?',
                  style: TextStyle(fontSize: 17, fontWeight: FontWeight.w800),
                ),
                const SizedBox(height: 8),
                if (widget.deliveryEnabled)
                  SegmentedButton<bool>(
                    segments: const [
                      ButtonSegment(
                        value: true,
                        icon: Icon(Icons.delivery_dining),
                        label: Text('Entrega'),
                      ),
                      ButtonSegment(
                        value: false,
                        icon: Icon(Icons.storefront_outlined),
                        label: Text('Retirada'),
                      ),
                    ],
                    selected: {_delivery},
                    onSelectionChanged: (value) =>
                        setState(() => _delivery = value.first),
                  ),
                if (_delivery) ...[
                  const SizedBox(height: 12),
                  TextField(
                    controller: _addressController,
                    maxLength: 200,
                    textInputAction: TextInputAction.next,
                    decoration: const InputDecoration(
                      labelText: 'Endereço para entrega',
                      hintText: 'Rua, número, bairro e complemento',
                      border: OutlineInputBorder(),
                    ),
                  ),
                  const Text(
                    'A loja confirmará a taxa de entrega pelo WhatsApp.',
                    style: TextStyle(color: _StorefrontColors.muted),
                  ),
                ],
                const SizedBox(height: 12),
                TextField(
                  controller: _noteController,
                  maxLength: 240,
                  minLines: 2,
                  maxLines: 4,
                  decoration: const InputDecoration(
                    labelText: 'Observação do pedido',
                    hintText: 'Instruções para a loja',
                    border: OutlineInputBorder(),
                  ),
                ),
                const SizedBox(height: 14),
                _summary(cart),
                if (phone == null) ...[
                  const SizedBox(height: 12),
                  const Text(
                    'Esta loja ainda não tem um número de WhatsApp válido cadastrado.',
                    style: TextStyle(color: Colors.red),
                  ),
                ],
                const SizedBox(height: 12),
                const Text(
                  'O pagamento será combinado diretamente com a loja. Nenhum pagamento é feito pelo aplicativo.',
                  style: TextStyle(
                    color: _StorefrontColors.muted,
                    fontSize: 13,
                  ),
                ),
              ],
            ),
      bottomNavigationBar: cart.isEmpty
          ? null
          : SafeArea(
              minimum: const EdgeInsets.fromLTRB(16, 8, 16, 12),
              child: SizedBox(
                height: 54,
                child: ElevatedButton.icon(
                  onPressed: phone == null || _sending ? null : _sendOrder,
                  icon: _sending
                      ? const SizedBox(
                          width: 18,
                          height: 18,
                          child: CircularProgressIndicator(strokeWidth: 2),
                        )
                      : const Icon(Icons.chat_rounded),
                  label: const Text('Enviar pedido pelo WhatsApp'),
                ),
              ),
            ),
    );
  }

  Widget _cartLine(
    BuildContext context,
    StoreCart cart,
    int index,
    StoreCartLine line,
  ) {
    final lineTotal = line.unitPriceCents == null
        ? null
        : line.unitPriceCents! * line.quantity;
    return Card(
      margin: const EdgeInsets.only(bottom: 8),
      child: Padding(
        padding: const EdgeInsets.all(12),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              line.product.name,
              style: const TextStyle(fontWeight: FontWeight.w800),
            ),
            if (line.selectedOptions.isNotEmpty)
              Text(
                line.selectedOptions.map((option) => option.name).join(', '),
              ),
            if (line.note.isNotEmpty)
              Text(
                'Observação: ${line.note}',
                style: const TextStyle(color: _StorefrontColors.muted),
              ),
            const SizedBox(height: 4),
            Row(
              children: [
                IconButton(
                  tooltip: 'Diminuir quantidade',
                  onPressed: () =>
                      cart.updateQuantity(index, line.quantity - 1),
                  icon: const Icon(Icons.remove_circle_outline),
                ),
                Text(
                  '${line.quantity}',
                  style: const TextStyle(fontWeight: FontWeight.w800),
                ),
                IconButton(
                  tooltip: 'Aumentar quantidade',
                  onPressed: line.quantity < 99
                      ? () => cart.updateQuantity(index, line.quantity + 1)
                      : null,
                  icon: const Icon(Icons.add_circle_outline),
                ),
                const Spacer(),
                Text(
                  lineTotal == null
                      ? 'Preço a confirmar'
                      : formatStorePrice(lineTotal),
                ),
              ],
            ),
          ],
        ),
      ),
    );
  }

  Widget _summary(StoreCart cart) {
    final subtotal = cart.subtotalCents;
    return Column(
      children: [
        Row(
          children: [
            const Expanded(child: Text('Subtotal dos itens')),
            Text(subtotal == null ? 'A confirmar' : formatStorePrice(subtotal)),
          ],
        ),
        if (_delivery)
          const Padding(
            padding: EdgeInsets.only(top: 6),
            child: Row(
              children: [
                Expanded(child: Text('Taxa de entrega')),
                Text('A confirmar'),
              ],
            ),
          ),
      ],
    );
  }

  Future<void> _sendOrder() async {
    if (_delivery && _addressController.text.trim().isEmpty) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Informe o endereço para entrega.')),
      );
      return;
    }
    final cart = context.read<StoreCart>();
    final message = buildStoreOrderMessage(
      cart: cart,
      delivery: _delivery,
      address: _addressController.text,
      note: _noteController.text,
    );
    final uri = buildWhatsAppOrderUri(phone: cart.storePhone, message: message);
    if (uri == null) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('O WhatsApp da loja não é válido.')),
      );
      return;
    }

    setState(() => _sending = true);
    try {
      final launched =
          await (widget.launchWhatsApp ??
              (uri) =>
                  launchUrl(uri, mode: LaunchMode.externalApplication))(uri);
      if (!mounted) return;
      if (!launched) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(
            content: Text('Não foi possível abrir o WhatsApp neste aparelho.'),
          ),
        );
      }
    } on PlatformException {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text('O aparelho não conseguiu abrir o WhatsApp.'),
        ),
      );
    } finally {
      if (mounted) setState(() => _sending = false);
    }
  }
}
