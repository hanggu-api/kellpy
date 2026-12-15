# Guia de Submissão às Lojas — Kelpy v1.1.0

> Status do código: pacote Android `com.flowai.app`, versão `1.1.0+4`, exclusão
> de conta no app + `DELETE /auth/me`, Privacy Manifest iOS,
> política alinhada ao OSM e ícone/splash Kelpy.
> Este guia cobre o que é feito nos consoles (fora do código) para enviar sem erro.

## 1. Ativos prontos neste repositório

| Ativo | Local |
|---|---|
| Ícone fonte 1024px | `app_flutter/assets/icon/icone2/icon-1024.webp` |
| Ícones Android (mipmap) | `app_flutter/android/app/src/main/res/mipmap-*/ic_launcher.png` |
| Splash Android | `app_flutter/android/app/src/main/res/mipmap-*/launch_image.png` + `drawable*/launch_background.xml` |
| Ícones iOS | `app_flutter/ios/Runner/Assets.xcassets/AppIcon.appiconset/` |
| Splash iOS | `app_flutter/ios/Runner/Assets.xcassets/LaunchImage.imageset/` |
| Privacy Manifest | `app_flutter/ios/Runner/PrivacyInfo.xcprivacy` (também registrada no `project.pbxproj`) |
| Política de privacidade (texto-base) | `docs/PRIVACY_POLICY.md` |
| Android applicationId | `com.flowai.app` (`app_flutter/android/app/build.gradle.kts`) |
| Versão Android | `1.1.0+4` (`app_flutter/pubspec.yaml`) |

Sobre o iOS: `Info.plist` usa **apenas** localização "quando em uso" + câmera +
fotos, com textos claros; `ITSAppUsesNonExemptEncryption=false`; sem chave de
mapas, sem "Always", sem push nesta versão.

## 2. Pré-requisitos (contas e domínios)

1. **Google Play Console** — conta ativa (taxa única US$ 25). Criar uma nova
   listagem para **Kelpy** com o package `com.flowai.app`.
2. **iOS** — publicação adiada, conforme solicitado; bundle ID será tratado
   numa etapa própria.
3. **URL pública HTTPS** da política de privacidade e dos termos de uso
   (ex.: `https://velodireto.com.br/privacidade`). O texto-base está em
   `docs/PRIVACY_POLICY.md` — precisa de revisão legal antes de publicar.
4. **E-mail de suporte/privacidade** operacional
   (ex.: `privacidade@velodireto.com.br`).
5. **API de produção HTTPS + WSS**: todos os builds usam
   `https://uber-backend.carrobomebarato.workers.dev/api/v1` e
   `wss://uber-backend.carrobomebarato.workers.dev/ws`.
6. **Contas demo para os revisores** (obrigatório Apple): 1 passageiro + 1
   motorista, com credenciais e roteiro passo a passo. O app tem exclusão de
   conta acessível ao usuário (item obrigatório Apple 5.1.1 v).

## 3. Builds de loja (comandos)

Todos os builds do app, inclusive debug, usam a API de produção Cloudflare.
Não há seleção de staging nem substituição da URL via `--dart-define`.
O helper Web também gera somente o build de produção:

```bash
# Web de produção
./tools/build_flutter_web.sh

```

```bash
# Android — AAB de release assinado (usa android/key.properties, NÃO versionado)
# Usa a API de produção, igual aos builds debug.
cd app_flutter
flutter build appbundle --release

# Android — APK debug para teste no mesmo ambiente de produção
flutter build apk --debug

# iOS — requer macOS + Xcode (não é possível nesta máquina Linux)
cd app_flutter
flutter build ipa --release
```

A assinatura Android usa `android/key.properties` (modelo em
`android/key.properties.example`). **Nunca** versionar o keystore nem o
`key.properties` real. No Play Console, ativar a **assinatura de app pelo
Google Play** e guardar a chave de upload.

## 4. Google Play — checklist de envio

1. Enviar o AAB primeiro em **Teste interno / Teste fechado** (não direto em produção).
2. **Ficha da loja**: nome, descrição curta, descrição completa, categoria,
   e-mail/telefone/site de contato, ícone 512px, imagem de destaque 1024x500,
   **mínimo 2 screenshots por formato** (telefone 16:9 ou 9:16, tablet 7" e 10" se declarar suporte).
3. **Classificação de conteúdo** (questionário) + **público-alvo/faixa etária**.
4. **Segurança dos dados (Data safety)** — declarar, igual à política:
   - Coletados: nome, e-mail, telefone, localização precisa, fotos/vídeos (docs/veículo), dados da corrida.
   - Finalidade: funcionalidade do app. Sem venda de dados, sem rastreamento publicitário.
   - Localização: coleta somente em primeiro plano, com permissão do sistema.
5. **Permissões sensíveis**: justificar localização (`ACCESS_FINE_LOCATION`) —
   "definir origem/destino, exibir mapa e acompanhar a viagem em primeiro plano".
   Não declarar `BACKGROUND_LOCATION` nesta versão.
6. **Nível de API-alvo**: usar o `targetSdk` do Flutter estável atual (o CI valida o build).
7. **Política de privacidade**: colar a URL HTTPS pública.
8. Promover para produção somente após teste fechado validado em aparelho físico.

## 5. App Store — checklist de envio

1. Subir o `.ipa` via Xcode/Transporter (macOS) para o App Store Connect.
2. **App Privacy (rótulos)**: declarar Nome, E-mail, Telefone, Localização precisa,
   Fotos/Vídeos — vinculados à identidade, **sem rastreamento**, finalidade
   "Funcionalidade do app". Deve bater com o `PrivacyInfo.xcprivacy` do app.
3. **Informações do App Review**: login demo (usuário+senha), instruções passo a
   passo do fluxo passageiro e motorista, e observação de que a cidade-piloto é
   Imperatriz/MA.
4. **Export compliance**: o app usa apenas HTTPS padrão → responder "Não" para
   criptografia não-isenta (coerente com `ITSAppUsesNonExemptEncryption=false`).
5. **Screenshots obrigatórios**: iPhone 6,7" + 6,5" (+ 5,5" se exigido pelo Connect) e
   iPad 13" se o app for universal; ícone 1024px sem transparência.
6. **Categoria**: Viagens/Travel ou Navegação; faixa etária 4+ (sem conteúdo sensível).
7. Enviar para **App Review** e acompanhar mensagens no Resolution Center —
   recusas comuns (conta demo inválida, permissão sem justificativa, metadados)
   já estão cobertas pelos itens acima.

## 6. O que ficou para a v1.1+ (decisão consciente)

- Push (FCM/APNs), pagamento real, GPS em segundo plano, Face Liveness nativo
  no app e onboarding completo do motorista com aprovação.
- Nenhum desses itens é declarado nos metadados desta versão — não mencionar
  recursos futuros na ficha da loja.
