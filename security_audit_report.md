# 📊 Relatório de Análise de Segurança — App Velodireto/Keep

**Data:** 17/11/2026  
**Projeto:** Velodireto / Keep (App Flutter + Cloudflare Worker + D1)
**Versão do projeto:** `feature/store-owned-mercadopago-point`  

> Relatório histórico de 17/11/2026. As observações abaixo não foram
> revalidadas contra o Worker atual e não devem ser tratadas como achados
> confirmados sem nova revisão.

---

## 1. Visão Geral
## 2. Resumo Executivo

| Prioridade | Fase | Nº | Descrição | Impacto | Risco Atual |
|------------|------|----|-----------|---------|-------------|
| 🔴 **CRÍTICO** | Backend | S-01 | JWT Secret hardcoded em produção | Alta | **Expoente** |
| 🔴 **CRÍTICO** | Backend | S-02 | Login sem rate limiting | Alta | **Expoente** |
| 🟠 **ALTO** | Frontend | S-03 | JWT não expira antes de 7d (não refresh) | Média | Alto |
| 🟠 **ALTO** | Backend | S-04 | Validação FCM token ausente no servidor | Alta | Alto |
| 🟡 **MÉDIA** | Backend | S-05 | CORS `*` em dev | Média | Médio |
| 🟡 **MÉDIA** | Backend | S-06 | `change-password` sem executor de 2FA | Média | Médio |
| 🟡 **MÉDIA** | Frontend | S-07 | `auth_user` salvo em SharedPreferences | Baixa | Baixo |
| 🟡 **MÉDIA** | Backend | S-08 | Session ID não expira | Baixa | Baixo |
| 🟢 **MENOR** | Backend | S-09 | Mensagens de erro verbose | Baixa | Baixo |
| 🟢 **MENOR** | Backend | S-10 | Sem rota de "logout de todas as sessões" | Baixa | Baixa |

---



O relatório abaixo reuniu as falhas de segurança identificadas no fluxo de login/autenticação, configuração de segurança do backend, armazenamento de dados e boas práticas de implementação. O objetivo é priorizar e disponibilizar correções rápidas e sustentáveis.
## 3. Detalhamento das Falhas

### S-01 — JWT Secret hardcoded (CRÍTICO)

**Arquivo:** `/home/irismar/uber/backend/src/lib/config.ts`  
**Linha:** `jwtSecret: jwtSecret || "uber_dev_secret_change_me"`

A variável de ambiente `JWT_SECRET` não é obrigatória. Se não estiver definida (ou no `.env`), o app usa uma string fixa e pública: `"uber_dev_secret_change_me"`.
### S-02 — Login sem rate limiting (CRÍTICO)

**Arquivo:** `/home/irismar/uber/backend/src/routes/auth.ts`  
**Linha:** `router.post('/login', ...)`

O endpoint `POST /auth/login` não possui rate limiting. Qualquer atacante pode enviar milhares de tentativas de login por minuto, tornando o brute force viável.

**Risco:** Ataques de força bruta, enumeration de usuários, fraudes de login.

**Correção:** aplicar limitação de tentativas no Worker ou na camada de edge,
com resposta `429` e chaves que não exponham credenciais.
### S-03 — Token JWT expira em 7 dias (ALTO)

**Arquivo:** `/home/irismar/uber/backend/src/lib/auth.ts`  
**Linha:** `expiresIn: '7d'`

O token JWT expira em 7 dias sem mecanismo de refresh automático. Após a expiração, o app precisa de reverificação completa.

**Risco:** A crash de sessão e fricção do usuário. O app não implementa refresh token automaticamente.

### S-04 — Validação FCM token no servidor (ALTO)

**Arquivo:** `/home/irismar/uber/app_flutter/lib/services/auth_service.dart`  
**Linha:** `updateFcmToken` — `await _request('PATCH', '/users/me', {'fcmToken': value})`

O backend aceitava o token FCM sem validação. Não havia verificação de formato,
tamanho ou expiração do token no banco de dados.

**Risco:** Fakes tokens, spam de notificações, uso indevido de FCM.

### S-05 — CORS wildcard em dev (MÉDIA)

**Arquivo:** `/home/irismar/uber/backend/src/lib/config.ts`  
**Linha:** `corsOrigins: isProduction ? configuredOrigins : "*"`

O CORS é `*` (qualquer origem) no ambiente de desenvolvimento.

**Risco:** Em dev, qualquer site pode fazer requisições originadas, exfiltrando dados do usuário.
### S-06 — `change-password` sem requisito de 2FA (MÉDIA)

**Arquivo:** `/home/irismar/uber/backend/src/routes/auth.ts`  
**Linha:** `router.post('/change-password', ...)`

A rota de troca de senha valida a senha atual (`comparePassword`), mas não verifica confirmação de 2FA/método de autenticação adicional.

**Risco:** Se o token JWT for vazar, o atacante pode mudar a senha e imprimir o token (reiniciando a sessão).
### S-07 — `auth_user` salvo em SharedPreferences (MÉDIA)

**Arquivo:** `/home/irismar/uber/app_flutter/lib/services/auth_service.dart`

O `auth_user` (JSON com nome, e-mail, telefone, role, active) é salvo em `SharedPreferences`, que no Android é armazenado no disco com acesso de root (root) e backup automático.

**Risco:** Dados não sensíveis, mas o `role` e o `id` ficam expostos em backups ilégitos.

### S-08 — Session IDs não expiram (MÉDIA)

**Arquivo:** `/home/irismar/uber/backend/src/routes/auth.ts`  
**Linha:** `expiresAt: new Date(now.getTime() + 7 * 24 * 60 * 60 * 1000)`

As sessions de dispositivo expiram em 7 dias. Se o usuário não usar o app por mais de 7 dias, será obrigado a re-logar.

### S-09 — Mensagens de erro verbose (MENOR)

**Arquivo:** `/home/irismar/uber/backend/src/routes/auth.ts`  
**Linha:** `res.status(401).json({ error: 'Credenciais invalidas' })`

Os erros retornados podem revelar informações sobre a existência de contas.

**Risco:** Enumeration de usuários.
### S-10 — Sem rota de logout global (MENOR)

**Arquivo:** `/home/irismar/uber/backend/src/routes/auth.ts`

Não há rota `POST /auth/logout` para invalidar todas as sessões de um usuário.

**Risco:** Se o token for vazar, o usuário não consegue invalidar todas as outras sessões.

## 4. Recomendações de Segurança

### A. Imediatas (0-7 dias)
1. Rodar `openssl rand -hex 32 > .env` e definir `JWT_SECRET`.  
2. Adicionar rate limiting no endpoint `/auth/login`.  
3. Remover ou restringir `auth_user` de SharedPreferences.  
4. Restringir CORS em dev.

### B. Curtos prazos (1-4 semanas)
1. Implementar refresh token.  
## 5. Verificação de Compromisso

Para validar que as correções foram aplicadas:

1. `JWT_SECRET` está no `.env` e não é o valor padrão:  
   `grep -n "uber_dev_secret" /home/irismar/uber/backend/src/lib/config.ts` → deve não retornar.

2. Rate limiting presente:  
## 6. Documentação Relevante

- `backend/src/lib/auth.ts` — Autenticação e JWT  
- `backend/src/routes/auth.ts` — Rotas de auth  
- `app_flutter/lib/services/auth_service.dart` — Auth do Flutter  
- `app_flutter/lib/services/auth_token_store.dart` — Armazenamento seguro  
- `app_flutter/lib/constants/api_config.dart` — Configuração de API  

---

**Gerado por:** IA Assistant / Upstage AI  
**Revisado por:** Equipe de Segurança da Velodireto/Keep  
**Data:** 17/11/2026  

   `grep -n "rateLimit" /home/irismar/uber/backend/src/routes/auth.ts` → deve encontrar `loginLimiter`.

3. FCM validado:  
   `grep -n "updateFcmToken" /home/irismar/uber/app_flutter/lib/services/auth_service.dart` → deve validar token no servidor.

---

2. Validar FCM token no servidor.  
3. Adicionar rota `logout-all`.  
4. Revisar políticas de sessão.

### C. Técnicas e Recomendadas
1. Usar HTTP-only, Secure, SameSite cookies para tokens.  
2. Adicionar 2FA/MFA para roles de alto valor (ADMIN, PROVIDER).  
3. Monitoramento de tentativas de login falham.  
4. Verificar rota `/auth/sessions` com OAuth2 RFC 6749 padrão.  
5. Adicionar `Authorization` header headers for all POST/PUT requests.  
6. Configurar compliance com LGPD (LGPD).  

---

**Correção:**
- Adicionar `POST /auth/logout-all` que invalida todas as sessions do usuário.
- Chame isso no `logout()` do Flutter com `revokeAllSessions`.

---


**Correção:**
- Retornar mensagem genérica: `"Credenciais invalidas ou conta inativa"`.
- Registrar logs detalhados no backend para auditoria.

---

**Risco:** Fricção para usuários que ficam offline por mais de 7 dias.

**Correção:**
- Aumentar para 30d ou 90d.
- Adicionar rota `POST /auth/logout-all` que invalida todas as outras sessions.

---

**Correção:**
- Remover o `auth_user` de SharedPreferences.
- Salvar apenas o `id` do usuário e buscar os dados sempre via API.

---


**Correção:**
- Exigir que o token JWT tenha `authLevel: 'USER'`, não usar tokens com `AUTH_LEVEL.SYSTEM`.
- Em produção, revalidar a senha atual junto com o novo token.

---


**Correção:**
- Em dev, restringir a origem exata do Flutter Web dev server (`http://localhost:5173`).
- Em produção, usar lista fixa de origens permitidas via `CORS_ORIGIN`.

---

**Correção:**
```ts
// No backend, antes de salvar:
// 1. Validar formato (150-200 chars, sem espaços)
// 2. Verificar expiração (se o envio falhar, invalidar)
// 3. Limitar para 1 token por usuário
```
Exemplo no `validation.ts`:
```ts
fcmToken: z.string().min(10).max(500).regex(/^\S+$/).nullable().optional(),
```

---

**Correção:**
- Implementar refresh token (httpOnly cookie ou SecureAuthTokenStore).
- Diminuir `expiresIn` para `15m` ou `1h` com refresh token em 7d.
- Implementar `POST /auth/refresh` que renova token sem login novamente.

---

  windowMs: 15 * 60 * 1000,
  max: 10,
  message: { error: 'Muitas tentativas. Tente mais tarde.' },
  standardHeaders: true,
  legacyHeaders: false,
});

router.post('/login', loginLimiter, asyncHandler(async (req, res) => {
  // restante do código
}));
```

---


**Risco:** Qualquer um que saiba o valor do secret pode falsificar tokens JWT válidos, escalando mimetizando qualquer usuário.

**Correção:**
```ts
if (!jwtSecret) {
  throw new Error("JWT_SECRET não configurado");
}
jwtSecret: jwtSecret,
```
O `.env.example` deve listar `JWT_SECRET=<random>` com `openssl rand -hex 32`.

---


---

