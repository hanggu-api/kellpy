# Correção — Ícones quebrados na navbar (app-assets 401)

**Arquivo:** `.kilo/plans/1795980180693-corrigir-icone-comida-navbar.md`
**Status:** Pronto para implementação

---

## Causa Raiz (confirmada por logs + webfetch)

O endpoint `/app-assets/v1/*` no worker deployado (staging e production) retorna **HTTP 401 Unauthorized** para todas as imagens remotas (`comida-rapida.webp`, `endereco.webp`, `carro.webp`, `remedio.webp`). O código local do worker (`worker.ts:4460-4481`) não tem auth nessa rota, mas o worker deployado está à frente do repositório local e passou a exigir autenticação.

`RemoteAssetImage` usa `Image.network` que **não envia header Authorization**. Ícones com `fallbackToLocal: true` (padrão) silenciosamente usam o asset local `.webp` e funcionam. Ícones com `fallbackToLocal: false` (`_foodIcon` linha 598, `_bagIcon` linha 607) mostram `Icons.broken_image_outlined`.

## Correção — Client-side (Flutter)

**Arquivo:** `app_flutter/lib/widgets/client_section_navigation_bar.dart`

Remover `fallbackToLocal: false` de `_foodIcon` (linha 598) e `_bagIcon` (linha 607). Os assets locais `assets/icon/comida-rapida.webp` e `assets/icon/sacolas-de-compras.webp` existem e estão no `pubspec.yaml` (linhas 100, 104).

```dart
// _foodIcon — remover linha 598:
Widget _foodIcon({required double size}) => RemoteAssetImage(
  assetPath: 'assets/icon/comida-rapida.png',
  width: size,
  height: size,
  fit: BoxFit.contain,
  excludeFromSemantics: true,
  // fallbackToLocal: false  ← REMOVER
);

// _bagIcon — remover linha 607:
Widget _bagIcon({double size = 36}) => RemoteAssetImage(
  assetPath: 'assets/icon/sacolas-de-compras.webp',
  width: size,
  height: size,
  fit: BoxFit.contain,
  excludeFromSemantics: true,
  // fallbackToLocal: false  ← REMOVER
);
```

## Correção — Backend (deploy à frente do repo)

**Arquivo:** `backend/src/worker.ts` (após `git pull` para sincronizar com o deploy)

A rota `/app-assets/v1/*` (linha ~4460) deve ser pública (sem `currentUser()`). Verificar se o código deployado adicionou auth nessa rota e remover. Fazer deploy após confirmar.

## Validação

1. `flutter analyze lib/widgets/client_section_navigation_bar.dart` → 0 erros.
2. Rodar app em debug — ícones "Comida" e "Sacola" devem aparecer (via asset local).
3. Confirmar que os demais ícones (remédio, carro) continuam funcionando (já usam fallback local).

## Risco

Baixo. Mudança client-side de 2 linhas. O fallback local já é o comportamento dos ícones que funcionam.

## Observação

A correção backend (tornar app-assets público) é a solução definitiva — sem ela, todos os ícones remotos continuam caindo no fallback local, e ícones sem asset local quebram. A correção client-side é imediata e independente do deploy backend.