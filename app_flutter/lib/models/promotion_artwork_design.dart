import 'package:flutter/material.dart';

class PromotionArtworkDesign {
  const PromotionArtworkDesign({
    this.templateId = 'split-editorial',
    this.backgroundColor = '#FFFFFF',
    this.textColor = '#241B31',
    this.accentColor = '#6426D6',
    this.discountColor = '#188038',
    this.buttonColor = '#D93025',
    this.offerColor = '#FFD54F',
  });

  final String templateId;
  final String backgroundColor;
  final String textColor;
  final String accentColor;
  final String discountColor;
  final String buttonColor;
  final String offerColor;

  PromotionArtworkDesign copyWith({
    String? templateId,
    String? backgroundColor,
    String? textColor,
    String? accentColor,
    String? discountColor,
    String? buttonColor,
    String? offerColor,
  }) => PromotionArtworkDesign(
    templateId: templateId ?? this.templateId,
    backgroundColor: backgroundColor ?? this.backgroundColor,
    textColor: textColor ?? this.textColor,
    accentColor: accentColor ?? this.accentColor,
    discountColor: discountColor ?? this.discountColor,
    buttonColor: buttonColor ?? this.buttonColor,
    offerColor: offerColor ?? this.offerColor,
  );

  factory PromotionArtworkDesign.fromPromotion(
    String templateId, {
    required String backgroundColor,
    required String textColor,
    required String accentColor,
    required String discountColor,
    required String buttonColor,
    required String offerColor,
  }) => PromotionArtworkDesign(
    templateId: templateId,
    backgroundColor: backgroundColor,
    textColor: textColor,
    accentColor: accentColor,
    discountColor: discountColor,
    buttonColor: buttonColor,
    offerColor: offerColor,
  );

  Map<String, Object> toApiJson() => {
    'artworkTemplateId': templateId,
    'artworkBackgroundColor': backgroundColor,
    'artworkTextColor': textColor,
    'artworkAccentColor': accentColor,
    'artworkDiscountColor': discountColor,
    'artworkButtonColor': buttonColor,
    'artworkOfferColor': offerColor,
  };

  Color colorFor(PromotionArtworkColorRole role) => Color(
    int.parse(colorValueFor(role).substring(1), radix: 16) | 0xFF000000,
  );

  String colorValueFor(PromotionArtworkColorRole role) => switch (role) {
    PromotionArtworkColorRole.background => backgroundColor,
    PromotionArtworkColorRole.text => textColor,
    PromotionArtworkColorRole.accent => accentColor,
    PromotionArtworkColorRole.discount => discountColor,
    PromotionArtworkColorRole.button => buttonColor,
    PromotionArtworkColorRole.offer => offerColor,
  };

  PromotionArtworkDesign withColor(
    PromotionArtworkColorRole role,
    String value,
  ) => switch (role) {
    PromotionArtworkColorRole.background => copyWith(backgroundColor: value),
    PromotionArtworkColorRole.text => copyWith(textColor: value),
    PromotionArtworkColorRole.accent => copyWith(accentColor: value),
    PromotionArtworkColorRole.discount => copyWith(discountColor: value),
    PromotionArtworkColorRole.button => copyWith(buttonColor: value),
    PromotionArtworkColorRole.offer => copyWith(offerColor: value),
  };
}

enum PromotionArtworkColorRole {
  background('Fundo', [
    '#FFFFFF',
    '#F3E9FB',
    '#FFF6D6',
    '#EAF6EC',
    '#FCE8E6',
    '#E8F0FE',
  ]),
  text('Texto', ['#241B31', '#202124', '#17324D', '#164B35', '#51234F']),
  accent('Destaque', [
    '#6426D6',
    '#0E4CBE',
    '#00897B',
    '#C2185B',
    '#D2691E',
    '#334155',
  ]),
  discount('Desconto', [
    '#188038',
    '#2E7D32',
    '#0B8043',
    '#0E4CBE',
    '#C2185B',
    '#D2691E',
  ]),
  button('Botão', [
    '#D93025',
    '#6426D6',
    '#0E4CBE',
    '#00897B',
    '#202124',
    '#188038',
  ]),
  offer('Selo oferta', [
    '#FFD54F',
    '#FFB74D',
    '#F8BBD0',
    '#C8E6C9',
    '#BBDEFB',
    '#FFFFFF',
  ]);

  const PromotionArtworkColorRole(this.label, this.swatches);

  final String label;
  final List<String> swatches;
}

class PromotionArtworkTemplate {
  const PromotionArtworkTemplate({
    required this.id,
    required this.name,
    required this.description,
    required this.layout,
  });

  final String id;
  final String name;
  final String description;
  final int layout;
}

const promotionArtworkTemplates = <PromotionArtworkTemplate>[
  PromotionArtworkTemplate(
    id: 'split-editorial',
    name: 'Editorial',
    description: 'Texto e produto lado a lado',
    layout: 0,
  ),
  PromotionArtworkTemplate(
    id: 'split-bold',
    name: 'Oferta em foco',
    description: 'Desconto com destaque lateral',
    layout: 1,
  ),
  PromotionArtworkTemplate(
    id: 'price-spotlight',
    name: 'Preço protagonista',
    description: 'Preço promocional em primeiro plano',
    layout: 2,
  ),
  PromotionArtworkTemplate(
    id: 'product-showcase',
    name: 'Produto destaque',
    description: 'Ilustração maior no centro',
    layout: 3,
  ),
  PromotionArtworkTemplate(
    id: 'coupon-card',
    name: 'Cupom moderno',
    description: 'Oferta em faixa recortada',
    layout: 4,
  ),
  PromotionArtworkTemplate(
    id: 'fresh-market',
    name: 'Fresco e leve',
    description: 'Composição clara e arejada',
    layout: 5,
  ),
  PromotionArtworkTemplate(
    id: 'minimal-offer',
    name: 'Minimalista',
    description: 'Poucos elementos, leitura rápida',
    layout: 6,
  ),
  PromotionArtworkTemplate(
    id: 'banner-deal',
    name: 'Faixa de oferta',
    description: 'Chamada horizontal de impacto',
    layout: 7,
  ),
  PromotionArtworkTemplate(
    id: 'product-first',
    name: 'Imagem primeiro',
    description: 'Produto abre a composição',
    layout: 8,
  ),
  PromotionArtworkTemplate(
    id: 'weekend-special',
    name: 'Especial do dia',
    description: 'Selo e prazo em evidência',
    layout: 9,
  ),
  PromotionArtworkTemplate(
    id: 'clean-grid',
    name: 'Blocos limpos',
    description: 'Informações organizadas em blocos',
    layout: 10,
  ),
  PromotionArtworkTemplate(
    id: 'burst-sale',
    name: 'Desconto forte',
    description: 'Percentual grande e direto',
    layout: 11,
  ),
  PromotionArtworkTemplate(
    id: 'local-favorite',
    name: 'Favorito da loja',
    description: 'Marca da loja com produto em destaque',
    layout: 12,
  ),
  PromotionArtworkTemplate(
    id: 'limited-time',
    name: 'Tempo limitado',
    description: 'Validade próxima do botão',
    layout: 13,
  ),
  PromotionArtworkTemplate(
    id: 'color-block',
    name: 'Bloco de cor',
    description: 'Produto sobre painel contrastante',
    layout: 14,
  ),
  PromotionArtworkTemplate(
    id: 'daily-pick',
    name: 'Escolha do dia',
    description: 'Composição vertical para uma oferta',
    layout: 15,
  ),
  PromotionArtworkTemplate(
    id: 'premium-frame',
    name: 'Moldura premium',
    description: 'Moldura leve e produto central',
    layout: 16,
  ),
  PromotionArtworkTemplate(
    id: 'big-savings',
    name: 'Economia em foco',
    description: 'Preço original e desconto juntos',
    layout: 17,
  ),
  PromotionArtworkTemplate(
    id: 'social-story',
    name: 'Social vertical',
    description: 'Chamada posicionada para Stories',
    layout: 18,
  ),
  PromotionArtworkTemplate(
    id: 'signature-deal',
    name: 'Assinatura da loja',
    description: 'Nome da loja e oferta equilibrados',
    layout: 19,
  ),
];

PromotionArtworkTemplate promotionArtworkTemplateById(String id) =>
    promotionArtworkTemplates.firstWhere(
      (template) => template.id == id,
      orElse: () => promotionArtworkTemplates.first,
    );
