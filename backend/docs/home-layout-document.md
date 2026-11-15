# Home do passageiro por JSON

A árvore completa da Home fica na coluna `HomeLayout.document` do D1. A migração
`1018_home_layout_document.sql` adiciona a coluna e preenche o layout inicial
somente quando ela está vazia; os blocos legados são mantidos para versões
anteriores do app.

## Formato

Cada nó usa `type`, `props`, `children` e, opcionalmente, `visibleWhen`:

```json
{
  "type": "scroll_view",
  "props": { "padding": { "bottom": 24 } },
  "children": [
    {
      "type": "column",
      "props": { "spacing": 8, "crossAxisAlignment": "stretch" },
      "children": [
        {
          "type": "native_slot",
          "props": { "name": "map" },
          "visibleWhen": { "destinationSearchOpen": false }
        },
        {
          "type": "text",
          "props": { "text": "Conteúdo informativo", "fontSize": 16 }
        }
      ]
    }
  ]
}
```

Tipos estruturais permitidos: `column`, `row`, `stack`, `scroll_view`,
`padding`, `container`, `expanded`, `positioned`, `safe_area`, `spacer`,
`divider` e `text`. Eles compõem somente widgets conhecidos pelo Flutter;
`positioned` precisa estar dentro de `stack`, e `expanded` dentro de `row` ou
`column`.

Slots nativos registrados: `map`, `destination`, `destination_search`,
`route_summary`, `ride_options`, `payment_selector`, `ride_preferences`,
`ride_actions`, `destination_panel`, `notifications` e `bottom_navigation`.
A Home precisa conter cada slot exatamente uma vez. Esses slots mantêm no app
as operações de mapa, solicitação e pagamento; o banco não envia nem executa
código.

As condições booleanas permitidas em `visibleWhen` são `destinationSearchOpen`,
`destinationPanelOpen`, `hasDestination`, `editingLocations` e
`showBottomNavigation`. Valores de espaçamento, dimensões, cores
(`#RRGGBB`/`#AARRGGBB`), alinhamento e texto ficam em `props`; dimensões são
limitadas pelo app.

## Edição direta no D1

Atualize o documento de `client_home` diretamente no D1, usando JSON válido e
mantendo todos os slots obrigatórios. Na mesma operação, incremente `version`
e atualize `updatedAt` para identificar a publicação:

```sql
UPDATE "HomeLayout"
SET "document" = '<JSON válido>',
    "version" = "version" + 1,
    "updatedAt" = CURRENT_TIMESTAMP
WHERE "key" = 'client_home'
  AND "audience" IN ('CLIENT', 'BOTH')
  AND "active" = 1;
```

O Worker valida tamanho, estrutura, componentes, condições e slots obrigatórios
antes de responder. Se o documento estiver inválido ou o D1/rede falhar, o app
mantém o último documento compatível salvo; sem cache válido, usa a Home local.
Layouts ainda sem `document` continuam usando a lista de blocos.

A migration deve ser aplicada e validada primeiro em staging. Ela ainda não foi
aplicada em staging nem em produção.
