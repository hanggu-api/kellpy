# Integrações de pagamento Point

As integrações externas usam credenciais próprias, vinculadas a um motorista ou
estabelecimento. O token é exibido somente ao criar ou rotacionar a credencial;
guarde-o no cofre de segredos do sistema que fará a integração. O banco armazena
somente o hash do token.

## Criar e administrar credenciais

Use o token de sessão do usuário nas rotas administrativas:

- `POST /api/v1/payments/integrations`
- `GET /api/v1/payments/integrations`
- `POST /api/v1/payments/integrations/{id}/rotate`
- `POST /api/v1/payments/integrations/{id}/revoke`

Motorista cria uma integração sem `storeId`, com permissões `STANDALONE` e/ou
`PARTNER_APP`. Para uma loja, envie `storeId` e permissões `DELIVERY`,
`MERCHANT_POS` e/ou `KIOSK`. A conta da loja ou do motorista e o terminal
Mercado Pago precisam estar conectados e configurados.

Exemplo de criação:

```json
{
  "name": "PDV do balcão",
  "storeId": "store-id",
  "sources": ["MERCHANT_POS"]
}
```

Para administrar uma integração de loja, envie também `?storeId=store-id` nas
rotas de listagem, rotação e revogação. Revogar ou rotacionar invalida
imediatamente o token anterior.

## Criar uma cobrança

Envie `POST /api/v1/payments/integrations/point-charges` com o token da
integração, uma chave de idempotência e os dados da cobrança:

```http
Authorization: Bearer kellpy_pi_...
Idempotency-Key: pedido-externo-000001
Content-Type: application/json
```

```json
{
  "source": "MERCHANT_POS",
  "referenceId": "pedido-externo-000001",
  "amountCents": 2590,
  "pointTender": "CREDIT",
  "description": "Pedido no balcão"
}
```

`pointTender` aceita `PIX`, `DEBIT` ou `CREDIT` e, quando omitido por clientes
legados, usa `PIX`. A mesma forma fica vinculada à chave de idempotência.
`payerId` é opcional. CPF não é solicitado nem encaminhado por este fluxo.
Reutilizar a mesma chave e os mesmos dados é seguro; reutilizá-la com dados
diferentes retorna conflito. A cobrança retorna `chargeId`, que deve ser usado
para consultar o status:

`GET /api/v1/payments/integrations/point-charges/{chargeId}`

Uma resposta `202` significa que o resultado ainda não foi confirmado; consulte
o status antes de tentar novamente. Cada terminal aceita somente uma cobrança
pendente por vez, inclusive entre origens e fluxos diferentes. Se outra cobrança
estiver usando o terminal, a API retorna `409 POINT_CHARGE_PENDING`; conclua ou
aguarde a cobrança ativa antes de iniciar outra. Se o status continuar pendente
sem um pedido do Mercado Pago, repita o mesmo `POST` com a mesma chave e os
mesmos dados; não gere uma chave nova.

## Comissão e recebimento

- `DELIVERY`: comissão da plataforma de R$ 0,50 por cobrança.
- `STANDALONE`, `PARTNER_APP`, `MERCHANT_POS` e `KIOSK`: sem comissão.
- A conta vinculada à credencial recebe o valor destinado ao estabelecimento ou
  motorista. O pagamento do entregador é acertado separadamente; não há split
  de destinatários nesta cobrança Point.
