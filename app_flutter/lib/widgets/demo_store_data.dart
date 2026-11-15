import 'package:flutter/material.dart';

import 'package:flowai/theme/app_appearance.dart';
import '../services/maps_service.dart';

const demoStoreWhatsAppNumber = '+55 99 99645-3068';

enum DemoStoreKind {
  general,
  construction,
  pharmacy,
  food,
  barber,
  psychology,
  aesthetics,
}

class DemoProductOption {
  final String id;
  final String name;
  final int priceCents;

  const DemoProductOption({
    required this.id,
    required this.name,
    this.priceCents = 0,
  });
}

class DemoProductOptionGroup {
  final String id;
  final String name;
  final bool required;
  final int maxSelections;
  final List<DemoProductOption> options;

  const DemoProductOptionGroup({
    required this.id,
    required this.name,
    required this.required,
    required this.maxSelections,
    required this.options,
  });
}

class DemoStoreProduct {
  final String id;
  final String name;
  final String description;
  final String category;
  final int? priceCents;
  final String unit;
  final double quantityStep;
  final bool available;
  final bool requiresPrescription;
  final String? presentation;
  final List<DemoProductOptionGroup> optionGroups;

  const DemoStoreProduct({
    required this.id,
    required this.name,
    required this.description,
    required this.category,
    required this.unit,
    this.priceCents,
    this.quantityStep = 1,
    this.available = true,
    this.requiresPrescription = false,
    this.presentation,
    this.optionGroups = const [],
  });
}

class DemoAppointmentService {
  final String id;
  final String name;
  final String description;
  final int durationMinutes;
  final String priceLabel;
  final bool requiresEvaluation;

  const DemoAppointmentService({
    required this.id,
    required this.name,
    required this.description,
    required this.durationMinutes,
    required this.priceLabel,
    this.requiresEvaluation = false,
  });
}

class DemoProfessional {
  final String name;
  final String specialty;

  const DemoProfessional({required this.name, required this.specialty});
}

class DemoStore {
  final String id;
  final String name;
  final String category;
  final String description;
  final String searchTerms;
  final IconData icon;
  final Color accent;
  final DemoStoreKind kind;
  final PlaceGroup group;
  final List<String> highlights;
  final List<DemoStoreProduct> products;
  final List<DemoAppointmentService> services;
  final List<DemoProfessional> professionals;
  final List<String> appointmentSlots;
  final List<String> modalities;
  final bool allowMultipleServices;
  final bool requireProfessional;
  final bool supportsDelivery;
  final bool supportsPickup;

  const DemoStore({
    required this.id,
    required this.name,
    required this.category,
    required this.description,
    required this.searchTerms,
    required this.icon,
    required this.accent,
    required this.kind,
    required this.group,
    this.highlights = const [],
    this.products = const [],
    this.services = const [],
    this.professionals = const [],
    this.appointmentSlots = const [],
    this.modalities = const [],
    this.allowMultipleServices = false,
    this.requireProfessional = false,
    this.supportsDelivery = true,
    this.supportsPickup = true,
  });

  bool get isAppointmentBusiness => services.isNotEmpty;

  PlacePrediction toPrediction() => PlacePrediction(
    placeId: 'demo:$id',
    description: 'Demonstração • endereço fictício',
    mainText: name,
    secondaryText: '$category • Demonstração',
    types: [
      switch (kind) {
        DemoStoreKind.food => 'restaurant',
        DemoStoreKind.pharmacy => 'pharmacy',
        DemoStoreKind.construction => 'hardware_store',
        DemoStoreKind.barber => 'hair_care',
        DemoStoreKind.psychology => 'doctor',
        DemoStoreKind.aesthetics => 'beauty_salon',
        DemoStoreKind.general => 'store',
      },
    ],
    kind: PlacePredictionKind.place,
    group: group,
    meta: {'demoStoreId': id},
  );
}

const demoStores = <DemoStore>[
  DemoStore(
    id: 'demo-general',
    name: 'Casa & Cia',
    category: 'Loja de variedades',
    description:
        'Utilidades, acessórios e presentes para o dia a dia. Escolha as variações antes de colocar na sacola.',
    searchTerms: 'variedades utilidades presentes loja geral',
    icon: Icons.storefront_rounded,
    accent: AppAppearance.foodPrimary,
    kind: DemoStoreKind.general,
    group: PlaceGroup.generic,
    products: [
      DemoStoreProduct(
        id: 'bag',
        name: 'Bolsa tiracolo urbana',
        description: 'Bolsa compacta com alça ajustável.',
        category: 'Acessórios',
        priceCents: 8990,
        unit: 'unidade',
        optionGroups: [
          DemoProductOptionGroup(
            id: 'color',
            name: 'Cor',
            required: true,
            maxSelections: 1,
            options: [
              DemoProductOption(id: 'black', name: 'Preta'),
              DemoProductOption(id: 'sand', name: 'Areia'),
              DemoProductOption(id: 'blue', name: 'Azul'),
            ],
          ),
        ],
      ),
      DemoStoreProduct(
        id: 'bottle',
        name: 'Garrafa térmica',
        description: 'Modelo demonstrativo de 750 ml.',
        category: 'Casa',
        priceCents: 5290,
        unit: 'unidade',
        optionGroups: [
          DemoProductOptionGroup(
            id: 'color',
            name: 'Cor',
            required: true,
            maxSelections: 1,
            options: [
              DemoProductOption(id: 'green', name: 'Verde'),
              DemoProductOption(id: 'cream', name: 'Creme'),
            ],
          ),
        ],
      ),
      DemoStoreProduct(
        id: 'headphones',
        name: 'Fone sem fio',
        description: 'Preço e disponibilidade devem ser confirmados.',
        category: 'Eletrônicos',
        unit: 'unidade',
      ),
    ],
  ),
  DemoStore(
    id: 'demo-construction',
    name: 'Constrular Materiais',
    category: 'Material de construção',
    description:
        'Materiais por peça, embalagem, metro ou volume. O frete de itens pesados é combinado pelo WhatsApp.',
    searchTerms: 'construcao material cimento areia brita piso ferragem',
    icon: Icons.construction_rounded,
    accent: AppAppearance.colorFFE07824,
    kind: DemoStoreKind.construction,
    group: PlaceGroup.generic,
    products: [
      DemoStoreProduct(
        id: 'cement',
        name: 'Cimento de demonstração',
        description: 'Saco fechado, embalagem ilustrativa de 50 kg.',
        category: 'Cimento e argamassa',
        priceCents: 3790,
        unit: 'saco',
      ),
      DemoStoreProduct(
        id: 'sand',
        name: 'Areia lavada',
        description: 'Volume e frete confirmados pela loja.',
        category: 'Areia e pedra',
        unit: 'm³',
        quantityStep: 0.5,
      ),
      DemoStoreProduct(
        id: 'floor',
        name: 'Piso cerâmico demonstrativo',
        description:
            'Preço por metro quadrado; consulte a disponibilidade do lote.',
        category: 'Pisos e revestimentos',
        priceCents: 4290,
        unit: 'm²',
        quantityStep: 0.5,
      ),
      DemoStoreProduct(
        id: 'wire',
        name: 'Cabo elétrico',
        description: 'Corte e metragem confirmados pela loja.',
        category: 'Elétrica',
        priceCents: 690,
        unit: 'metro',
        quantityStep: 0.5,
      ),
    ],
  ),
  DemoStore(
    id: 'demo-pharmacy',
    name: 'Farmácia Vida',
    category: 'Farmácia',
    description:
        'Catálogo ilustrativo com apresentação, disponibilidade e aviso de receita quando aplicável.',
    searchTerms: 'farmacia drogaria remedio medicamento saude',
    icon: Icons.local_pharmacy_rounded,
    accent: AppAppearance.colorFF168A65,
    kind: DemoStoreKind.pharmacy,
    group: PlaceGroup.pharmacy,
    highlights: [
      'Entrega em 30–40 min',
      'Receita confirmada',
      'Promoções da semana',
    ],
    products: [
      DemoStoreProduct(
        id: 'skin-care',
        name: 'Hidratante corporal de demonstração',
        description: 'Produto fictício para estudo do catálogo.',
        category: 'Cuidados pessoais',
        priceCents: 3190,
        unit: 'unidade',
        presentation: 'Frasco ilustrativo',
      ),
      DemoStoreProduct(
        id: 'rx-example',
        name: 'Medicamento fictício',
        description:
            'Item sem princípio ativo real. A farmácia confirma a receita antes de atender.',
        category: 'Medicamentos',
        unit: 'caixa',
        requiresPrescription: true,
        presentation: 'Apresentação ilustrativa',
      ),
      DemoStoreProduct(
        id: 'out-of-stock',
        name: 'Produto demonstrativo esgotado',
        description: 'Indisponível no momento; não pode ser adicionado.',
        category: 'Cuidados pessoais',
        priceCents: 1890,
        unit: 'unidade',
        available: false,
      ),
    ],
  ),
  DemoStore(
    id: 'demo-food',
    name: 'Sabor da Praça',
    category: 'Restaurante',
    description:
        'Pratos com escolhas obrigatórias e adicionais opcionais. Peça por entrega ou retirada.',
    searchTerms: 'comida restaurante lanchonete refeicao pizza lanche',
    icon: Icons.restaurant_rounded,
    accent: AppAppearance.colorFFE15B45,
    kind: DemoStoreKind.food,
    group: PlaceGroup.food,
    highlights: ['Entrega em 20–30 min', 'Mais vendidos', 'Combo do dia'],
    products: [
      DemoStoreProduct(
        id: 'pizza',
        name: 'Pizza da casa',
        description: 'Massa artesanal e molho da casa.',
        category: 'Pizzas',
        priceCents: 3490,
        unit: 'unidade',
        optionGroups: [
          DemoProductOptionGroup(
            id: 'size',
            name: 'Tamanho',
            required: true,
            maxSelections: 1,
            options: [
              DemoProductOption(id: 'medium', name: 'Média'),
              DemoProductOption(id: 'large', name: 'Grande', priceCents: 800),
            ],
          ),
          DemoProductOptionGroup(
            id: 'extras',
            name: 'Adicionais',
            required: false,
            maxSelections: 2,
            options: [
              DemoProductOption(
                id: 'cheese',
                name: 'Queijo extra',
                priceCents: 500,
              ),
              DemoProductOption(id: 'olives', name: 'Azeitona'),
            ],
          ),
        ],
      ),
      DemoStoreProduct(
        id: 'sandwich',
        name: 'Sanduíche da praça',
        description: 'Pão, proteína e acompanhamentos.',
        category: 'Lanches',
        priceCents: 2290,
        unit: 'unidade',
        optionGroups: [
          DemoProductOptionGroup(
            id: 'side',
            name: 'Acompanhamento',
            required: true,
            maxSelections: 1,
            options: [
              DemoProductOption(id: 'fries', name: 'Batata'),
              DemoProductOption(id: 'salad', name: 'Salada'),
            ],
          ),
        ],
      ),
      DemoStoreProduct(
        id: 'juice',
        name: 'Suco natural',
        description: 'Sabor ilustrativo, preparado após o pedido.',
        category: 'Bebidas',
        priceCents: 800,
        unit: 'copo',
      ),
    ],
  ),
  DemoStore(
    id: 'demo-barber',
    name: 'Barbearia Navalha',
    category: 'Cabeleireiro e barbearia',
    description:
        'Escolha o serviço, profissional e um horário ilustrativo. A equipe confirma o pedido.',
    searchTerms: 'barbearia barbeiro cabeleireiro cabelo corte salao',
    icon: Icons.content_cut_rounded,
    accent: AppAppearance.colorFF4A5568,
    kind: DemoStoreKind.barber,
    group: PlaceGroup.generic,
    services: [
      DemoAppointmentService(
        id: 'haircut',
        name: 'Corte clássico',
        description: 'Corte com acabamento.',
        durationMinutes: 40,
        priceLabel: 'R\$ 45,00',
      ),
      DemoAppointmentService(
        id: 'beard',
        name: 'Barba',
        description: 'Aparar e alinhar.',
        durationMinutes: 30,
        priceLabel: 'R\$ 30,00',
      ),
      DemoAppointmentService(
        id: 'combo',
        name: 'Corte + barba',
        description: 'Atendimento combinado.',
        durationMinutes: 65,
        priceLabel: 'R\$ 68,00',
      ),
    ],
    professionals: [
      DemoProfessional(name: 'Rafael', specialty: 'Cortes clássicos'),
      DemoProfessional(name: 'Davi', specialty: 'Barba e acabamento'),
    ],
    appointmentSlots: ['Hoje · 15:30', 'Amanhã · 10:00', 'Amanhã · 14:00'],
  ),
  DemoStore(
    id: 'demo-psychology',
    name: 'Clínica Horizonte',
    category: 'Psicologia e consultório',
    description:
        'Veja perfis, especialidades e modalidade. O pedido contém apenas dados necessários para agendar.',
    searchTerms: 'psicologo psicologa psicologia consultorio terapia clinica',
    icon: Icons.psychology_rounded,
    accent: AppAppearance.colorFF6956A5,
    kind: DemoStoreKind.psychology,
    group: PlaceGroup.generic,
    services: [
      DemoAppointmentService(
        id: 'individual',
        name: 'Consulta individual',
        description: 'Primeiro contato para combinar o atendimento.',
        durationMinutes: 50,
        priceLabel: 'Consultar valor',
      ),
    ],
    professionals: [
      DemoProfessional(name: 'Dra. Ana Lima', specialty: 'Psicologia clínica'),
      DemoProfessional(
        name: 'Dr. Caio Reis',
        specialty: 'Atendimento a adultos',
      ),
    ],
    appointmentSlots: ['Quarta · 09:00', 'Quarta · 16:00', 'Quinta · 11:00'],
    modalities: ['Presencial', 'Online'],
  ),
  DemoStore(
    id: 'demo-aesthetics',
    name: 'Studio Essência',
    category: 'Estética',
    description:
        'Combine serviços e veja a duração estimada. Alguns procedimentos pedem avaliação antes do agendamento.',
    searchTerms: 'estetica estética facial corporal limpeza pele beleza',
    icon: Icons.spa_rounded,
    accent: AppAppearance.colorFFAE6486,
    kind: DemoStoreKind.aesthetics,
    group: PlaceGroup.generic,
    allowMultipleServices: true,
    services: [
      DemoAppointmentService(
        id: 'facial',
        name: 'Limpeza facial',
        description: 'Serviço demonstrativo de cuidados faciais.',
        durationMinutes: 60,
        priceLabel: 'R\$ 120,00',
      ),
      DemoAppointmentService(
        id: 'massage',
        name: 'Massagem relaxante',
        description: 'Atendimento demonstrativo.',
        durationMinutes: 50,
        priceLabel: 'R\$ 100,00',
      ),
      DemoAppointmentService(
        id: 'procedure',
        name: 'Procedimento com avaliação',
        description: 'A equipe avalia antes de confirmar o serviço.',
        durationMinutes: 45,
        priceLabel: 'Consultar após avaliação',
        requiresEvaluation: true,
      ),
    ],
    appointmentSlots: ['Sexta · 10:00', 'Sexta · 14:00', 'Sábado · 09:00'],
    modalities: ['Presencial'],
  ),
];

DemoStore? demoStoreById(String id) {
  for (final store in demoStores) {
    if (store.id == id) return store;
  }
  return null;
}

List<PlacePrediction> findDemoStorePredictions(String query) {
  final normalizedQuery = _normalizeDemoText(query);
  if (normalizedQuery.length < 3) return const [];
  if (normalizedQuery == 'demo' ||
      normalizedQuery == 'demonstracao' ||
      normalizedQuery == 'lojas demonstrativas') {
    return demoStores.map((store) => store.toPrediction()).toList();
  }

  return [
    for (final store in demoStores)
      if (_matchesDemoStore(store, normalizedQuery)) store.toPrediction(),
  ];
}

bool _matchesDemoStore(DemoStore store, String normalizedQuery) {
  final searchable = _normalizeDemoText(
    '${store.name} ${store.category} ${store.searchTerms}',
  );
  return searchable.contains(normalizedQuery) ||
      normalizedQuery
          .split(' ')
          .where((word) => word.length > 2)
          .every(searchable.contains);
}

String _normalizeDemoText(String value) => value
    .toLowerCase()
    .replaceAll(RegExp(r'[áàâãä]'), 'a')
    .replaceAll(RegExp(r'[éèêë]'), 'e')
    .replaceAll(RegExp(r'[íìîï]'), 'i')
    .replaceAll(RegExp(r'[óòôõö]'), 'o')
    .replaceAll(RegExp(r'[úùûü]'), 'u')
    .replaceAll('ç', 'c')
    .replaceAll(RegExp(r'\s+'), ' ')
    .trim();

String formatDemoQuantity(double quantity) {
  if (quantity == quantity.roundToDouble()) {
    return quantity.toInt().toString();
  }
  return quantity
      .toStringAsFixed(2)
      .replaceFirst(RegExp(r'0+$'), '')
      .replaceFirst(RegExp(r'\.$'), '')
      .replaceAll('.', ',');
}

String formatDemoPrice(int cents) {
  final whole = cents ~/ 100;
  final fraction = (cents % 100).toString().padLeft(2, '0');
  final formattedWhole = whole.toString().replaceAllMapped(
    RegExp(r'\B(?=(\d{3})+(?!\d))'),
    (_) => '.',
  );
  return 'R\$ $formattedWhole,$fraction';
}
