# Mercado Pago Marketplace — sandbox de corridas reais

> **Obsoleto para novas corridas.** Este documento descreve o fluxo antigo de
> cartão/Pix online por vendedor. O app agora usa somente pagamento presencial
> na Point, com split solicitado na ordem. Consulte
> [mercadopago-point-split.md](./mercadopago-point-split.md). Este material fica
> apenas como referência para código e dados legados.

## Escopo desta etapa

Esta etapa mantém Stripe inalterado e implementa pagamento de corridas reais do app em sandbox:

- OAuth PKCE de uma conta vendedora Mercado Pago de teste do motorista.
- Armazenamento criptografado do Access Token, Refresh Token e Public Key do vendedor no perfil `Provider`.
- Criação da corrida com a tarifa calculada pelo app; cobrança após a conclusão usando o valor final persistido no backend.
- Cartão tokenizado e salvo na carteira Mercado Pago de cada vendedor, com comissão sandbox padrão de R$ 0,50 por corrida.
- Pagamento Pix pelo endpoint de pagamentos do vendedor, com a mesma comissão e confirmação por webhook.

O passageiro não precisa de conta Mercado Pago. Como o split direto exige a credencial do motorista vendedor, o cartão salvo fica vinculado à carteira daquele motorista: ao pagar com um motorista novo, o passageiro cadastra o cartão para ele também. O CVV é solicitado novamente para cada cobrança; PAN e CVV nunca são enviados ao backend nem armazenados pelo FlowAI.

O app Flutter precisa apontar para o backend que receberá o release. As credenciais Marketplace ficam somente no ambiente privado desse backend; esta integração aceita pagamentos apenas quando `MERCADOPAGO_ENVIRONMENT=sandbox`. As demais operações do app continuam usando o ambiente definido pela configuração normal do app.

## Configuração no ambiente sandbox

1. Crie/configure uma aplicação no Mercado Pago Developers para Marketplace e habilite o fluxo OAuth com PKCE.
2. Cadastre a URL de retorno exatamente como:

   `https://<host-publico-do-backend>/api/v1/payments/mercadopago/callback`

3. No painel atual, copie o valor identificado pelo rótulo **Client ID** e o **Client Secret** da mesma aplicação em **Produção > Credenciais de produção**. Na tela recente, o Client ID pode ser o mesmo número mostrado como número da aplicação; siga o rótulo **Client ID** para identificar o campo. Não use Public Key nem Access Token. A documentação OAuth determina que o backend envie `test_token: true` na troca do authorization code para gerar tokens sandbox. O backend já faz essa troca e não usa o Access Token de produção.
4. Configure apenas no `.env` privado do backend:

   ```env
   MERCADOPAGO_ENVIRONMENT=sandbox
   MERCADOPAGO_CLIENT_ID=
   MERCADOPAGO_CLIENT_SECRET=
   MERCADOPAGO_REDIRECT_URI=https://<host-publico-do-backend>/api/v1/payments/mercadopago/callback
   MERCADOPAGO_ENCRYPTION_KEY=
   MERCADOPAGO_WEBHOOK_SECRET=
   MERCADOPAGO_WEBHOOK_URL=https://<host-publico-do-backend>/api/v1/payments/mercadopago/webhook
   MERCADOPAGO_MARKETPLACE_FEE_CENTS=50
   ```

5. Gere uma chave de criptografia independente da Stripe com `openssl rand -hex 32`. Não envie credenciais ou tokens pelo chat, não as coloque em argumentos de comando nem em arquivos versionados.
6. Configure as variáveis somente no ambiente privado do backend que receberá o release. Não as coloque no app Flutter, no repositório, em argumentos de comando ou no chat. Gere a chave com `openssl rand -hex 32` e guarde-a junto aos demais segredos do servidor.
7. Antes do deploy, faça backup validado do banco. As quatro migrations desta integração são aditivas e criam colunas/tabelas e índices; elas ainda não foram aplicadas por este worktree. O deploy precisa executar `prisma migrate deploy` após o backup.
8. Crie/seleciona contas brasileiras de teste de vendedor e comprador no painel de desenvolvedores do Mercado Pago. Guarde os dados em local seguro; o passageiro do FlowAI não precisa entrar no site Mercado Pago.
9. Conecte somente a conta vendedora de teste no perfil do motorista. Para testar cartão, use a conta de comprador e os dados oficiais de cartão de teste recomendados pelo Mercado Pago; não use a conta proprietária da aplicação como vendedor nem comprador.
10. Em **Webhooks** da aplicação Mercado Pago, selecione **Modo de teste**, configure a URL pública terminada em `/api/v1/payments/mercadopago/webhook` e habilite o evento de pagamentos. Configure a chave de assinatura correspondente como `MERCADOPAGO_WEBHOOK_SECRET` no ambiente privado do backend.

   O endpoint também pode receber notificações `mp-connect` como `application.authorized`; elas são confirmadas e ignoradas, pois não representam pagamentos. Se configurar URL na aba de produção, use o mesmo endpoint para essas notificações informativas, mas não habilite pagamentos reais nesta etapa. Não configure o IPN legado para este fluxo: ele usa outra rota e outro formato de notificação.
## Fluxo de teste

1. Entre no app como motorista de teste e abra **Perfil e veículo**.
2. Se outra conta de vendedor já estiver conectada, toque em **Desconectar conta** no perfil do motorista e confirme. Isso remove do FlowAI os tokens OAuth criptografados e os dados de vínculo, mas não apaga a conta Mercado Pago nem o histórico de pagamentos. Depois, toque em **Conectar vendedor de teste** e autorize a aplicação com a conta de teste do motorista desejada.
3. Após o backend concluir o OAuth, o navegador retorna ao app em **Perfil e veículo**, que atualiza o status da conexão ao reabrir/resumir.
4. No app, como passageiro, escolha **Mercado Pago (sandbox)** e solicite a corrida normalmente. O despacho só oferece a corrida a motoristas com conta vendedora de teste conectada.
5. O motorista aceita, inicia e conclui a corrida. Somente então o app mostra pagamento por **cartão** ou **Pix**. Não há mais cobrança fictícia de valor fixo: os pagamentos são iniciados a partir do valor final da corrida concluída.
6. No primeiro pagamento com aquele motorista, informe os dados nos campos seguros do SDK Mercado Pago. O app envia ao backend somente o token de cartão de uso único; o backend associa o token à carteira Mercado Pago do vendedor. O app solicita o CVV e CPF do titular para criar o token de cobrança e cobra o valor final da corrida.
7. Em corridas futuras com o mesmo motorista, selecione o cartão salvo e informe CVV/CPF. Para outro motorista, cadastre o cartão uma vez na carteira daquele vendedor.
8. Para Pix, o backend cria o pagamento diretamente na conta vendedora e exibe o QR Code e o código copia-e-cola. A corrida só fica paga após confirmação do Mercado Pago.
9. O webhook assinado é validado no servidor e o pagamento é consultado com o Access Token do vendedor antes de reconciliar a corrida. Não use a página de retorno nem a resposta do app como prova de pagamento.

## Segurança e limitações

- OAuth exige motorista autenticado, `state` aleatório de uso único e PKCE S256. O code verifier e os tokens são criptografados com AES-256-GCM.
- A URL de autorização envia `platform_id=mp`, conforme o exemplo OAuth oficial para aplicações de plataforma/marketplace.
- Os endpoints de conexão, tokenização e pagamento respondem somente no modo sandbox; valor, comissão, vendedor e corrida são obtidos/validados no backend. O frontend nunca recebe Access Token ou Refresh Token do vendedor.
- A carteira do passageiro é escopada ao motorista (`providerId`); credenciais de cartão são tokenizadas pelo SDK Mercado Pago. O backend armazena somente identificadores remotos e resumo do cartão (bandeira, quatro últimos dígitos e validade).
- O Mercado Pago pode exigir CVV e CPF para pagamentos com cartão salvo. O CVV e o CPF são usados na requisição imediata, não são persistidos nem incluídos em logs.
- Após salvar os tokens, o callback redireciona para `flowai:///provider/profile?mercadopago=connected`; nenhum código OAuth ou token é enviado ao deep link. O app atualiza o status tanto ao processar essa rota quanto ao voltar do navegador.
- O logger da API registra somente o caminho, sem query string; a configuração Nginx sandbox também desativa access log especificamente no callback, pois o Mercado Pago envia o authorization code na query.
- A API não realiza refresh token ainda. Se a autorização expirar, o motorista deve conectar novamente nesta etapa.
- **Desconectar conta** limpa no banco do FlowAI os tokens OAuth do motorista e estados PKCE pendentes; não solicita revogação da autorização na conta Mercado Pago nem altera pagamentos existentes.
- O webhook ignora e confirma eventos que não sejam pagamentos; para pagamentos, valida `x-signature` com o segredo da aba de teste, consulta o pagamento na API autenticada do vendedor e só atualiza tentativas cujo vendedor, valor e moeda correspondam. Dados pessoais do comprador e payload integral do provedor não são persistidos.
- O callback é um endpoint público obrigatório do OAuth; não exige login do navegador, mas valida `state`, validade e uso único.
- O teste comprova apenas criação e confirmação de pagamentos sandbox de corridas com split; não confirma aprovação de credenciais live, disponibilidade de saldo, custos finais, saque ou elegibilidade comercial em produção. O fluxo legado de Checkout Pro e a cobrança fixa de prova foram removidos.

## Fontes oficiais

- [Marketplace e split Checkout Transparente](https://www.mercadopago.com.br/developers/pt/docs/checkout-pro-preferences/how-tos/integrate-marketplace)
- [Checkout API — cartão e tokenização](https://www.mercadopago.com.br/developers/pt/docs/checkout-api-orders/payment-methods/credit-card)
- [Salvar cartão](https://www.mercadopago.com.br/developers/pt/docs/checkout-api-orders/payment-methods/credit-card/advanced-features/save-card)
- [OAuth](https://www.mercadopago.com.br/developers/pt/docs/security/oauth/creation)
- [Credenciais da aplicação](https://www.mercadopago.com.br/developers/pt/docs/your-integrations/credentials)
- [Detalhes da aplicação e OAuth/PKCE](https://www.mercadopago.com.br/developers/pt/docs/your-integrations/application-details)
