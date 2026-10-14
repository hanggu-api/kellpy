# Catálogo oficial de APIs PagBank

> Índice navegável das operações e produtos publicados pelo PagBank em 2026-10-10. Para método HTTP, campos, cabeçalhos, schemas e respostas, abra a página `.md` de cada operação: o próprio PagBank publica nela o OpenAPI atualizado.

## Fundamentos

- [Primeiros passos](https://developer.pagbank.com.br/docs/primeiros-passos.md), [ambientes](https://developer.pagbank.com.br/docs/ambientes-disponiveis.md), [token](https://developer.pagbank.com.br/docs/token-de-autenticacao.md), [chaves e idempotência](https://developer.pagbank.com.br/docs/chaves-publicas-e-de-idempotencia.md), [certificado digital](https://developer.pagbank.com.br/docs/certificado-digital.md), [testes](https://developer.pagbank.com.br/docs/testar-integracao.md) e [homologação](https://developer.pagbank.com.br/docs/solicitar-homologacao.md).

## Chaves públicas

- [Criar](https://developer.pagbank.com.br/reference/criar-chave-publica.md), [consultar](https://developer.pagbank.com.br/reference/consultar-chave-publica.md) e [alterar](https://developer.pagbank.com.br/reference/alterar-chave-publica.md).

## Connect

- [Criar aplicação](https://developer.pagbank.com.br/reference/criar-aplicacao.md), [consultar aplicação](https://developer.pagbank.com.br/reference/consultar-aplicacao.md).
- [Solicitar autorização Connect Authorization](https://developer.pagbank.com.br/reference/solicitar-autorizacao-via-connect-authorization.md) ou [via SMS](https://developer.pagbank.com.br/reference/solicitar-autorizacao-via-sms.md).
- [Obter](https://developer.pagbank.com.br/reference/obter-access-token.md), [renovar](https://developer.pagbank.com.br/reference/renovar-access-token.md) e [revogar access token](https://developer.pagbank.com.br/reference/revogar-access-token.md); [erros](https://developer.pagbank.com.br/reference/codigos-de-erro-connect.md).

## Cadastro e certificado

- [Objeto Account](https://developer.pagbank.com.br/reference/objeto-account.md), [criar](https://developer.pagbank.com.br/reference/criar-conta.md) e [consultar conta](https://developer.pagbank.com.br/reference/consultar-conta.md); [erros](https://developer.pagbank.com.br/reference/codigos-de-erro-cadastro.md).
- [Criar certificado digital](https://developer.pagbank.com.br/reference/criar-certificado-digital.md) e [erros](https://developer.pagbank.com.br/reference/codigos-de-erro-certificado-digital.md).

## Pedidos e pagamentos (Order)

- Objetos: [Order](https://developer.pagbank.com.br/reference/objeto-order.md) e [Charge](https://developer.pagbank.com.br/reference/objeto-charge.md).
- Operações: [criar pedido](https://developer.pagbank.com.br/reference/criar-pedido.md), [consultar pedido](https://developer.pagbank.com.br/reference/consultar-pedido.md), [consultar por parâmetros](https://developer.pagbank.com.br/reference/consultar-pedido-parametros.md), [pagar](https://developer.pagbank.com.br/reference/pagar-pedido.md), [consultar pagamento](https://developer.pagbank.com.br/reference/consultar-pagamento.md), [capturar](https://developer.pagbank.com.br/reference/capturar-pagamento.md) e [cancelar](https://developer.pagbank.com.br/reference/cancelar-pagamento.md).
- Complementares: [criar sessão 3DS](https://developer.pagbank.com.br/reference/criar-sessao-autenticacao-3ds.md), [consultar taxas](https://developer.pagbank.com.br/reference/consultar-taxas-transacao.md), [validar/armazenar cartão](https://developer.pagbank.com.br/reference/validar-armanezar-cartao-pagbank.md), [motivos de compra negada](https://developer.pagbank.com.br/reference/motivos-de-compra-negada.md) e [erros](https://developer.pagbank.com.br/reference/codigos-de-erro-order.md).
- Webhooks: [eventos](https://developer.pagbank.com.br/reference/webhooks.md) e [autenticidade](https://developer.pagbank.com.br/reference/confirmar-autenticidade-da-notificacao.md).
- Casos publicados: pedido simples; QR Code Pix; cartão para facilitadores; repasse de taxa; cartão PCI; token de bandeira ou PagBank; recorrência; 3DS externo ou PagBank; boleto; Pagar com PagBank via QR/deeplink; SDWO; Google Pay; Apple Pay; recorrência Elo. Veja a [lista completa de casos](https://developer.pagbank.com.br/reference/casos-de-uso.md).
- Split: [consultar divisão](https://developer.pagbank.com.br/reference/consultar-divisao-do-pagamento.md), [liberar custódia](https://developer.pagbank.com.br/reference/liberar-divisao-de-pagamento-com-custodia.md) e [guias de divisão](https://developer.pagbank.com.br/reference/divisao-de-pagamento.md), incluindo Pix, custódia, captura parcial, cancelamento e chargeback.

## Checkout PagBank

- [Objeto](https://developer.pagbank.com.br/reference/objeto-checkout.md), [criar](https://developer.pagbank.com.br/reference/criar-checkout.md), [consultar](https://developer.pagbank.com.br/reference/consultar-checkout.md), [ativar](https://developer.pagbank.com.br/reference/ativar-checkout.md), [inativar](https://developer.pagbank.com.br/reference/inativar-checkout.md), [webhooks](https://developer.pagbank.com.br/reference/webhooks-checkout.md) e [erros](https://developer.pagbank.com.br/reference/codigos-de-erro-checkout.md).

## Pagamentos recorrentes

- Chaves: [consultar](https://developer.pagbank.com.br/reference/consultar-chave-publica-pagamento-recorrente.md) e [criar](https://developer.pagbank.com.br/reference/criar-chave-publica-pagamento-recorrente.md).
- Preferências de notificação: [consultar](https://developer.pagbank.com.br/reference/consultar-preferencias-notificacoes.md) e [alterar](https://developer.pagbank.com.br/reference/alterar-preferencias-notificacoes.md).
- Planos: [objeto](https://developer.pagbank.com.br/reference/objeto-plano.md), [criar](https://developer.pagbank.com.br/reference/criar-plano.md), consultar/listar, alterar, ativar e inativar.
- Assinantes: [objeto](https://developer.pagbank.com.br/reference/objeto-assinante.md), criar, consultar/listar, alterar cadastro e forma de pagamento.
- Assinaturas: [objeto](https://developer.pagbank.com.br/reference/objeto-assinatura.md), criar, consultar/listar, listar faturas, alterar, cancelar, suspender, ativar e remover cupons.
- Financeiro: consultar fatura, listar/consultar pagamentos, criar/consultar/listar estornos, listar pagamentos e consultar/alterar/executar retentativas.
- Também há [cupons](https://developer.pagbank.com.br/reference/objeto-cupom.md), [testes](https://developer.pagbank.com.br/reference/testar-sua-integracao-pagamentos-recorrentes.md), [webhooks](https://developer.pagbank.com.br/reference/webhooks-assinaturas.md) e [erros](https://developer.pagbank.com.br/reference/codigos-de-erros-assinaturas.md).

## Notificações e chargeback

- Notificações: [criar](https://developer.pagbank.com.br/reference/criar-preferencia.md), consultar, listar, alterar e deletar preferência; [validação](https://developer.pagbank.com.br/reference/validacao-de-autenticidade.md).
- Chargeback: [objeto](https://developer.pagbank.com.br/reference/objeto-chargeback.md), [consultar](https://developer.pagbank.com.br/reference/consultar-chargeback.md), [objeto disputa](https://developer.pagbank.com.br/reference/objeto-disputa.md), [criar](https://developer.pagbank.com.br/reference/criar-disputa.md) e [consultar disputa](https://developer.pagbank.com.br/reference/consultar-disputa.md).

## Outros produtos oficiais

- [EDI](https://developer.pagbank.com.br/docs/edi.md), extrato EDI e cenários de teste.
- Mundo físico: SmartPOS, PlugPag, TEF, Tap On e ClubePag — índice em <https://developer.pagbank.com.br/llms.txt>.
- Plataformas de e-commerce (Magento, WooCommerce, Shopify, VTEX e outras) — índice em <https://developer.pagbank.com.br/llms.txt>.
