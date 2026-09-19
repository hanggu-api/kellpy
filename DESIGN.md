---
name: VeloDireto
colors:
  primary: "#8F00FF"
  surface: "#FFFFFF"
  background: "#F4F5F9"
  on-surface: "#111119"
  muted: "#65657B"
typography:
  body-md:
    fontFamily: Roboto
    fontSize: 14px
    fontWeight: 400
    lineHeight: 1.4
  label-lg:
    fontFamily: Roboto
    fontSize: 16px
    fontWeight: 600
    lineHeight: 1.3
spacing:
  sm: 8px
  md: 16px
rounded:
  md: 16px
components:
  search-result:
    backgroundColor: "{colors.surface}"
    textColor: "{colors.on-surface}"
    rounded: "{rounded.md}"
    padding: 16px
---

# VeloDireto — busca contextual

## Overview
Preservar o tema existente em `app_flutter/lib/theme/brand_theme.dart`.
O campo aceita destino, necessidade, produto ou serviço e apresenta locais reais.

## Colors
Roxo identifica ações; texto escuro e superfícies claras mantêm o padrão do app.

## Typography
Usar a tipografia do tema Flutter e respeitar ampliação de texto do sistema.

## Layout
Lista curta, cartões com nome, endereço, distância, horário e ações em Wrap.
Alvos de toque com altura mínima de 48 dp. Não criar rolagem horizontal para ações.

## Elevation & Depth
Separação por borda discreta e espaçamento, sem adicionar sombras decorativas.

## Shapes
Cantos de 16 dp conforme tema existente.

## Components
Busca com debounce, indicador de carregamento, erro com nova tentativa e estado vazio.
Selecionar resultado define destino; ações explícitas permitem ir ao local, ligar,
abrir WhatsApp confirmado e abrir pedido no link cadastrado.
Atribuição Google Maps visível junto aos resultados Google.

## Do's and Don'ts
Não inventar disponibilidade, preço, estoque, WhatsApp ou possibilidade de pedido.
Não apresentar horário desconhecido como aberto. Não interpretar texto por regras
no Flutter: usar a interpretação recebida do backend.
