---
version: alpha
name: Kellpy Calm Mobility
description: Uma experiência de mobilidade simples, premium e orientada à ação.
colors:
  primary: "#4B67CA"
  primary-deep: "#7a797a"
  provider-primary: "#4B67CA"
  provider-background: "#FFFFFF"
  provider-muted: "#6B6B6B"
  provider-border: "#FFFFFF"
  ink: "#20243A"
  muted: "#7D8499"
  canvas: "#FFFFFF"
  surface: "#FFFFFF"
  soft: "#FFFFFF"
  border: "#FFFFFF"
  success: "#20C77A"
  danger: "#FF3D65"
  storefront-primary: "#111111"
  storefront-canvas: "#FFFFFF"
  storefront-surface: "#FFFFFF"
  storefront-subtle: "#FFFFFF"
  storefront-ink: "#111111"
  storefront-muted: "#666666"
  storefront-border: "#FFFFFF"
  pharmacy-primary: "#C21845"
  pharmacy-accent: "#FF3D65"
  pharmacy-surface: "#FFF1F4"
  pharmacy-border: "#FFC5D1"
  discovery-primary: "#4B67CA"
  discovery-primary-soft: "#FFFFFF"
  discovery-canvas: "#FFFFFF"
  discovery-ink: "#201A25"
  discovery-muted: "#6D6574"
  discovery-border: "#FFFFFF"
  merchant-primary: "#4B67CA"
  merchant-primary-soft: "#FFFFFF"
  merchant-canvas: "#FFFFFF"
  merchant-ink: "#111111"
  merchant-muted: "#6B6B6B"
  merchant-border: "#FFFFFF"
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
  pharmacy-primary-button: {backgroundColor: "{colors.pharmacy-primary}", textColor: "#FFFFFF", rounded: "{rounded.md}", height: 52px}
  pharmacy-search-field: {backgroundColor: "{colors.pharmacy-surface}", rounded: "{rounded.md}", height: 56px}
  pharmacy-store-badge: {backgroundColor: "{colors.pharmacy-surface}", textColor: "{colors.pharmacy-primary}", rounded: "{rounded.pill}", padding: 8px}
  discovery-category-chip: {backgroundColor: "{colors.discovery-primary-soft}", rounded: "{rounded.pill}", height: 48px}
  discovery-store-card: {backgroundColor: "{colors.surface}", rounded: 18px, padding: 12px}
  merchant-primary-button: {backgroundColor: "{colors.merchant-primary}", textColor: "#FFFFFF", rounded: "{rounded.md}", height: 52px}
  merchant-metric-card: {backgroundColor: "{colors.surface}", rounded: "{rounded.lg}", padding: 16px}
  merchant-bottom-navigation: {backgroundColor: "{colors.surface}", rounded: "{rounded.lg}", height: 72px}
---

# Kellpy

Page-body content uses a 2-physical-pixel outer gutter on each side. Full-bleed
surfaces, fixed navigation, system safe areas, and internal component padding
remain unchanged.

## Overview

A experiência de mobilidade deve parecer calma, clara e confiável. No app, o mapa é o contexto; na página pública, a proposta e os próximos passos aparecem com hierarquia forte e poucos elementos concorrentes.

Motorista e passageiro compartilham a mesma paleta, tipografia, geometria e cartões
de progresso da corrida; cada perfil mantém suas ações e informações próprias.

## Colors

O azul (#4B67CA) identifica ações e marcas antes roxas; o vermelho (#FF3D65) marca ações de origem e estados de erro. Fundos, superfícies auxiliares e contornos usam branco puro (#FFFFFF). Placeholders de carregamento podem usar um leve tom azul para continuar visíveis sobre o branco. Textos e ícones continuam escuros, e áreas originalmente pretas permanecem pretas.

## Typography

Títulos curtos e fortes; textos auxiliares discretos. Uma tela deve ter uma única hierarquia dominante e no máximo uma ação primária.

## Layout

No app, usar gutter externo físico de 2px, áreas de toque mínimas de 48dp e espaçamento interno previsível em múltiplos de 4. Mapas ocupam a tela; cartões flutuam apenas quando carregam uma decisão ou resumo. Na página pública, limitar o conteúdo a 1200px, usar hero dividido no desktop e coluna única abaixo de 760px.

## Elevation & Depth

Preferir contraste tonal e sombras suaves. Evitar bordas escuras, contornos em excesso e cartões aninhados.

## Shapes

Superfícies principais usam 22px; controles usam 12–16px; estados e filtros usam formato pill.

## Components

Botões primários são sólidos e reservados para a próxima ação. Inputs são claros, altos e sem rótulos competindo com o placeholder. Bottom sheets usam uma única superfície contínua. A página pública usa uma navegação curta, uma chamada principal e a ilustração de mobilidade existente no app.

## Storefront

A vitrine genérica usa uma camada visual monocromática própria: fundo e superfícies brancos, texto quase preto e tons legíveis para conteúdo secundário. Ações primárias são pretas com texto branco. Essa paleta vale para loja, produto, sacola e gerenciamento do lojista. Cores semânticas continuam reservadas para estados reais de erro e sucesso.

## Pharmacy storefront

O fluxo de farmácia usa superfícies brancas e o vermelho Kelpy escuro
(#C21845) nas ações principais, com vermelho vivo (#FF3D65) como acento e azul
Kelpy para navegação. A vitrine prioriza a compra: identidade e sacola no topo,
busca em largura total, faixa promocional original, categorias em cartões
horizontais com ícones Font Awesome sem fundos coloridos e produtos em grade
com favorito e ação de abrir o produto. A busca
e as imagens vêm do catálogo existente. Informações da loja, avaliações e fotos
continuam acessíveis pelo menu, sem ocupar o espaço principal da vitrine.
Elementos de referência servem apenas para orientar a hierarquia; não replicar
marcas, textos ou arte promocional de outras drogarias. Lojas de outros tipos
mantêm a aparência padrão da vitrine.

## Client Discovery

A descoberta da Home e da aba Explorar usa azul como acento de marca, com fundo e superfícies brancos, texto escuro e categorias acessíveis.

## Driver App

O app do motorista usa fundo e superfícies brancos. O azul de marca aparece
apenas em ícones e textos ativos; destinos inativos ficam neutros e sem fundo
colorido. Avatares e ícones não recebem placas coloridas. Cores semânticas
continuam reservadas para estados reais, em Android e iOS.

## Merchant Dashboard

O painel do comerciante usa o azul de marca em fundo e superfícies brancos, com texto escuro. Áreas originalmente pretas permanecem pretas. A Home prioriza cartões retangulares com ícone, título e instrução curta para Pedidos, Loja, Entregadores e Relatórios. A navegação principal contém Início, Pedidos, Loja e Mais; relatórios e conta/suporte ficam em Mais. O conteúdo de pedidos, catálogo, pagamentos e gestão da loja permanece acessível. Botões e linhas interativas mantêm área de toque mínima de 48dp.

## Do's and Don'ts

- Fazer: mostrar contexto do mapa e decisão no mesmo fluxo.
- Fazer: manter origem, destino, preço e ação visíveis em ofertas.
- Não fazer: usar faixas coloridas grandes como cabeçalho.
- Não fazer: empilhar cards com bordas e sombras diferentes.
- Não fazer: misturar estilos de ícone, raio e tipografia entre telas.
