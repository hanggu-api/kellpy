# Auditoria pré-lançamento — 19/09/2026

**Resultado: bloqueado para lançamento.** Auditoria do estado local de `backend` e `app_flutter`, incluindo alterações já presentes no workspace. Não constitui validação de produção nem aprovação das lojas. Esta rodada executou verificações e revisou código; não corrigiu os achados.

## Verificações executadas

| Comando | Resultado |
| --- | --- |
| `npm test --workspace backend` | 42 testes passaram, 1 falhou; 14 arquivos |
| `npm run typecheck --workspace backend` | Falhou com 101 diagnósticos TypeScript |
| `npm run lint --workspace backend` | 0 erros, 6 avisos |
| `cd app_flutter && flutter test --no-pub` | 10 testes passaram, 1 falhou |
| `cd app_flutter && flutter analyze --no-pub` | 17 apontamentos (5 warnings, 12 infos); execução também apresentou `Too many open files`, portanto não é uma validação limpa |

A primeira execução do Vitest encontrou `listen EPERM` no sandbox. A repetição autorizada com portas locais disponíveis produziu o resultado acima. Flutter exigiu acesso ao cache do SDK fora do workspace. Testes usam mocks e não demonstram funcionamento real de banco, OAuth, GPS ou push.

Falhas de testes:

- `backend/src/routes/geo.autocomplete.test.ts:36`: espera HTTP 200, recebe 503. O teste simula Mapbox, mas a rota atual em `geo.ts:83` exige Google Places. A falha demonstra desalinhamento do teste com a integração atual; não prova indisponibilidade do serviço em produção.
- `app_flutter/test/widget_test.dart:23`: procura o texto `Entrar no App`, ausente na tela atual. É uma expectativa de interface desatualizada; esse teste não valida autenticação.
- O Vitest instalado informa versão 5.0.0, enquanto `backend/package.json` declara `^2.1.1`. A execução não comprova reprodutibilidade de uma instalação limpa.

## Achados críticos e altos

### 1. Crítico — login social permite emissão de sessão sem comprovação de identidade

Evidência: `backend/src/routes/auth.ts:82` e `:140`. As rotas aceitam `googleId`/`appleId` e e-mail do corpo, procuram usuário pelo identificador **ou pelo e-mail**, e emitem JWT sem verificar token assinado Google/Apple. Pelo código, o e-mail de uma conta ativa pode selecionar a conta e obter uma sessão sem sua senha, inclusive preservando o papel da conta. Não foi feito teste contra contas reais.

No Flutter, `app_flutter/lib/screens/shared/login_screen.dart:362` gera identificadores e e-mails fictícios usando timestamp. Não existe autenticação OAuth real nesse fluxo.

Critério de fechamento: identidade derivada de token verificado do provedor, vinculação de contas autenticada e testes negativos de token inválido, emissor/audiência incorretos e e-mail arbitrário; login real em Android e iOS.

### 2. Alto — backend não passa na compilação

O schema atual exige `id` e `updatedAt` em vários modelos, enquanto chamadas de criação omitem esses campos. Relações do schema como `User` e `Provider` divergem de referências como `user`, `provider`, `services` e `locations` no código. Exemplos: `backend/prisma/schema.prisma:343`, `backend/src/routes/auth.ts:56`, `backend/src/lib/geo.ts:55`.

Além disso, `backend/src/lib/google_places.ts:192` referencia `effLat` e `effLng` sem declaração. Esse ramo pode falhar ao calcular distância de resultados com coordenadas.

Critério de fechamento: schema, cliente Prisma e chamadas alinhados; typecheck aprovado; migrações e fluxos de criação/localização exercitados em banco isolado. Nenhuma migração foi aplicada nesta auditoria.

### 3. Alto — exclusão não cobre contas sociais e não elimina todos os dados pessoais

`DELETE /auth/me` (`auth.ts:265`), usado pelo Flutter, exige senha; contas sociais são criadas sem senha utilizável (`passwordHash` padrão vazio). A rota desativa e anonimiza nome/e-mail/telefone, mas mantém identificadores sociais, avatar, FCM e registros relacionados, incluindo localização e verificação. Não é hard-delete.

Existe ainda `DELETE /users/me` (`users.ts:75`), que apenas desativa usuário/prestador e responde que houve exclusão, preservando os dados pessoais e sem o cancelamento de corridas da outra rota.

Critério de fechamento: comportamento de exclusão consistente, reautenticação disponível para cada modalidade de login e verificação dos dados removidos/retidos, inclusive arquivos externos. A necessidade de retenção deve ser definida explicitamente; esta auditoria não conclui conformidade legal ou das lojas.

### 4. Alto — push não está integrado de ponta a ponta

`main.dart` inicializa Firebase, mas a busca em `app_flutter/lib` não encontrou uso de `FirebaseMessaging`, solicitação de permissão, obtenção/renovação de token ou handlers de mensagens. Em `backend/src`, `sendPushNotification` aparece apenas na definição em `lib/fcm.ts`; não há chamadas de despacho/status nem fluxo de registro do `fcmToken`.

`backend/src/lib/fcm.ts:16` retorna sucesso quando a chave não está configurada, apenas simulando envio. Portanto a presença do helper e da dependência não comprova entrega.

Critério de fechamento: registrar/renovar/remover tokens por sessão e dispositivo, conectar eventos ao envio e comprovar recebimento em primeiro plano, segundo plano e app encerrado em ambas as plataformas.

### 5. Alto — histórico e corrida permanecem em memória ao trocar de usuário

`ServiceProvider` é criado uma vez em `app_flutter/lib/main.dart` e guarda `_requests` e `_currentRequest`. O logout em `AuthProvider` limpa autenticação, mas não reinicializa o provider de corridas. Não há método de reset nem vínculo de ciclo de vida com a identidade autenticada.

Em `ride_status.dart:79`, a tela usa qualquer `currentRequest` antes de verificar o ID solicitado e lança exceção se não houver corrida em cache, antes de terminar a primeira atualização assíncrona. Isso pode mostrar corrida anterior ou falhar ao abrir uma corrida sem cache.

Critério de fechamento: teste de usuário A → logout → usuário B, limpeza de estado, descarte de respostas antigas e abertura de corrida por ID com cache vazio.

### 6. Alto — WebSockets já conectados sobrevivem à revogação no servidor

`backend/src/lib/ws.ts` verifica `active` e `sessionVersion` somente na conexão. Logout/exclusão alteram a versão no banco, mas não fecham os sockets existentes; `sendToUser` e `sendToService` enviam sem nova checagem. Um socket mantido aberto pode continuar recebendo eventos após revogação. Os testes existentes verificam autorização de entrada nas salas, não revogação posterior.

Critério de fechamento: socket autenticado antes do logout/exclusão deixa de receber dados depois da revogação, inclusive quando mantido por outro cliente.

## Outros pontos relevantes

- Perfil: `users.ts` verifica conflito de e-mail, mas não de telefone. Violação de unicidade pode cair no handler genérico 500. O handler em `app.ts` também transforma erros de JSON inválido em 500, em vez de preservar erro de entrada.
- Logout: `AuthService.logout` aguarda HTTP sem timeout antes de apagar credenciais locais. Uma requisição pendurada pode impedir a saída; falha de rede não garante revogação remota.
- Rastreamento: a rota `/providers/location` valida coordenadas, persiste localização e publica `location:update`. A tela `ride_status.dart` não escuta esse evento; atualiza dados por polling a cada 3 segundos. O motorista envia localização por timer de 15 segundos. Não há comprovação de continuidade com app suspenso/tela bloqueada; permissões declaradas não demonstram execução em background.
- Android: há `key.properties` local, mas certificado/assinatura final não foram validados. O Gradle permite assinatura debug quando esse arquivo não existe. Nenhum AAB/IPA release foi gerado ou validado nesta rodada.

## Roteiro manual pendente

Registrar plataforma/versão, versão do app, ambiente, conta de teste, horário, resultado esperado/obtido e evidência. Usar contas descartáveis e ambiente de homologação para exclusões.

| Fluxo | Procedimento e resultado esperado | Estado |
| --- | --- | --- |
| Cadastro e perfil | Criar cliente/motorista; editar nome/contatos; reiniciar; testar e-mail/telefone duplicados e rede indisponível | Pendente |
| Google e Apple | Após corrigir integração, concluir login nativo, cancelar consentimento e repetir login; identidade deve permanecer a mesma | Bloqueado pelo código |
| Sessão | Entrar, reiniciar, expirar/revogar sessão, sair offline e alternar usuários sem reaproveitar histórico | Pendente |
| Corrida completa | Dois dispositivos: solicitar, ofertar/aceitar, chegar, iniciar, concluir, pagar e avaliar; testar cancelamento em cada estado | Pendente |
| GPS/mapa | Negar/permitir localização; deslocar motorista; observar marcador no passageiro; perder rede e reconectar; bloquear tela e retomar | Pendente |
| Push | Permitir/negar notificações; receber despacho/status em foreground/background/app encerrado; tocar e abrir corrida correta | Bloqueado pela integração |
| Exclusão | Contas senha/Google/Apple; excluir, tentar reutilizar JWT/socket e entrar novamente; verificar banco e arquivos vinculados | Bloqueado parcialmente |
| Artefatos de loja | Instalar builds release assinados; validar identificadores, versões, certificados, permissões e configurações por plataforma | Pendente |

Não foram validados SMS, serviços externos reais, APNs, envio FCM, políticas atuais das lojas, infraestrutura de produção, execução das migrações ou desempenho sob carga. A auditoria cobre os fluxos acima, não uma garantia de que todo comportamento do aplicativo foi exercitado.
