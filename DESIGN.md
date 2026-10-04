---
version: alpha
name: VeloDireto Calm Mobility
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
typography:
  display: {fontFamily: Roboto, fontSize: 30px, fontWeight: 800, lineHeight: 1.12}
  title: {fontFamily: Roboto, fontSize: 22px, fontWeight: 800, lineHeight: 1.2}
  body: {fontFamily: Roboto, fontSize: 15px, fontWeight: 400, lineHeight: 1.45}
  label: {fontFamily: Roboto, fontSize: 12px, fontWeight: 700, lineHeight: 1.2}
rounded: {sm: 12px, md: 16px, lg: 22px, pill: 999px}
spacing: {xs: 8px, sm: 12px, md: 16px, lg: 24px, xl: 32px}
components:
  primary-button: {backgroundColor: "{colors.primary}", rounded: "{rounded.md}", height: 52px}
  surface-card: {backgroundColor: "{colors.surface}", rounded: "{rounded.lg}", padding: 16px}
  bottom-navigation: {backgroundColor: "{colors.surface}", rounded: "{rounded.lg}", height: 72px}
---

# VeloDireto

## Overview

A interface mobile de mobilidade deve parecer calma, clara e confiável. O mapa é o contexto; a ação principal aparece em uma superfície limpa, com hierarquia forte e poucos elementos concorrentes.

## Colors

Superfícies e estados selecionados usam branco. Textos, ícones e contornos usam tons escuros para manter contraste. O canvas frio separa conteúdo sem transformar cada bloco em uma caixa pesada.

## Typography

Títulos curtos e fortes; textos auxiliares discretos. Uma tela deve ter uma única hierarquia dominante e no máximo uma ação primária.

## Layout

Usar margens de 16px, áreas de toque mínimas de 48dp e espaçamento previsível em múltiplos de 4. Mapas ocupam a tela; cartões flutuam apenas quando carregam uma decisão ou resumo.

## Elevation & Depth

Preferir contraste tonal e sombras suaves. Evitar bordas escuras, contornos em excesso e cartões aninhados.

## Shapes

Superfícies principais usam 22px; controles usam 12–16px; estados e filtros usam formato pill.

## Components

Botões primários são sólidos e reservados para a próxima ação. Inputs são claros, altos e sem rótulos competindo com o placeholder. Bottom sheets usam uma única superfície contínua.

## Do's and Don'ts

- Fazer: mostrar contexto do mapa e decisão no mesmo fluxo.
- Fazer: manter origem, destino, preço e ação visíveis em ofertas.
- Não fazer: usar faixas coloridas grandes como cabeçalho.
- Não fazer: empilhar cards com bordas e sombras diferentes.
- Não fazer: misturar estilos de ícone, raio e tipografia entre telas.
