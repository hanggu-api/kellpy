ALTER TABLE "HomeLayout" ADD COLUMN "document" TEXT;

UPDATE "HomeLayout"
SET "document" = '{
  "type": "stack",
  "props": {"fit": "expand"},
  "children": [
    {
      "type": "scroll_view",
      "props": {"padding": {"bottom": 100}},
      "visibleWhen": {"destinationPanelOpen": false},
      "children": [
        {
          "type": "column",
          "props": {"crossAxisAlignment": "stretch"},
          "children": [
            {
              "type": "native_slot",
              "props": {"name": "map"},
              "visibleWhen": {"destinationSearchOpen": false}
            },
            {
              "type": "native_slot",
              "props": {"name": "destination_search"},
              "visibleWhen": {"destinationSearchOpen": true}
            },
            {
              "type": "container",
              "props": {
                "backgroundColor": "#FFFFFF",
                "padding": [20, 0, 20, 16],
                "topRadius": 24
              },
              "visibleWhen": {"destinationSearchOpen": false},
              "children": [
                {
                  "type": "native_slot",
                  "props": {
                    "name": "destination",
                    "title": "Para onde vamos?",
                    "placeholder": "Digite o destino",
                    "cta": "Buscar locais"
                  }
                },
                {
                  "type": "native_slot",
                  "props": {
                    "name": "route_summary",
                    "title": "Resumo da rota",
                    "showDistance": true,
                    "showDuration": true
                  },
                  "visibleWhen": {"hasDestination": true}
                },
                {
                  "type": "native_slot",
                  "props": {
                    "name": "ride_options",
                    "options": [
                      {
                        "key": "carro",
                        "label": "Carro",
                        "icon": "directions_car",
                        "color": "#111111",
                        "enabled": true
                      },
                      {
                        "key": "moto",
                        "label": "Moto",
                        "icon": "two_wheeler",
                        "color": "#6B6B6B",
                        "enabled": true
                      }
                    ],
                    "selectionHint": "Preço calculado pela rota"
                  },
                  "visibleWhen": {
                    "hasDestination": true,
                    "editingLocations": false
                  }
                },
                {
                  "type": "native_slot",
                  "props": {
                    "name": "payment_selector",
                    "title": "Forma de pagamento",
                    "methods": [
                      {
                        "key": "DIRECT",
                        "label": "Direto",
                        "icon": "cash",
                        "enabled": true
                      },
                      {
                        "key": "PIX",
                        "label": "Pix",
                        "icon": "pix",
                        "enabled": true
                      },
                      {
                        "key": "CARD",
                        "label": "Cartão",
                        "icon": "credit_card",
                        "enabled": true
                      },
                      {
                        "key": "CASH",
                        "label": "Dinheiro",
                        "icon": "cash",
                        "enabled": true
                      }
                    ],
                    "defaultMethod": "PIX"
                  },
                  "visibleWhen": {
                    "hasDestination": true,
                    "editingLocations": false
                  }
                },
                {
                  "type": "native_slot",
                  "props": {"name": "ride_preferences"},
                  "visibleWhen": {
                    "hasDestination": true,
                    "editingLocations": false
                  }
                },
                {
                  "type": "native_slot",
                  "props": {"name": "ride_actions"},
                  "visibleWhen": {
                    "hasDestination": true,
                    "editingLocations": false
                  }
                }
              ]
            }
          ]
        }
      ]
    },
    {
      "type": "positioned",
      "props": {"fill": true},
      "visibleWhen": {"destinationPanelOpen": true},
      "children": [
        {
          "type": "native_slot",
          "props": {"name": "destination_panel"}
        }
      ]
    },
    {
      "type": "positioned",
      "props": {"top": 12, "right": 16},
      "visibleWhen": {
        "destinationPanelOpen": false,
        "destinationSearchOpen": false
      },
      "children": [
        {
          "type": "native_slot",
          "props": {"name": "notifications"}
        }
      ]
    },
    {
      "type": "positioned",
      "props": {"left": 0, "right": 0, "bottom": 0},
      "visibleWhen": {"showBottomNavigation": true},
      "children": [
        {
          "type": "native_slot",
          "props": {"name": "bottom_navigation"}
        }
      ]
    }
  ]
}',
  "version" = "version" + 1,
  "updatedAt" = CURRENT_TIMESTAMP
WHERE "key" = 'client_home'
  AND "audience" IN ('CLIENT', 'BOTH')
  AND "active" = 1
  AND "document" IS NULL;
