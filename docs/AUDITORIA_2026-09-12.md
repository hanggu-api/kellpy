# Auditoria técnica e correções — 12/09/2026

Escopo: backend Express/Prisma, aplicativo principal `app_flutter`, painel React e scripts locais. Foram revisados estrutura, contratos HTTP, autenticação, salas WebSocket, criação e acompanhamento de corridas, geocodificação, limitação de requisições e execução local. Não se trata de certificação de produção nem de revisão exaustiva de todas as linhas.

## Erros corrigidos

| Área | Problema observado | Correção |
| --- | --- | --- |
| WebSocket backend | Qualquer usuário autenticado podia assinar a sala de qualquer corrida pelo ID | Verificação de participação antes de entrar na sala; cliente, motorista atribuído e administrador autorizados |
| WebSocket backend | Mensagens podiam usar o limite padrão elevado da biblioteca | Limite explícito de 16 KiB; tratamento de erros desde o início da conexão |
| WebSocket Flutter | Token aparecia na URL dos logs; conexão marcada como pronta antes do handshake | Log sem token e espera por `channel.ready`; reconexões duplicadas e temporizador de estabilidade corrigidos |
| Flutter/corridas | Atualização de corrida ausente da lista acessava índice -1 | Inserção ou atualização conforme existência local |
| Flutter/API | Preço e comentário opcionais eram enviados como `null`, rejeitado pelos schemas | Omissão dos campos ausentes; criação aceita HTTP 200 e 201 |
| Flutter/API | Cabeçalho podia conter `Bearer null`; respostas completas eram logadas pelo cliente genérico | Cabeçalho condicional e logs de resposta sem conteúdo |
| Busca de endereços | Resposta antiga podia reaparecer após apagar ou alterar a pesquisa | Invalidação imediata da consulta anterior |
| OSM backend | Requisições concorrentes aguardavam o mesmo intervalo e disparavam juntas | Fila para espaçar os inícios das requisições; teste com relógio controlado |
| OSM backend | Identificadores aceitavam coordenadas vazias ou fora da faixa | Validação antes da consulta remota |
| Geolocalização | Busca de prestadores aceitava latitude/longitude fora da faixa e raio não positivo | Rejeição desses parâmetros |
| Painel/serviços | Tela consumia `pickupAddress`, `destinationAddress`, `price` e `finalPrice`, ausentes na API | Uso de `originAddress`, `destAddress`, `suggestedPrice`; coluna explicitamente de preço sugerido |
| Painel/serviços | Status `OFFERS_SENT` não correspondia ao backend | Uso de `OFFERED` e inclusão de `ARRIVED` |
| Painel/prestadores | API não retornava `_count.requests`, consumido pela tela | Inclusão da contagem |
| Painel/listagens | Resultado vazio mantinha “Carregando” indefinidamente | Estado de carregamento separado do resultado vazio |
| Auditoria HTTP | `take` inválido podia chegar ao Prisma como NaN ou decimal | Validação de inteiro positivo |
| Execução local | `npm run mobile` apontava ao esqueleto experimental | Uso do script do Flutter principal |
| Backend persistente | Falha de compilação era ignorada, permitindo iniciar código antigo | Compilação obrigatória com erro visível; exportação de PORT |

## Validação executada

- Backend: compilação TypeScript e ESLint sem avisos após as correções.
- Testes unitários: cobertura adicional para acesso às salas WebSocket, espaçamento de requisições OSM, coordenadas inválidas e limite real de requisições/expiração da janela.
- Flutter: análise estática sem problemas e quatro testes aprovados, incluindo três regressões de contratos de corrida.
- Painel: build TypeScript/Vite aprovado.
- Scripts alterados: validação de sintaxe Bash e `git diff --check`.
- Integração real: `python3 tools/e2e_test.py --base-url http://127.0.0.1:3101/api/v1` aprovado nas 16 etapas, contra a API compilada e o banco local. Inclui autenticação, autorização negativa, cancelamento, idempotência, despacho/aceite, evolução da corrida, pagamento CASH, avaliação e exclusão.
- Corrida E2E: `a9c67902-b414-4c8d-b40b-78b5e83ccc1e`. O script mantém registros identificados como E2E no banco para auditoria.

## Pendências e limites da análise

1. **Aprovação de identidade:** as alterações já existentes no workspace retiraram verificações de aprovação das rotas de corridas/prestadores. Essas remoções não foram revertidas. É necessário definir e validar a exigência de aprovação antes de disponibilizar o serviço ao público.
2. **Migrações:** schema e migration inicial já estavam modificados. Não foi aplicado reset nem alterado o histórico do banco nesta revisão. A compatibilidade com bancos que já aplicaram essa migration ainda precisa de validação específica.
3. **Configuração mobile:** o fallback Android já estava fixado em `192.168.1.7`. Ele foi preservado; o script oficial fornece as URLs por `dart-define`. Execução direta fora dessa rede continua dependendo da configuração correta.
4. **Rate limit em produção:** armazenamento em memória por processo; perde contadores ao reiniciar. Atrás de proxy, a identidade de IP depende da configuração de confiança do Express, que não foi alterada. Os testes locais não demonstram comportamento distribuído.
5. **Mapas:** os testes de regressão usam respostas simuladas. Cobertura real de endereços, disponibilidade dos servidores externos e adequação do modo de busca às condições do provedor não foram homologadas.
6. **Corridas concorrentes:** o fluxo sequencial passou. Carga, transações concorrentes, conflitos de serialização e retomada após quedas ainda precisam de testes específicos.
7. **Sessões WebSocket:** autorização é conferida ao conectar. Revogação imediata de conexões já abertas após logout/bloqueio permanece sem implementação nesta revisão.
8. **Dispositivo:** não houve teste visual em Android/iOS, GPS em segundo plano, perda de rede em aparelho ou publicação em loja. O teste de widget cobre a tela de login; os demais novos testes Flutter validam o provider de corridas.
9. **AWS e pagamentos externos:** não foram alterados nem executados recursos AWS. O pagamento validado é em dinheiro; este teste não comprova integração com PIX/cartão nem verificação facial real.

As alterações que já estavam presentes no diretório foram mantidas. Os resultados acima distinguem execução comprovada de revisão de código e pendências.
