# PagBank — base de conhecimento do projeto

> Referência compartilhada para pessoas e agentes de IA. Atualizada em 2026-10-10 a partir da documentação oficial do PagBank. Esta é uma síntese de integração, não uma cópia da documentação do provedor.

## Fonte canônica e atualização

- Índice para agentes: <https://developer.pagbank.com.br/llms.txt>
- Portal e API Reference: <https://developer.pagbank.com.br/>
- Uma página pode ser lida em Markdown acrescentando `.md` à URL; as páginas de referência incluem o contrato OpenAPI.
- Antes de implementar ou alterar uma chamada PagBank, consulte a página oficial do endpoint e registre nesta base qualquer mudança relevante. Produtos, campos, URLs, requisitos de homologação e regras antifraude podem mudar.

O catálogo de recursos publicado pelo PagBank está em [PAGBANK_API_CATALOG.md](./PAGBANK_API_CATALOG.md). Ele relaciona todas as famílias e operações listadas no índice oficial, com links diretos.

## Regras transversais

- As APIs são REST/JSON. Use `Authorization: Bearer <token>` quando o contrato do endpoint indicar autenticação.
- Base sandbox: `https://sandbox.api.pagseguro.com`; produção: `https://api.pagseguro.com`.
- Valores monetários de Orders/Charges são inteiros em centavos e a moeda suportada é `BRL`.
- Nunca exponha token privado, `client_secret`, refresh token, dados de cartão ou o token de autenticação de webhook no Flutter, frontend ou logs.
- Execute no sandbox e conclua a homologação antes de produção. Preserve idempotência na criação de pedidos/pagamentos quando o contrato aplicável a exigir.
- Não confie apenas no payload recebido pelo webhook: valide a autenticidade e depois consulte o recurso PagBank para confirmar estado e valor antes de atualizar dados locais.

## Segurança de webhooks

A documentação de Orders informa a validação via `x-authenticity-token`: compare-o em tempo constante com `SHA-256("{token-da-conta}-{payload-raw}")`. O corpo deve ser preservado sem reserialização para a verificação. Evento sem assinatura válida deve ser descartado. Consulte a [referência oficial](https://developer.pagbank.com.br/reference/confirmar-autenticidade-da-notificacao.md) antes de alterar este comportamento.

## Como este projeto usa PagBank

| Área | Código responsável | Uso atual |
| --- | --- | --- |
| Cliente HTTP e ambiente | `backend/src/lib/pagbank.ts` | Seleciona sandbox/produção, Bearer token, timeout de 15 s e normaliza falhas como `PagBankApiError`. |
| Connect do motorista | `backend/src/routes/pagbank.ts`, `backend/src/lib/pagbankConnectSms.ts` | Cria aplicação, inicia autorização SMS/OAuth, troca/renova token e salva tokens cifrados. |
| Conta de motorista | `backend/src/lib/pagbankAccount.ts` | Cria conta sandbox mediante fluxo administrativo. |
| Cartão | `backend/src/routes/pagbank.ts` | Busca/cria chave pública, envia apenas cartão criptografado ao PagBank e armazena token cifrado e metadados mínimos. |
| Pix/cartão da corrida | `backend/src/routes/pagbank.ts` | Cria/consulta pedido, persiste `externalId`, confirma status e valor antes de marcar a corrida como paga. |
| Split | `backend/src/lib/pagbank.ts` | Gera divisão fixa: taxa da plataforma + saldo do motorista; valida inteiros, valor positivo e recebedores diferentes. |
| Dados persistidos | `backend/prisma/schema.prisma` | `PagBankConnection`, `PagBankPlatformApplication`, `PagBankOAuthState` e `PagBankSavedCard`. Segredos são cifrados. |

### Chamadas externas já presentes

| Método e rota PagBank | Finalidade no projeto |
| --- | --- |
| `POST /oauth2/application` | Cadastrar a aplicação Connect no sandbox. |
| `POST /oauth2/token` e `POST /oauth2/refresh` | Obter e renovar credenciais Connect. |
| `POST /public-keys` | Obter chave pública de cartão. |
| `POST /tokens/cards` | Converter cartão criptografado em token PagBank. |
| `POST /orders` | Criar cobrança Pix ou cartão, com referências, item, notificação e split quando aplicável. |
| `GET /orders/{order_id}` | Reconciliar o pedido após webhook ou polling. |
| `POST /accounts` | Criar conta sandbox pelo utilitário administrativo. |

As rotas internas são montadas sob `/api/v1/payments/pagbank`; leia `backend/src/routes/pagbank.ts` para os controles de autorização e os contratos internos. Elas não são rotas públicas do PagBank.

## Fluxo de pagamento de corrida

1. Motorista conecta sua conta PagBank; a plataforma guarda os tokens cifrados e o `accountId`.
2. Ao terminar a corrida, o backend calcula centavos e monta o split com taxa da plataforma e repasse ao motorista.
3. Para Pix ou cartão, o backend cria o Order e salva seu identificador externo em uma transação local.
4. O PagBank notifica o backend e/ou o cliente faz polling. O backend consulta novamente `GET /orders/{id}`.
5. Só depois de conferir ID, estado e valor em centavos, a transação e a corrida passam a `PAID`; estados finais recusados/expirados passam a `FAILED`.

## Lista de verificação para mudanças

- Consulte a página `.md` e o OpenAPI oficial da operação exata.
- Mantenha valores em centavos e referências idempotentes.
- Verifique autorização por papel e propriedade da corrida/cartão no backend.
- Preserve criptografia em repouso para tokens e documento do titular.
- Valide webhook no corpo bruto e confirme a operação pela API antes de efetivar pagamento local.
- Atualize testes de unidade/integração e este documento quando houver novo endpoint ou produto.
