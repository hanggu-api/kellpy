# Análise Completa: VeloDireto vs Uber — Mapa de Completude (Linha por Linha)

**Data:** 10/09/2026
**Versão analisada:** VeloDireto v1.0.0 — commit atual
**Referência:** Uber (funcionalidades básicas do app Uber para passageiros e motoristas)

---

## RESUMO EXECUTIVO

| Dimensão | Status | Nota |
|---|---|---|
| Estrutura do projeto | ✅ Completo | Monorepo backend + Flutter + frontend React |
| Fluxo passageiro (MVP) | ✅ Completo | Cadastro, login, destino, tarifa, mapa, despacho, aceite, acompanhamento, avaliação |
| Fluxo motorista (MVP) | ✅ Completo | Registro, disponibilidade, localização, aceite, rota, finalização |
| Backend (REST + WebSocket + segurança) | ✅ Completo | 11 migrates, rate limit, auditoria, idempotência, WS |
| Mapas (custo zero) | ✅ Completo | OpenStreetMap + OSRM, sem chave Google |
| Segurança de contas | ⚠️ Parcial | JWT + rate limit + exclusão existe, mas sem MFA e recuperação formal |
| Pagamento | ❌ Incompleto | Apenas dinheiro (CASH). Sem gateway, sem PIX, sem cartão, sem split |
| Verificação facial (Liveness) | ❌ Incompleto | Backend preparado (Cognito/Rekognition), mas **app não integra** Face Liveness nativo |
| Onboarding motorista completo | ❌ Incompleto | Telas existem, mas aprovação administrativa é manual e sem fluxo definitivo |
| Push notifications | ❌ Incompleto | Sem FCM (Android) e sem APNs (iOS) |
| GPS em 2º plano (motorista) | ❌ Incompleto | Só localização em primeiro plano (WhenInUse). Sem foreground service |
| Geolocalização precisa contínua | ⚠️ Parcial | Geolocator funciona, mas sem serviço contínuo em background |
| Página inicial / marketing web | ❌ Incompleto | Web é placeholder React
... [15096 more chars]