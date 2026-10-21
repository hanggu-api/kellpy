# AWS Face Liveness

O VeloDireto usa o Rekognition Face Liveness para a sessão facial. Documentos,
fotos e vídeos de veículos são armazenados em um bucket privado do Cloudflare
R2; veja [CLOUDFLARE_R2_VERIFICATION_SETUP.md](./CLOUDFLARE_R2_VERIFICATION_SETUP.md).
O aplicativo não recebe credenciais AWS de longa duração.

## Configuracao local

```bash
aws sso login --profile uber-irismar
AWS_PROFILE=uber-irismar aws sts get-caller-identity
```

O backend usa a cadeia padrao do SDK. Em producao, use uma IAM Role da VPS ou
credenciais temporarias. Nao coloque chaves estaticas no Flutter, Git ou
arquivo do frontend.

## Identity Pool e credenciais temporarias

O pool autenticado usado pelo aplicativo e:

```text
IdentityPoolId=us-east-1:d46bd302-90a0-4f65-8d55-76c4c639c593
DeveloperProviderName=velodireto.local
AllowUnauthenticatedIdentities=false
```

O backend troca o usuario autenticado por credenciais STS de curta duracao em
`GET /api/v1/verification/client/liveness/credentials`. O endpoint exige JWT
com papel `CLIENT`, nao persiste as credenciais e nunca as escreve no log.
O app deve mante-las apenas em memoria durante a sessao nativa de liveness.

Para a VPS externa `api_free.101service.com.br`, nao use o perfil SSO nem
chaves AWS permanentes. A alternativa de producao e configurar IAM Roles
Anywhere ou um workload AWS intermediario com identidade de maquina.

## Permissões mínimas

A role do backend precisa de:

- `rekognition:CreateFaceLivenessSession`
- `rekognition:GetFaceLivenessSessionResults`
- `cognito-identity:GetOpenIdTokenForDeveloperIdentity`

Documentos legados no S3, se existirem, continuam exigindo `s3:GetObject`
somente durante a migração. Novos uploads não usam S3.

## Fluxo

1. O cliente consente e o backend cria uma sessao Face Liveness.
2. O componente oficial FaceLivenessDetector executa o desafio no aparelho.
3. O backend consulta o resultado e guarda somente status e confianca.
4. O prestador envia os documentos e arquivos do veículo ao R2 privado usando
   uma URL pré-assinada pelo backend.
5. O backend valida os arquivos e o prestador envia a submissão para análise
   administrativa.

Face Liveness confirma presenca fisica, mas nao prova sozinho que a pessoa do
video e a titular do documento. Comparacao de identidade, aprovacao dos
documentos e politica de retencao precisam de analise autorizada e revisao
LGPD.

## Estado atual

Backend, telas de verificação, upload pré-assinado ao R2, Identity Pool e
endpoint STS estão preparados. A ponte mobile
permanece sem credenciais estaticas; a captura oficial ainda depende de
embutir e testar o componente FaceLivenessDetector oficial no Android e iOS.
