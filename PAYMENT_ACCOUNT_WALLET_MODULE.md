# PaymentAccount + Wallet — contrato de módulo compartilhado

## Objetivo

Substituir fluxos financeiros separados por papel por duas plataformas internas comuns:

- `PaymentAccount`: conexão, verificação, sincronização e disponibilidade de uma conta de recebimento ou de cobrança.
- `Wallet`: saldo, lançamentos, valores pendentes, disponíveis, bloqueados, taxas, estornos e transferências.

Motorista, entregador, comerciante e freelancer usam a mesma interface. O papel não cria uma segunda carteira nem uma segunda integração: ele somente fornece `AccountPolicy`, permissões, origem dos lançamentos e provedores habilitados.

## Estado atual mapeado

| Área existente | Local atual | Problema de escala |
|---|---|---|
| Conta de motorista e maquininha Point | perfil e home do prestador; rotas `mercadopago-point` | status, dispositivo e cobrança estão misturados à tela de motorista |
| Conta de comerciante e Point | gerenciamento de loja e pedidos | fluxo paralelo ao do motorista, apesar de ambos conectarem conta e terminal |
| Conta Connect e documentos | onboarding do prestador | requisitos e sincronização não são expostos como contrato reutilizável |
| Cobranças Point | `PointPayment` e adaptadores de domínio | novas cobranças Point têm registro canônico; registros históricos não são inferidos nem retroativamente migrados |
| Pagamento de corrida e pedido | Workers de ride, store e Mercado Pago | regras de domínio são corretas, mas a apresentação e a reconciliação são fragmentadas |

O registro `PointPayment` normaliza cobranças diretas na maquininha sem alterar
quem recebe, as taxas ou as regras dos domínios. Ele não representa saldo nem
autoriza saques. A conexão OAuth, seleção de terminal e configuração PDV ainda
usam os fluxos existentes por titular.

## Regra de arquitetura

```text
Aplicativo por papel = PaymentAccountModule + WalletModule + política do papel

Motorista   -> conta de recebimento + Point opcional + ganhos de corrida
Entregador  -> sem Wallet de recebíveis nesta versão
Comerciante -> conta de cobrança/recebimento + Point + vendas da loja
Freelancer  -> não disponível até existir papel e origem financeira distintos
Cliente     -> instrumentos de pagamento e histórico de pagamentos;
               não recebe Wallet de recebíveis por padrão
```

O Worker é a fonte de verdade para os estados e valores exibidos. A primeira versão é somente leitura: não calcula elegibilidade para saque, não cria lançamentos nem inicia repasses. O Flutter apenas apresenta o read model e as ações já existentes nos fluxos antigos.

## Contratos publicados pelo Worker

### `PaymentAccountManifest`

O endpoint retorna uma coleção versionada; cada item representa uma conta:

```json
{
  "schemaVersion": 1,
  "context": "merchant",
  "accounts": [{
    "accountId": "mercadopago-point",
    "context": "merchant",
    "provider": "mercadopago",
    "capabilities": ["CHARGE", "RECEIVE", "POINT"],
    "status": "ACTION_REQUIRED",
    "requirements": [{
      "id": "point_terminal",
      "label": "Selecione uma maquininha",
      "status": "PENDING",
      "action": "SELECT_TERMINAL"
    }],
    "actions": ["SELECT_TERMINAL"],
    "updatedAt": "2026-11-25T00:00:00.000Z"
  }],
  "updatedAt": "2026-11-25T00:00:00.000Z"
}
```

Valores permitidos:

- `context` disponível no Worker: `driver`, `merchant`.
- `status`: `NOT_CONNECTED`, `CONNECTING`, `PENDING_VERIFICATION`, `ACTION_REQUIRED`, `READY`, `RESTRICTED`, `ERROR`.
- `capabilities`: `CHARGE`, `RECEIVE`, `PAYOUT`, `POINT`, `SAVED_PAYMENT_METHOD`.
- ação desconhecida é descartada no Flutter. O endpoint atual é de leitura e não aceita ações do cliente.

### `WalletSnapshot`

```json
{
  "schemaVersion": 1,
  "walletId": "wallet_driver_provider_123",
  "currency": "BRL",
  "availableCents": 12500,
  "pendingCents": 3600,
  "blockedCents": 0,
  "balanceMeaning": "CONFIRMED_DOMAIN_RECEIPTS_NOT_PAYOUT_ELIGIBILITY",
  "payoutTracking": "STRIPE",
  "actions": [],
  "updatedAt": "2026-11-25T00:00:00.000Z"
}
```

`availableCents`, `pendingCents` e `blockedCents` são inteiros em centavos, derivados da view D1 `WalletEntryProjection`. `availableCents` significa recebimentos de domínio confirmados nesta projeção; não significa saldo sacável. O snapshot não subtrai repasses Stripe e não mede elegibilidade. O identificador é derivado do contexto e titular, e não representa uma tabela de carteiras persistida.

### `WalletEntry`

```json
{
  "id": "entry_123",
  "occurredAt": "2026-11-25T10:30:00.000Z",
  "kind": "RIDE_EARNING",
  "status": "AVAILABLE",
  "amountCents": 1800,
  "feeCents": 180,
  "netCents": 1620,
  "reference": { "type": "ride", "id": "ride_123" },
  "description": "Corrida concluída"
}
```

Estados de lançamento: `PENDING`, `AVAILABLE`, `BLOCKED`, `PAID_OUT`, `REVERSED`, `FAILED`.

Tipos definidos no contrato: `RIDE_EARNING`, `DELIVERY_EARNING`, `STORE_SALE`, `SERVICE_EARNING`, `TIP`, `PLATFORM_FEE`, `PAYMENT_FEE`, `REFUND`, `CHARGEBACK`, `PAYOUT`, `ADJUSTMENT`.

Tipos realmente projetados nesta versão: `RIDE_EARNING`, `POINT_CHARGE` e `STORE_SALE`. As demais origens não são inventadas nem exibidas como se já estivessem conciliadas.

## Políticas por papel

| Contexto | Conta | Carteira | Ações possíveis |
|---|---|---|---|
| Motorista | receber; Point quando habilitado | corridas pagas e cobranças Point existentes | consultar conta, recebimentos e repasses Stripe existentes |
| Entregador | — | — | continua nos fluxos atuais, sem Wallet de recebíveis |
| Comerciante | cobrar e receber; Point quando habilitado | vendas pagas e cobranças Point existentes | consultar conta, vendas e estados; conexão continua no fluxo Mercado Pago existente |
| Freelancer | — | — | indisponível até existir titular e eventos financeiros próprios |
| Cliente | pagar | não recebe carteira de ganhos | gerir instrumento de pagamento e consultar pagamentos próprios |

## Fronteiras de responsabilidade

```text
Worker
  PaymentAccount read API
    -> manifesta conexões D1 existentes e valida titular/contexto
  Wallet projection read API
    -> agrega fontes existentes em centavos e pagina o extrato
  Payout tracking read API
    -> consulta Stripe; persiste snapshots idempotentes em D1
    -> usa snapshot anterior com aviso explícito quando Stripe falha

Flutter
  PaymentWalletPanel
    -> status de contas, recebimentos, extrato e repasses existentes
  PaymentWalletService
    -> schemas estritos, autenticação, paginação e erro explícito
```

O ledger `PointPayment` registra novas cobranças Point antes da chamada ao
provedor e acompanha a ordem e os estados confirmados pela reconciliação/webhook.
As tabelas de domínio continuam sendo adaptadores e fonte das regras de
negócio. A tabela não recebe backfill de cobranças antigas quando não é possível
recuperar com segurança a conta e o terminal usados na cobrança original.
Enquanto uma cobrança canônica estiver `PENDING`, o mesmo terminal não pode
iniciar outra cobrança, mesmo que a nova solicitação venha de outra origem.
Essa exclusão é protegida por validação no Worker e por índice único parcial
no D1; a nova solicitação recebe `409 POINT_CHARGE_PENDING`. O terminal volta
a ficar disponível após a confirmação de um estado final.

A carteira permanece um read model das fontes existentes. `PointPayment` não
calcula saldo, taxas de carteira, disponibilidade para saque nem repasses; o
Flutter não grava estados financeiros.

## API proposta

| Método e rota | Responsabilidade |
|---|---|
| `GET /payment-accounts/me?context=driver` | manifesto das contas existentes do titular |
| `GET /payment-accounts/me?context=merchant&storeId=...` | manifesto da loja administrada pelo titular |
| `GET /wallets/me?context=...` | totais confirmados da projeção; sem elegibilidade ou saque |
| `GET /wallets/me/entries?context=...&cursor=...` | extrato paginado da view D1 |
| `GET /wallets/me/payouts?context=driver&cursor=...` | lista repasses Stripe existentes e salva snapshots |
| `GET /wallets/me/payouts?context=merchant&storeId=...` | informa que o acompanhamento bancário é gerido pelo Mercado Pago |

As ações de conexão Point usam uma fachada única, mantendo os adaptadores
autorizados existentes por titular:

| Método e rota | Responsabilidade |
|---|---|
| `POST /payment-accounts/me/connect?context=driver` | inicia OAuth Point do motorista |
| `POST /payment-accounts/me/connect?context=merchant&storeId=...` | inicia OAuth Point da loja administrada |
| `GET /payment-accounts/me/terminals?context=...` | lista terminais da conta conectada |
| `POST /payment-accounts/me/terminals/select?context=...` | seleciona terminal pertencente à conta |
| `POST /payment-accounts/me/terminals/activate?context=...` | confirma ativação PDV do terminal selecionado |
| `POST /payment-accounts/me/disconnect?context=...` | desconecta a conta quando não há cobranças ativas |

Para `context=merchant`, todas as rotas também exigem `storeId`. A fachada
reutiliza as verificações de titularidade, consentimento e cobrança pendente dos
adaptadores atuais; os caminhos antigos permanecem compatíveis durante a
transição.

Não há endpoints de escrita para saldo, lançamentos ou repasses, nem solicitação
de saque ou consulta de repasse por ID. Para o comerciante, a liquidação
acontece no Mercado Pago e não existe histórico de repasses bancários no D1. A
listagem Stripe depende de `STRIPE_SECRET_KEY`; sem ela, o Worker retorna o
último snapshot salvo com `stale: true` e data da última sincronização, ou erro
explícito se ainda não houver snapshot.

### Registro canônico das cobranças diretas Point

`PointPayment` centraliza as cobranças `RIDE`, `DELIVERY`, `STANDALONE`,
`PARTNER_APP`, `MERCHANT_POS` e `KIOSK` em centavos e BRL, com pagador, titular,
conta recebedora, terminal, origem/referência, forma de pagamento e chave de
idempotência. Cada fluxo mantém seu registro de domínio durante a transição;
status de ordem é espelhado para o registro canônico após confirmação.

O meio aceito é `PIX`, `DEBIT` ou `CREDIT`. Dinheiro acertado diretamente entre
as partes fica fora do ledger Point. Cobranças online também não são gravadas
por esta tabela. O Worker continua sendo a autoridade para titularidade,
valores, taxa e transições.

### Cobrança direta Point na entrega

A cobrança do pedido continua usando a conta e a maquininha da loja; o entregador é somente o operador. Antes de enviar o pedido à maquininha, o app
pede para confirmar `PIX`, `DEBIT` ou `CREDIT` e envia `pointTender` para
`POST /delivery-driver/deliveries/{assignmentId}/point-payment`. O Worker valida
o valor permitido, deriva o pagador do pedido, persiste ambos junto à cobrança
e rejeita a troca do meio enquanto ela estiver pendente. Clientes antigos sem
`pointTender` mantêm compatibilidade usando o meio previamente salvo ou `PIX`.

Conexão de conta e seleção de terminal continuam sendo fluxos específicos por
titular. A centralização desta etapa limita-se às cobranças Point; ela não cria
um `PaymentAccount` universal gravável nem unifica OAuth e configuração PDV.

## Segurança e conciliação

- Webhook assinado e reconciliação com o provedor confirmam `PAID`, `REFUNDED` e `DISPUTED` no registro Point.
- Cada lançamento recebe uma chave idempotente única: `sourceType:sourceId:eventType`.
- Valores são inteiros em centavos e moeda explícita; nunca `double`.
- Os totais da carteira vêm da view D1, não de `PointPayment`; não podem habilitar saques ou ser tratados como saldo disponível.
- Conta, terminal, cobrança e repasse exigem que o usuário autenticado seja o titular autorizado.
- Dados de conta, tokens, documentos e payloads de provedores não entram no manifesto nem em logs de cliente.
- Ações financeiras críticas mostram confirmação, estado pendente e resultado conciliado; erro de rede não é tratado como falha definitiva de pagamento.

## ADR-001 — Um ledger compartilhado, não uma carteira por papel

**Status:** Proposto.

**Contexto:** motoristas, entregadores, comerciantes e freelancers têm eventos financeiros diferentes, mas todos precisam de conta, saldo, histórico e repasse. Implementações por tela repetem sincronização e tornam a conciliação divergente.

**Decisão:** usar um ledger canônico com `wallet context` e `reference` de domínio, exposto por manifestos e snapshots versionados.

**Alternativas consideradas:**

| Alternativa | Vantagem | Problema |
|---|---|---|
| Carteira independente por papel | implementação inicial rápida | reconciliação, taxas e extrato repetidos |
| Saldo calculado no Flutter | menor mudança de backend | inseguro, inconsistente e impossível de auditar |
| Ledger comum por eventos de domínio | auditoria e UI reutilizáveis | exige migração cuidadosa e idempotência |

**Consequência:** os domínios mantêm suas regras de negócio, mas devem publicar eventos financeiros idempotentes. A primeira versão pode ser somente leitura até a conciliação estar estável.

## Plano de migração

1. Criar a view D1 somente leitura `WalletEntryProjection` e `WalletPayoutSnapshot`.
2. Expor endpoints autenticados de conta, resumo e extrato para motorista e comerciante.
3. Expor acompanhamento de repasses Stripe já existentes, sem criar novas transferências.
4. Integrar `PaymentWalletPanel` às telas de ganhos do motorista e pagamentos da loja; manter os fluxos atuais de conexão.
5. Comparar totais com relatórios de domínio antes de chamar qualquer valor de sacável.
6. Só projetar entregas, freelancers, taxas, estornos e repasses no extrato quando houver fonte autoritativa e conciliação testada.

## Critérios para iniciar implementação

- Esta entrega não implementa ação financeira mutável nem solicitação de repasse.
- Cada entrada projetada aponta para o ID de domínio existente; a view não cria lançamentos.
- O resumo informa claramente que recebimentos confirmados não equivalem a saldo sacável.
- O fallback Stripe mostra o snapshot anterior, avisa que está desatualizado e informa quando foi sincronizado.
- Testes Worker↔Flutter validam titularidade, contexto, centavos, moeda, paginação, estados e ações desconhecidas.

## Limites conhecidos da primeira versão

- `DriverPayout` ainda não é armazenado no D1. A tela lista repasses que o Stripe retorna para o `stripeAccountId`; registros pendentes que existam apenas no armazenamento anterior não são incluídos.
- A projeção de corridas aplica a taxa de plataforma de 2,5% já usada pelo domínio. Os valores precisam ser comparados com o relatório de ganhos antes de qualquer uso para repasse.
- A tabela `PointCharge` armazena o valor antigo como `REAL`; a view converte para centavos arredondados. Novos contratos financeiros devem usar inteiros.
- O projeto não possui um papel separado de freelancer nem uma origem de ganhos que permita distinguir freelancing do perfil `PROVIDER`; `context=freelancer` é rejeitado.
- A migração D1 foi adicionada ao repositório, mas não foi aplicada em produção. Fazer backup D1 e configurar a secret antes de publicar o Worker.
