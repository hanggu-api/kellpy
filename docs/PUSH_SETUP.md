# Guia de Push (FCM) — Kelpy

## Backend Cloudflare Worker

O Worker envia notificações por FCM HTTP v1 usando o secret
`FIREBASE_SERVICE_ACCOUNT_JSON`. Configure-o separadamente em cada ambiente
Cloudflare; nunca salve o JSON da service account no repositório. As instruções
de VPS mais abaixo são históricas e não configuram o Worker Cloudflare.

O `project_id` dessa service account precisa ser o mesmo projeto Firebase do
app Android. Neste app, o `google-services.json` aponta para `flowai-c79ac`
(Sender ID `126419833545`). Se o FCM responder `SENDER_ID_MISMATCH`, o Worker
está tentando enviar um token de outro projeto; substitua o secret por uma
service account de `flowai-c79ac` com permissão para enviar mensagens FCM. O
endpoint autenticado `/api/v1/notifications/test` retorna `201` apenas quando
o FCM aceita a mensagem e retorna `fcmStatus`/`fcmErrorCode` em caso de rejeição.
Aceitação pelo FCM ainda não comprova que o Android exibiu o aviso.

O app registra o token FCM por usuário e respeita `pushNotificationsEnabled`.
Os eventos de corrida já enviam push; mensagens do chat agora geram push sem
expor o texto da conversa na tela bloqueada. Ao tocar, o chat abre diretamente.
Avisos gerais podem ser enviados por um administrador em
`https://velodireto-admin.pages.dev/layout` → **Notificações push**. O painel
mostra os dispositivos elegíveis, permite escolher passageiros, motoristas ou
ambos e informa quantos envios foram concluídos. Cada envio aceita até 500
dispositivos habilitados.

## Produção Cloudflare

- Worker: `https://uber-backend.carrobomebarato.workers.dev`, configurado em
  `backend/wrangler.production.toml`.
- D1: `uber-db`; R2: `uber-assets`. Faça backup da D1 antes de aplicar novas
  migrations de produção.
- Todos os builds Flutter, incluindo debug, usam a mesma API e WebSocket de
  produção. O app web de passageiros é publicado em `velodireto-passageiro` e
  o painel administrativo em `velodireto-admin`.
- A publicação do site Flutter não atualiza os aplicativos Android já
  instalados; uma nova versão Android ainda precisa ser distribuída pela loja.

Para validar a entrega, use um dispositivo com permissão de notificações ativa
e token registrado, envie um aviso pelo painel e teste com o app aberto, em
segundo plano e encerrado. A credencial do Worker deve estar válida; o painel
não permite iniciar o envio se ela estiver ausente ou não autorizar o FCM.

## Linha por linha: o que estava quebrado e o que foi corrigido

### Backend — `src/lib/fcm.ts`
| Linha antiga | Problema | Correção |
|---|---|---|
| `FCM_SERVER_KEY` + `https://fcm.googleapis.com/fcm/send` | Endpoint legado **desligado pelo Google (jun/2024)** — todo envio falhava | Migrado para **FCM HTTP v1 via `firebase-admin`** (OAuth2 com Service Account) |
| `if (!serverKey) return true` | **Fingia sucesso** sem config — auditoria apontou falso-positivo | Sem credencial → `return false` + warn explícito |
| `fetch(...)` sem validar token/title | Token lixo gerava request inútil | `normalizeToken()` + checagem de title/body |
| catch genérico | Token morto ficava no banco para sempre | Detecta `not-registered/invalid-token` e **limpa `fcmToken`** |
| — | Sem helper por usuário | Novos `sendPushToUser()` / `sendPushToUsers()` |

### Backend — `src/routes/services.ts`
| Local | Problema | Correção |
|---|---|---|
| dispatch (114-123) | `findUnique().then().catch(()=>{})` — fire-and-forget que **engolia erro** | `sendPushToUser(...).catch(log)` com warn real |
| ofertas/status | Só WS (morre com app fechado); faltava `CANCELLED`, push p/ motorista, `NEW_OFFER`, `PAYMENT` | Push best-effort em: oferta aceita (motorista), nova oferta (cliente), corrida aceita (cliente), todos os status + cancelamento (motorista), pagamento |
| `sendToUser` motorista | Motorista não recebia `service:status` via WS | Adicionado `liveHub.sendToUser(motorista, service:status)` |

### Backend — validação e token
| Arquivo | Problema | Correção |
|---|---|---|
| `lib/validation.ts` | `fcmToken: z.string().optional()` aceitava `""` e barrava `null` (logout não limpava) | `min(10).max(500).regex(/^\S+$/).nullable().optional()` |
| `routes/users.ts` | Mesmo token em 2 contas → **push vazava entre contas** | `updateMany` limpa token de outro usuário |
| `package.json` | Sem `firebase-admin` | Adicionado `firebase-admin@^13` → rodar `npm install` |

### App — Flutter
| Arquivo | Problema | Correção |
|---|---|---|
| `providers/auth_provider.dart` | Pegava token mas **ninguém escutava mensagem** | Novo `services/push_service.dart`: `onMessage` (snackbar), `onBackgroundMessage`, `onMessageOpenedApp` + `getInitialMessage` (tap → `/client/ride/:id`), `onTokenRefresh`, permissão Android 13/iOS |
| `main.dart` | Push nunca inicializado; Firebase sem `firebaseOk` | `PushService.init()` após `runApp` (precisa de contexto), guardado por `firebaseOk` |
| `services/auth_service.dart` | Sem limpeza de token | Novo `clearFcmToken()` (PATCH `fcmToken:null`) |
| `providers/auth_provider.dart` logout | Aparelho continuava recebendo push da conta antiga | `clearFcmToken()` + `deleteToken()` antes do logout |
| AndroidManifest | Sem canal → Android 8+ sem som/invisível | `default_notification_channel_id = rides` (canal = backend `channelId: rides`) |

## Configuração necessária (fora do código)

1. **VPS — instruções históricas; não usadas pelo Worker Cloudflare:**
   ```bash
   cd /home/irismar/uber
   EXPECTED_PROJECT_ID=flowai-c79ac \
   bash tools/setup_firebase_vps.sh 104.251.211.12 root \
     ~/Downloads/flowai-c79ac-firebase-adminsdk.json /opt/flowai-backend
   ```
   O script: valida o JSON (`type=service_account`, `project_id=flowai-c79ac`,
   `private_key` presente — sem exibir o segredo) → `scp` para
   `/opt/flowai-backend/deploy/vps/secrets/firebase-service-account.json`
   (modo 600) → garante `FIREBASE_SERVICE_ACCOUNT_PATH=/run/secrets/...` no
   `.env` da VPS (com backup) → `git pull` + rebuild + migrations + `up -d` →
   verifica montagem, health e logs de push.
   Alternativa manual: os passos 1 a 1 estão comentados dentro do script.
2. **DEV local (opcional):** copie o JSON para fora do repo
   (`~/.secrets/firebase-service-account.json`, modo 600) e descomente
   `FIREBASE_SERVICE_ACCOUNT_PATH` no `backend/.env`.
3. **Android**: `google-services.json` presente e package `com.velodireto.app` confere; a
   entrega também depende de o secret Cloudflare usar uma service account do
   mesmo projeto Firebase (`flowai-c79ac`).
3. **iOS (ainda NÃO funciona)**: falta
   - `ios/Runner/GoogleService-Info.plist` (baixar do Firebase Console, bundle `com.velodireto.app`),
   - capability **Push Notifications** + **Background Modes → Remote notifications** no Xcode,
   - chave **APNs** (.p8) cadastrada no Firebase Console → Cloud Messaging.
   - Sem isso, iPhone não recebe push (Android OK).

## Verificação de produção — 21/09/2026

- Havia dois usuários ativos com token FCM: um `PROVIDER` (motorista) e um `CLIENT` (passageiro).
- O Firebase estava configurado, mas a VPS apontava `FIREBASE_SERVICE_ACCOUNT_PATH` para `/app/secrets/...`, enquanto o volume Docker montava o arquivo em `/run/secrets/...`.
- Depois de corrigir o caminho e ajustar o arquivo para o usuário não-root do container (`node`, modo `600`), o envio FCM real retornou sucesso para os dois dispositivos.
- A API permaneceu saudável: health `200`, containers `api` e `simulator` em execução.

## Teste manual (2 aparelhos)
1. Motorista online + cliente solicita → motorista recebe push "Nova corrida disponível" com app fechado.
2. Motorista oferta → cliente recebe "Nova oferta".
3. Cliente aceita → motorista recebe "Oferta aceita".
4. Motorista: chegou → iniciou → concluiu → cliente recebe os 3 push.
5. Cancelar (cada lado) → outro lado recebe "Corrida cancelada".
6. Tap no push → abre `/client/ride/:id` correto.
7. Negar permissão → app segue só com WS (sem crash).
8. Logout → aparelho para de receber push da conta antiga.
