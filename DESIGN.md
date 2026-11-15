---
version: alpha
name: Kellpy Calm Mobility
description: Uma experiência de mobilidade simples, premium e orientada à ação.
colors:
  primary: "#070707"
  primary-deep: "#7a797a"
  ink: "#20243A"
  muted: "#7D8499"
  canvas: "#F7F8FC"
  surface: "#FFFFFF"
  soft: "#FFFFFF"
  border: "#E6E8F0"
  success: "#20C77A"
  danger: "#D95368"
  storefront-primary: "#111111"
  storefront-canvas: "#FFFFFF"
  storefront-surface: "#FFFFFF"
  storefront-subtle: "#F4F4F4"
  storefront-ink: "#111111"
  storefront-muted: "#666666"
  storefront-border: "#E5E5E5"
  discovery-primary: "#6B3FA0"
  discovery-primary-soft: "#F2EAF8"
  discovery-canvas: "#FAF8FC"
  discovery-ink: "#201A25"
  discovery-muted: "#6D6574"
  discovery-border: "#E8E1ED"
  merchant-primary: "#6B3FA0"
  merchant-primary-soft: "#F2EAF8"
  merchant-canvas: "#FAF8FC"
  merchant-ink: "#201A25"
  merchant-muted: "#6D6574"
  merchant-border: "#E8E1ED"
  merchant-success: "#24845C"
typography:
  display: {fontFamily: Roboto, fontSize: 30px, fontWeight: 800, lineHeight: 1.12}
  web-display: {fontFamily: Roboto, fontSize: 58px, fontWeight: 900, lineHeight: 1.02, letterSpacing: -2.2px}
  web-title: {fontFamily: Roboto, fontSize: 34px, fontWeight: 800, lineHeight: 1.15, letterSpacing: -0.8px}
  web-body: {fontFamily: Roboto, fontSize: 17px, fontWeight: 400, lineHeight: 1.5}
  title: {fontFamily: Roboto, fontSize: 22px, fontWeight: 800, lineHeight: 1.2}
  body: {fontFamily: Roboto, fontSize: 15px, fontWeight: 400, lineHeight: 1.45}
  label: {fontFamily: Roboto, fontSize: 12px, fontWeight: 700, lineHeight: 1.2}
rounded: {sm: 12px, md: 16px, lg: 22px, pill: 999px}
spacing: {xs: 8px, sm: 12px, md: 16px, lg: 24px, xl: 32px}
components:
  primary-button: {backgroundColor: "{colors.primary}", rounded: "{rounded.md}", height: 52px}
  surface-card: {backgroundColor: "{colors.surface}", rounded: "{rounded.lg}", padding: 16px}
  bottom-navigation: {backgroundColor: "{colors.surface}", rounded: "{rounded.lg}", height: 72px}
  storefront-primary-button: {backgroundColor: "{colors.storefront-primary}", textColor: "#FFFFFF", rounded: "{rounded.md}", height: 52px}
  storefront-product-card: {backgroundColor: "{colors.storefront-surface}", rounded: "{rounded.md}", padding: 16px}
  discovery-category-chip: {backgroundColor: "{colors.discovery-primary-soft}", rounded: "{rounded.pill}", height: 48px}
  discovery-store-card: {backgroundColor: "{colors.surface}", rounded: 18px, padding: 12px}
  merchant-primary-button: {backgroundColor: "{colors.merchant-primary}", textColor: "#FFFFFF", rounded: "{rounded.md}", height: 52px}
  merchant-metric-card: {backgroundColor: "{colors.surface}", rounded: "{rounded.lg}", padding: 16px}
  merchant-bottom-navigation: {backgroundColor: "{colors.surface}", rounded: "{rounded.lg}", height: 72px}
---

# Kellpy

## Overview

A experiência de mobilidade deve parecer calma, clara e confiável. No app, o mapa é o contexto; na página pública, a proposta e os próximos passos aparecem com hierarquia forte e poucos elementos concorrentes.

## Colors

Superfícies e estados selecionados usam branco. Textos, ícones e contornos usam tons escuros para manter contraste. O canvas frio separa conteúdo sem transformar cada bloco em uma caixa pesada.

## Typography

Títulos curtos e fortes; textos auxiliares discretos. Uma tela deve ter uma única hierarquia dominante e no máximo uma ação primária.

## Layout

No app, usar margens de 16px, áreas de toque mínimas de 48dp e espaçamento previsível em múltiplos de 4. Mapas ocupam a tela; cartões flutuam apenas quando carregam uma decisão ou resumo. Na página pública, limitar o conteúdo a 1200px, usar hero dividido no desktop e coluna única abaixo de 760px.

## Elevation & Depth

Preferir contraste tonal e sombras suaves. Evitar bordas escuras, contornos em excesso e cartões aninhados.

## Shapes

Superfícies principais usam 22px; controles usam 12–16px; estados e filtros usam formato pill.

## Components

Botões primários são sólidos e reservados para a próxima ação. Inputs são claros, altos e sem rótulos competindo com o placeholder. Bottom sheets usam uma única superfície contínua. A página pública usa uma navegação curta, uma chamada principal e a ilustração de mobilidade existente no app.

## Storefront

A vitrine usa uma camada visual monocromática própria: fundo e superfícies brancos, texto quase preto, cinzas legíveis para conteúdo secundário e contornos discretos. Ações primárias são pretas com texto branco. Essa paleta vale para loja, produto, sacola e gerenciamento do lojista; não altera o tema global do app. Cores semânticas continuam reservadas para estados reais de erro e sucesso.

## Client Discovery

A descoberta da Home e da aba Explorar usa roxo como acento de marca, com superfícies claras, texto escuro e categorias acessíveis. Essa identidade fica restrita à descoberta; mapas, corridas, pedidos ativos e vitrines mantêm seus fluxos e temas existentes.

## Merchant Dashboard

O painel do comerciante usa a mesma identidade roxa e branca da descoberta, mas prioriza leitura rápida de vendas e pedidos. Indicadores usam dados reais da loja; relatórios identificam o período selecionado e promoções mostram preço original, preço final e validade. Navegação inferior contém Início, Pedidos, Relatórios, Loja e Suporte. Botões e linhas interativas mantêm área de toque mínima de 48dp.

## Do's and Don'ts

- Fazer: mostrar contexto do mapa e decisão no mesmo fluxo.
- Fazer: manter origem, destino, preço e ação visíveis em ofertas.
- Não fazer: usar faixas coloridas grandes como cabeçalho.
- Não fazer: empilhar cards com bordas e sombras diferentes.
- Não fazer: misturar estilos de ícone, raio e tipografia entre telas.
