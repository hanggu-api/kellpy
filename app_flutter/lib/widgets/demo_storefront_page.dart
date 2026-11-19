import 'package:flutter/material.dart';
import 'package:url_launcher/url_launcher.dart';

import '../services/maps_service.dart';
import '../services/store_cart.dart';
import '../theme/app_appearance.dart';
import 'demo_store_data.dart';
import 'place_group_config.dart';
import 'storefront_pages.dart';

class DemoStorefrontPage extends StatefulWidget {
  final DemoStore store;

  const DemoStorefrontPage({super.key, required this.store});

  @override
  State<DemoStorefrontPage> createState() => _DemoStorefrontPageState();
}

class _DemoStorefrontPageState extends State<DemoStorefrontPage> {
  String _selectedCategory = 'Todos';

  PlaceCatalogItem _toCatalogItem(DemoStoreProduct product) => PlaceCatalogItem(
    productKey: product.id,
    name: product.name,
    description: product.description,
    image: '',
    price: product.priceCents == null
        ? 'Preço a confirmar'
        : formatStorePrice(product.priceCents!),
    category: product.category,
    priceCents: product.priceCents,
    optionGroups: [
      for (final group in product.optionGroups)
        PlaceMenuOptionGroupData(
          id: group.id,
          name: group.name,
          required: group.required,
          maxSelections: group.maxSelections,
          options: [
            for (final option in group.options)
              PlaceMenuOptionData(
                id: option.id,
                name: option.name,
                priceCents: option.priceCents,
              ),
          ],
        ),
    ],
  );

  Future<void> _openWhatsApp(BuildContext context, String message) async {
    final uri = buildWhatsAppOrderUri(
      phone: demoStoreWhatsAppNumber,
      message: message,
    );
    if (uri == null) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Número do WhatsApp indisponível.')),
      );
      return;
    }
    final launched = await launchUrl(uri, mode: LaunchMode.externalApplication);
    if (!launched && context.mounted) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Não foi possível abrir o WhatsApp.')),
      );
    }
  }

  String _primaryActionLabel() {
    switch (widget.store.kind) {
      case DemoStoreKind.general:
        return 'Ver itens e montar lista';
      case DemoStoreKind.construction:
        return 'Solicitar orçamento';
      case DemoStoreKind.pharmacy:
        return 'Consultar disponibilidade';
      case DemoStoreKind.food:
        return 'Fazer pedido';
      case DemoStoreKind.barber:
        return 'Agendar horário';
      case DemoStoreKind.psychology:
        return 'Agendar consulta';
      case DemoStoreKind.aesthetics:
        return 'Quero um atendimento';
    }
  }

  String _primaryActionMessage() {
    final name = widget.store.name;
    switch (widget.store.kind) {
      case DemoStoreKind.general:
        return 'Olá! Quero ver os itens disponíveis em $name e montar a minha lista de interesse.';
      case DemoStoreKind.construction:
        return 'Olá! Quero confirmar materiais, prazo e orçamento em $name.';
      case DemoStoreKind.pharmacy:
        return 'Olá! Quero consultar disponibilidade, entrega e necessidade de receita em $name.';
      case DemoStoreKind.food:
        return 'Olá! Quero ver o cardápio e confirmar pedido para entrega ou retirada em $name.';
      case DemoStoreKind.barber:
        return 'Olá! Quero agendar um horário no salão $name.';
      case DemoStoreKind.psychology:
        return 'Olá! Quero saber sobre a disponibilidade e agendar uma consulta em $name.';
      case DemoStoreKind.aesthetics:
        return 'Olá! Quero agendar um atendimento e confirmar a melhor opção em $name.';
    }
  }

  @override
  Widget build(BuildContext context) {
    final store = widget.store;
    final products = store.products
        .where((product) => product.available)
        .map(_toCatalogItem)
        .toList();
    final categories = <String>{'Todos'}
      ..addAll(products.map((product) => product.category));
    final filteredProducts = _selectedCategory == 'Todos'
        ? products
        : products
              .where((product) => product.category == _selectedCategory)
              .toList();

    return FreshBuyerStorefrontTheme.wrap(
      context,
      Scaffold(
        appBar: AppBar(
          title: Text(store.name),
          actions: [
            Padding(
              padding: const EdgeInsets.only(right: AppAppearance.spacing12),
              child: Container(
                padding: const EdgeInsets.symmetric(
                  horizontal: AppAppearance.spacing10,
                  vertical: AppAppearance.spacing6,
                ),
                decoration: BoxDecoration(
                  color: AppAppearance.paletteOrange.shade50,
                  borderRadius: BorderRadius.circular(AppAppearance.radiusPill),
                ),
                child: const Text(
                  'Demonstração',
                  style: TextStyle(
                    fontSize: AppAppearance.fontSizeCaptionSmall,
                    fontWeight: AppAppearance.fontWeightExtraBold,
                    color: AppAppearance.colorFF9A4D00,
                  ),
                ),
              ),
            ),
          ],
        ),
        body: CustomScrollView(
          slivers: [
            SliverToBoxAdapter(
              child: Padding(
                padding: EdgeInsets.fromLTRB(
                  AppAppearance.pageGutter(context),
                  AppAppearance.spacing16,
                  AppAppearance.pageGutter(context),
                  AppAppearance.spacing0,
                ),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Container(
                      width: double.infinity,
                      padding: const EdgeInsets.all(AppAppearance.spacing20),
                      decoration: BoxDecoration(
                        gradient: LinearGradient(
                          colors: [
                            store.accent,
                            store.accent.withValues(alpha: 0.8),
                          ],
                          begin: Alignment.topLeft,
                          end: Alignment.bottomRight,
                        ),
                        borderRadius: BorderRadius.circular(
                          AppAppearance.radiusDialog,
                        ),
                      ),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Row(
                            children: [
                              CircleAvatar(
                                radius: 30,
                                backgroundColor: AppAppearance.paletteWhite
                                    .withValues(alpha: 0.2),
                                child: Icon(
                                  store.icon,
                                  size: AppAppearance.layoutSize28,
                                  color: AppAppearance.paletteWhite,
                                ),
                              ),
                              const SizedBox(width: AppAppearance.layoutSize14),
                              Expanded(
                                child: Column(
                                  crossAxisAlignment: CrossAxisAlignment.start,
                                  children: [
                                    Text(
                                      store.category,
                                      style: const TextStyle(
                                        color: AppAppearance.paletteWhite,
                                        fontWeight:
                                            AppAppearance.fontWeightExtraBold,
                                        fontSize: AppAppearance.fontSizeBody,
                                      ),
                                    ),
                                    const SizedBox(
                                      height: AppAppearance.layoutSize4,
                                    ),
                                    Text(
                                      store.name,
                                      style: const TextStyle(
                                        color: AppAppearance.paletteWhite,
                                        fontSize: AppAppearance.fontSizeDisplay,
                                        fontWeight:
                                            AppAppearance.fontWeightBlack,
                                      ),
                                    ),
                                  ],
                                ),
                              ),
                            ],
                          ),
                          const SizedBox(height: AppAppearance.layoutSize18),
                          Wrap(
                            spacing: 8,
                            runSpacing: 8,
                            children: [
                              _infoChip(
                                'Entrega',
                                Icons.delivery_dining_rounded,
                              ),
                              _infoChip(
                                store.supportsPickup
                                    ? 'Retirada'
                                    : 'Somente delivery',
                                Icons.storefront_rounded,
                              ),
                              _infoChip(
                                store.isAppointmentBusiness
                                    ? 'Agendamento'
                                    : 'Catálogo',
                                Icons.event_available_rounded,
                              ),
                              if (store.highlights.isNotEmpty)
                                for (final highlight in store.highlights)
                                  _infoChip(
                                    highlight,
                                    Icons.local_fire_department_rounded,
                                  ),
                            ],
                          ),
                        ],
                      ),
                    ),
                    const SizedBox(height: AppAppearance.layoutSize16),
                    Text(
                      store.description,
                      style: const TextStyle(
                        color: AppAppearance.colorFF3F4A5B,
                        fontSize: AppAppearance.fontSizeBodyCompact,
                        height: AppAppearance.layoutSize1_5,
                      ),
                    ),
                    const SizedBox(height: AppAppearance.layoutSize18),
                    Row(
                      children: [
                        Expanded(
                          child: FilledButton.icon(
                            onPressed: () =>
                                _openWhatsApp(context, _primaryActionMessage()),
                            icon: const Icon(Icons.chat_rounded),
                            label: Text(_primaryActionLabel()),
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: AppAppearance.layoutSize18),
                  ],
                ),
              ),
            ),
            if ((store.professionals.isNotEmpty ||
                store.appointmentSlots.isNotEmpty ||
                store.modalities.isNotEmpty))
              SliverToBoxAdapter(
                child: Padding(
                  padding: EdgeInsets.fromLTRB(
                    AppAppearance.pageGutter(context),
                    AppAppearance.spacing0,
                    AppAppearance.pageGutter(context),
                    AppAppearance.spacing0,
                  ),
                  child: Card(
                    margin: EdgeInsets.zero,
                    elevation: AppAppearance.layoutSize0,
                    child: Padding(
                      padding: const EdgeInsets.all(AppAppearance.spacing16),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          const Text(
                            'Equipe e agenda',
                            style: TextStyle(
                              fontSize: AppAppearance.fontSizeBodyLarge,
                              fontWeight: AppAppearance.fontWeightExtraBold,
                              color: AppAppearance.colorFF1D2735,
                            ),
                          ),
                          const SizedBox(height: AppAppearance.layoutSize12),
                          if (store.professionals.isNotEmpty) ...[
                            const Text(
                              'Profissionais',
                              style: TextStyle(
                                fontSize: AppAppearance.fontSizeCaption,
                                color: AppAppearance.colorFF5F6F86,
                                fontWeight: AppAppearance.fontWeightBold,
                              ),
                            ),
                            const SizedBox(height: AppAppearance.layoutSize8),
                            Wrap(
                              spacing: 8,
                              runSpacing: 8,
                              children: [
                                for (final professional in store.professionals)
                                  Container(
                                    padding: const EdgeInsets.symmetric(
                                      horizontal: AppAppearance.spacing10,
                                      vertical: AppAppearance.spacing8,
                                    ),
                                    decoration: BoxDecoration(
                                      color: AppAppearance.colorFFF1F4F9,
                                      borderRadius: BorderRadius.circular(
                                        AppAppearance.radiusPill,
                                      ),
                                    ),
                                    child: Text(
                                      '${professional.name} • ${professional.specialty}',
                                      style: const TextStyle(
                                        fontSize: AppAppearance.fontSizeCaption,
                                        color: AppAppearance.colorFF334155,
                                        fontWeight:
                                            AppAppearance.fontWeightBold,
                                      ),
                                    ),
                                  ),
                              ],
                            ),
                            const SizedBox(height: AppAppearance.layoutSize12),
                          ],
                          if (store.modalities.isNotEmpty) ...[
                            const Text(
                              'Modalidades',
                              style: TextStyle(
                                fontSize: AppAppearance.fontSizeCaption,
                                color: AppAppearance.colorFF5F6F86,
                                fontWeight: AppAppearance.fontWeightBold,
                              ),
                            ),
                            const SizedBox(height: AppAppearance.layoutSize8),
                            Wrap(
                              spacing: 8,
                              runSpacing: 8,
                              children: [
                                for (final modality in store.modalities)
                                  Container(
                                    padding: const EdgeInsets.symmetric(
                                      horizontal: AppAppearance.spacing10,
                                      vertical: AppAppearance.spacing7,
                                    ),
                                    decoration: BoxDecoration(
                                      color: AppAppearance.colorFFEAF7EF,
                                      borderRadius: BorderRadius.circular(
                                        AppAppearance.radiusPill,
                                      ),
                                    ),
                                    child: Text(
                                      modality,
                                      style: const TextStyle(
                                        color: AppAppearance.colorFF0E7A4D,
                                        fontSize: AppAppearance.fontSizeCaption,
                                        fontWeight:
                                            AppAppearance.fontWeightExtraBold,
                                      ),
                                    ),
                                  ),
                              ],
                            ),
                            const SizedBox(height: AppAppearance.layoutSize12),
                          ],
                          if (store.appointmentSlots.isNotEmpty) ...[
                            const Text(
                              'Horários disponíveis',
                              style: TextStyle(
                                fontSize: AppAppearance.fontSizeCaption,
                                color: AppAppearance.colorFF5F6F86,
                                fontWeight: AppAppearance.fontWeightBold,
                              ),
                            ),
                            const SizedBox(height: AppAppearance.layoutSize8),
                            Wrap(
                              spacing: 8,
                              runSpacing: 8,
                              children: [
                                for (final slot in store.appointmentSlots)
                                  Container(
                                    padding: const EdgeInsets.symmetric(
                                      horizontal: AppAppearance.spacing10,
                                      vertical: AppAppearance.spacing7,
                                    ),
                                    decoration: BoxDecoration(
                                      color: AppAppearance.colorFFEDE7F6,
                                      borderRadius: BorderRadius.circular(
                                        AppAppearance.radiusPill,
                                      ),
                                    ),
                                    child: Text(
                                      slot,
                                      style: const TextStyle(
                                        color: AppAppearance.primary,
                                        fontSize: AppAppearance.fontSizeCaption,
                                        fontWeight:
                                            AppAppearance.fontWeightExtraBold,
                                      ),
                                    ),
                                  ),
                              ],
                            ),
                          ],
                        ],
                      ),
                    ),
                  ),
                ),
              ),
            if (products.isNotEmpty)
              SliverToBoxAdapter(
                child: Padding(
                  padding: EdgeInsets.symmetric(
                    horizontal: AppAppearance.pageGutter(context),
                  ),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      const Text(
                        'Categorias',
                        style: TextStyle(
                          fontWeight: AppAppearance.fontWeightExtraBold,
                          fontSize: AppAppearance.fontSizeBodyLarge,
                          color: AppAppearance.colorFF273142,
                        ),
                      ),
                      const SizedBox(height: AppAppearance.layoutSize10),
                      SizedBox(
                        height: AppAppearance.layoutSize42,
                        child: ListView.separated(
                          scrollDirection: Axis.horizontal,
                          itemCount: categories.length,
                          separatorBuilder: (_, _) =>
                              const SizedBox(width: AppAppearance.layoutSize8),
                          itemBuilder: (context, index) {
                            final category = categories.elementAt(index);
                            final selected = _selectedCategory == category;
                            return ChoiceChip(
                              label: Text(category),
                              selected: selected,
                              onSelected: (_) =>
                                  setState(() => _selectedCategory = category),
                              selectedColor: store.accent.withValues(
                                alpha: 0.12,
                              ),
                              labelStyle: TextStyle(
                                color: selected
                                    ? AppAppearance.colorFF1E2A39
                                    : AppAppearance.colorFF52627B,
                                fontWeight: AppAppearance.fontWeightBold,
                              ),
                              avatar: category == 'Todos'
                                  ? const Icon(
                                      Icons.grid_view_rounded,
                                      size: AppAppearance.layoutSize16,
                                    )
                                  : null,
                            );
                          },
                        ),
                      ),
                      const SizedBox(height: AppAppearance.layoutSize12),
                    ],
                  ),
                ),
              ),
            if (filteredProducts.isNotEmpty)
              SliverPadding(
                padding: EdgeInsets.symmetric(
                  horizontal: AppAppearance.pageGutter(context),
                ),
                sliver: SliverList(
                  delegate: SliverChildBuilderDelegate((context, index) {
                    final product = filteredProducts[index];
                    return Padding(
                      padding: const EdgeInsets.only(
                        bottom: AppAppearance.spacing12,
                      ),
                      child: Card(
                        margin: EdgeInsets.zero,
                        shape: RoundedRectangleBorder(
                          borderRadius: BorderRadius.circular(
                            AppAppearance.radiusLarge,
                          ),
                          side: const BorderSide(
                            color: FreshBuyerStorefrontTheme.border,
                            width: AppAppearance.layoutSize0_8,
                          ),
                        ),
                        elevation: AppAppearance.layoutSize0,
                        child: InkWell(
                          borderRadius: BorderRadius.circular(
                            AppAppearance.radiusLarge,
                          ),
                          onTap: () => Navigator.of(context).push(
                            MaterialPageRoute<void>(
                              builder: (_) => StoreProductPage(
                                product: product,
                                storeKey: store.id,
                                storeName: store.name,
                                storePhone: demoStoreWhatsAppNumber,
                                storeType: store.group.name,
                              ),
                            ),
                          ),
                          child: Padding(
                            padding: const EdgeInsets.all(
                              AppAppearance.spacing14,
                            ),
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Row(
                                  crossAxisAlignment: CrossAxisAlignment.start,
                                  children: [
                                    Expanded(
                                      child: Column(
                                        crossAxisAlignment:
                                            CrossAxisAlignment.start,
                                        children: [
                                          Text(
                                            product.name,
                                            style: const TextStyle(
                                              fontSize:
                                                  AppAppearance.fontSizeTitle,
                                              fontWeight: AppAppearance
                                                  .fontWeightExtraBold,
                                              color:
                                                  AppAppearance.colorFF1D2735,
                                            ),
                                          ),
                                          const SizedBox(
                                            height: AppAppearance.layoutSize4,
                                          ),
                                          Container(
                                            padding: const EdgeInsets.symmetric(
                                              horizontal:
                                                  AppAppearance.spacing8,
                                              vertical: AppAppearance.spacing5,
                                            ),
                                            decoration: BoxDecoration(
                                              borderRadius:
                                                  BorderRadius.circular(
                                                    AppAppearance.radiusPill,
                                                  ),
                                              color:
                                                  AppAppearance.colorFFEFF2F8,
                                            ),
                                            child: Text(
                                              product.category,
                                              style: const TextStyle(
                                                fontSize: AppAppearance
                                                    .fontSizeCaptionSmall,
                                                color:
                                                    AppAppearance.colorFF5F6F86,
                                                fontWeight: AppAppearance
                                                    .fontWeightBold,
                                              ),
                                            ),
                                          ),
                                        ],
                                      ),
                                    ),
                                    Container(
                                      padding: const EdgeInsets.symmetric(
                                        horizontal: AppAppearance.spacing10,
                                        vertical: AppAppearance.spacing6,
                                      ),
                                      decoration: BoxDecoration(
                                        color: AppAppearance.colorFFEAF7EF,
                                        borderRadius: BorderRadius.circular(
                                          AppAppearance.radiusPill,
                                        ),
                                      ),
                                      child: Text(
                                        product.price == 'Preço a confirmar'
                                            ? 'Consultar'
                                            : product.price,
                                        style: const TextStyle(
                                          fontWeight:
                                              AppAppearance.fontWeightExtraBold,
                                          color: AppAppearance.colorFF0E7A4D,
                                        ),
                                      ),
                                    ),
                                  ],
                                ),
                                const SizedBox(
                                  height: AppAppearance.layoutSize10,
                                ),
                                Text(
                                  product.description,
                                  style: const TextStyle(
                                    color: AppAppearance.colorFF4D5E78,
                                    height: AppAppearance.layoutSize1_45,
                                  ),
                                ),
                                const SizedBox(
                                  height: AppAppearance.layoutSize12,
                                ),
                                Row(
                                  children: [
                                    const Icon(
                                      Icons.shopping_bag_outlined,
                                      size: AppAppearance.layoutSize16,
                                      color: AppAppearance.colorFF50617A,
                                    ),
                                    const SizedBox(
                                      width: AppAppearance.layoutSize6,
                                    ),
                                    const Text(
                                      'Selecionar item',
                                      style: TextStyle(
                                        fontWeight:
                                            AppAppearance.fontWeightBold,
                                        color: AppAppearance.colorFF2B3A52,
                                      ),
                                    ),
                                    const Spacer(),
                                    Icon(
                                      Icons.arrow_forward_ios_rounded,
                                      size: AppAppearance.layoutSize16,
                                      color: AppAppearance.paletteGrey.shade700,
                                    ),
                                  ],
                                ),
                              ],
                            ),
                          ),
                        ),
                      ),
                    );
                  }, childCount: filteredProducts.length),
                ),
              ),
            if (store.services.isNotEmpty)
              SliverPadding(
                padding: EdgeInsets.fromLTRB(
                  AppAppearance.pageGutter(context),
                  AppAppearance.spacing16,
                  AppAppearance.pageGutter(context),
                  AppAppearance.spacing20,
                ),
                sliver: SliverList(
                  delegate: SliverChildBuilderDelegate((context, index) {
                    final service = store.services[index];
                    return Card(
                      margin: const EdgeInsets.only(
                        bottom: AppAppearance.spacing12,
                      ),
                      elevation: AppAppearance.layoutSize0,
                      child: Padding(
                        padding: const EdgeInsets.all(AppAppearance.spacing14),
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                              service.name,
                              style: const TextStyle(
                                fontSize: AppAppearance.fontSizeTitle,
                                fontWeight: AppAppearance.fontWeightExtraBold,
                                color: AppAppearance.colorFF1D2735,
                              ),
                            ),
                            const SizedBox(height: AppAppearance.layoutSize8),
                            Text(
                              service.description,
                              style: const TextStyle(
                                color: AppAppearance.colorFF4D5E78,
                                height: AppAppearance.layoutSize1_4,
                              ),
                            ),
                            const SizedBox(height: AppAppearance.layoutSize10),
                            Row(
                              children: [
                                const Icon(
                                  Icons.schedule_rounded,
                                  size: AppAppearance.layoutSize16,
                                  color: AppAppearance.colorFF50617A,
                                ),
                                const SizedBox(
                                  width: AppAppearance.layoutSize6,
                                ),
                                Text('${service.durationMinutes} min'),
                                const SizedBox(
                                  width: AppAppearance.layoutSize12,
                                ),
                                const Icon(
                                  Icons.payments_outlined,
                                  size: AppAppearance.layoutSize16,
                                  color: AppAppearance.colorFF50617A,
                                ),
                                const SizedBox(
                                  width: AppAppearance.layoutSize6,
                                ),
                                Text(service.priceLabel),
                              ],
                            ),
                            const SizedBox(height: AppAppearance.layoutSize12),
                            FilledButton.tonal(
                              onPressed: () => _openWhatsApp(
                                context,
                                'Olá! Quero agendar ${service.name} em ${store.name}. Me diga a melhor data e horário disponíveis.',
                              ),
                              child: Text(
                                store.kind == DemoStoreKind.psychology
                                    ? 'Solicitar consulta'
                                    : store.kind == DemoStoreKind.aesthetics
                                    ? 'Solicitar avaliação'
                                    : 'Solicitar agendamento',
                              ),
                            ),
                          ],
                        ),
                      ),
                    );
                  }, childCount: store.services.length),
                ),
              ),
          ],
        ),
      ),
    );
  }

  Widget _infoChip(String label, IconData icon) {
    return Container(
      padding: const EdgeInsets.symmetric(
        horizontal: AppAppearance.spacing10,
        vertical: AppAppearance.spacing7,
      ),
      decoration: BoxDecoration(
        color: AppAppearance.paletteWhite.withValues(alpha: 0.16),
        borderRadius: BorderRadius.circular(AppAppearance.radiusPill),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Icon(
            icon,
            size: AppAppearance.layoutSize14,
            color: AppAppearance.paletteWhite,
          ),
          const SizedBox(width: AppAppearance.layoutSize6),
          Text(
            label,
            style: const TextStyle(
              color: AppAppearance.paletteWhite,
              fontSize: AppAppearance.fontSizeCaption,
              fontWeight: AppAppearance.fontWeightBold,
            ),
          ),
        ],
      ),
    );
  }
}
