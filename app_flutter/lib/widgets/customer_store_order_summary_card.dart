import 'package:flutter/material.dart';
import 'package:intl/intl.dart';

import '../models/store.dart';
import '../theme/app_appearance.dart';
import 'fresh_buyer_storefront_widgets.dart';

class CustomerStoreOrderSummaryCard extends StatelessWidget {
  const CustomerStoreOrderSummaryCard({
    super.key,
    required this.order,
    required this.storeName,
    required this.statusLabel,
    this.deliveryAddress,
    this.initiallyExpanded = false,
  });

  final StoreOrderTracking order;
  final String storeName;
  final String statusLabel;
  final String? deliveryAddress;
  final bool initiallyExpanded;

  StoreOrderItemSummary? get _firstItem =>
      order.items.isEmpty ? null : order.items.first;

  String _currency(int cents) =>
      NumberFormat.currency(locale: 'pt_BR', symbol: 'R\$').format(cents / 100);

  String _paymentMethodLabel(String method) => switch (method) {
    'CASH_ON_DELIVERY' => 'Dinheiro na entrega',
    'MERCADOPAGO_PIX' || 'PIX' => 'Pix',
    'MERCADOPAGO_CARD' || 'CARD' => 'Cartão',
    'CONTACT_STORE' => 'Pagamento combinado com a loja',
    _ => method,
  };

  String _paymentStatusLabel(String status) => switch (status) {
    'PAID' => 'Pago',
    'PENDING' => 'Aguardando pagamento',
    'FAILED' => 'Pagamento não aprovado',
    'UNPAID' => 'Não pago',
    _ => status,
  };

  @override
  Widget build(BuildContext context) {
    final firstItem = _firstItem;
    final imageUrl = firstItem == null
        ? order.store.imageUrl
        : firstItem.imageUrl;
    final description = firstItem?.description;
    final subtitle = [
      if (description?.isNotEmpty == true) description!,
      '$storeName • $statusLabel',
    ].join('\n');
    final itemsSubtotalCents = order.items.fold<int>(
      0,
      (subtotal, item) => subtotal + item.quantity * item.unitPriceCents,
    );

    return Card(
      margin: EdgeInsets.zero,
      color: AppAppearance.surface,
      elevation: AppAppearance.layoutSize0,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(AppAppearance.radiusDialog),
        side: const BorderSide(color: AppAppearance.colorFFE7E7E7),
      ),
      clipBehavior: Clip.antiAlias,
      child: ExpansionTile(
        key: PageStorageKey<String>('store-order-details-${order.id}'),
        initiallyExpanded: initiallyExpanded,
        tilePadding: const EdgeInsets.symmetric(
          horizontal: AppAppearance.spacing14,
          vertical: AppAppearance.spacing6,
        ),
        childrenPadding: const EdgeInsets.fromLTRB(
          AppAppearance.spacing14,
          AppAppearance.spacing0,
          AppAppearance.spacing14,
          AppAppearance.spacing14,
        ),
        leading: _orderImage(
          imageUrl,
          size: AppAppearance.layoutSize64,
          productName: firstItem?.productName ?? '',
        ),
        title: Text(
          firstItem == null
              ? 'Seu pedido'
              : '${firstItem.quantity}x ${firstItem.productName}',
          maxLines: 1,
          overflow: TextOverflow.ellipsis,
          style: const TextStyle(
            color: AppAppearance.ink,
            fontWeight: AppAppearance.fontWeightExtraBold,
          ),
        ),
        subtitle: Padding(
          padding: const EdgeInsets.only(top: AppAppearance.spacing4),
          child: Text(
            subtitle,
            maxLines: 2,
            overflow: TextOverflow.ellipsis,
            style: const TextStyle(height: AppAppearance.layoutSize1_3),
          ),
        ),
        children: [
          const Divider(height: AppAppearance.layoutSize12),
          Align(
            alignment: Alignment.centerLeft,
            child: Text(
              'Itens do pedido',
              style: Theme.of(context).textTheme.titleSmall?.copyWith(
                fontWeight: AppAppearance.fontWeightExtraBold,
              ),
            ),
          ),
          const SizedBox(height: AppAppearance.layoutSize8),
          if (order.items.isEmpty)
            const Align(
              alignment: Alignment.centerLeft,
              child: Text('Os itens deste pedido não estão disponíveis.'),
            )
          else
            for (final item in order.items) _itemDetails(item),
          const Divider(height: AppAppearance.layoutSize20),
          _detailRow('Loja', storeName),
          if (deliveryAddress?.isNotEmpty == true)
            _detailRow(
              order.deliveryMethod == 'PICKUP'
                  ? 'Endereço para retirada'
                  : 'Endereço de entrega',
              deliveryAddress!,
            ),
          _detailRow('Pagamento', _paymentMethodLabel(order.paymentMethod)),
          _detailRow(
            'Situação do pagamento',
            _paymentStatusLabel(order.paymentStatus),
          ),
          if (order.deliveryMethod != 'PICKUP')
            _detailRow(
              'Taxa de entrega',
              order.deliveryFeeCents == 0
                  ? 'Grátis'
                  : _currency(order.deliveryFeeCents),
            ),
          _detailRow('Subtotal dos itens', _currency(itemsSubtotalCents)),
          if (order.notes?.isNotEmpty == true)
            _detailRow('Observação do pedido', order.notes!),
          if (order.createdAt != null)
            _detailRow(
              'Feito em',
              DateFormat(
                'dd/MM/yyyy \'às\' HH:mm',
              ).format(order.createdAt!.toLocal()),
            ),
          _detailRow('Código para consulta', order.id),
          const Divider(height: AppAppearance.layoutSize20),
          _detailRow('Total', _currency(order.totalCents), emphasize: true),
        ],
      ),
    );
  }

  Widget _itemDetails(StoreOrderItemSummary item) {
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: AppAppearance.spacing6),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          _orderImage(
            item.imageUrl,
            size: AppAppearance.layoutSize44,
            productName: item.productName,
          ),
          const SizedBox(width: AppAppearance.layoutSize10),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  '${item.quantity}x ${item.productName}',
                  style: const TextStyle(
                    fontWeight: AppAppearance.fontWeightBold,
                  ),
                ),
                if (item.variantName?.isNotEmpty == true)
                  Text('Opção: ${item.variantName}'),
                Text(
                  '${item.quantity} un. × ${_currency(item.unitPriceCents)}',
                  style: const TextStyle(
                    color: AppAppearance.paletteBlack54,
                    fontSize: AppAppearance.fontSizeCaption,
                  ),
                ),
                if (item.productId?.isNotEmpty == true)
                  Text(
                    'Código do produto: ${item.productId}',
                    style: const TextStyle(
                      color: AppAppearance.paletteBlack54,
                      fontSize: AppAppearance.fontSizeCaption,
                    ),
                  ),
                if (item.description?.isNotEmpty == true)
                  Text(item.description!),
                if (item.notes?.isNotEmpty == true)
                  Text('Observação: ${item.notes}'),
              ],
            ),
          ),
          const SizedBox(width: AppAppearance.layoutSize8),
          Text(_currency(item.quantity * item.unitPriceCents)),
        ],
      ),
    );
  }

  Widget _detailRow(String label, String value, {bool emphasize = false}) {
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: AppAppearance.spacing4),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Expanded(
            child: Text(
              label,
              style: TextStyle(
                color: emphasize
                    ? AppAppearance.ink
                    : AppAppearance.paletteBlack54,
                fontWeight: emphasize
                    ? AppAppearance.fontWeightExtraBold
                    : AppAppearance.fontWeightMedium,
              ),
            ),
          ),
          const SizedBox(width: AppAppearance.layoutSize12),
          Flexible(
            child: Text(
              value,
              textAlign: TextAlign.end,
              style: TextStyle(
                color: AppAppearance.ink,
                fontWeight: emphasize
                    ? AppAppearance.fontWeightBlack
                    : AppAppearance.fontWeightSemiBold,
              ),
            ),
          ),
        ],
      ),
    );
  }

  Widget _orderImage(
    String? imageUrl, {
    required double size,
    required String productName,
  }) {
    return ClipRRect(
      borderRadius: BorderRadius.circular(AppAppearance.radiusSmall),
      child: SizedBox(
        width: size,
        height: size,
        child: productName.isEmpty
            ? imageUrl == null
                  ? _imagePlaceholder()
                  : Image.network(
                      imageUrl,
                      fit: BoxFit.cover,
                      errorBuilder: (_, _, _) => _imagePlaceholder(),
                    )
            : StorefrontProductImage(
                productName: productName,
                category: '',
                imageUrl: imageUrl,
              ),
      ),
    );
  }

  Widget _imagePlaceholder() => Container(
    color: AppAppearance.colorFFF0F1F2,
    alignment: Alignment.center,
    child: const Icon(
      Icons.storefront_outlined,
      color: AppAppearance.ink,
      size: AppAppearance.layoutSize28,
    ),
  );
}
