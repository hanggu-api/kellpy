# AWS Face Liveness

O Kelpy usa o Rekognition Face Liveness para a sessão facial. Documentos,
fotos e vídeos de veículos são armazenados em um bucket privado do Cloudflare
R2; veja [CLOUDFLARE_R2_VERIFICATION_SETUP.md](./CLOUDFLARE_R2_VERIFICATION_SETUP.md).
O aplicativo não recebe credenciais AWS de longa duração.

## Credenciais do Worker

```bash
aws sso login --profile uber-irismar
AWS_PROFILE=uber-irismar aws sts get-caller-identity
```

O Worker chama Rekognition e Cognito usando credenciais de runtime armazenadas
como segredos Cloudflare: `AWS_ACCESS_KEY_ID`, `AWS_SECRET_ACCESS_KEY`,
`AWS_SESSION_TOKEN` quando aplicável, `AWS_REGION`,
`COGNITO_IDENTITY_POOL_ID` e `COGNITO_DEVELOPER_PROVIDER_NAME`. Configure cada
segredo com Wrangler por ambiente. Nunca coloque credenciais no Flutter, Git ou
no frontend.

## Identity Pool e credenciais temporarias

O Worker troca o usuário autenticado por credenciais STS de curta duração em
`GET /api/v1/verification/client/liveness/credentials`. O endpoint exige JWT
com papel `CLIENT`, não persiste as credenciais e nunca as escreve no log.
O app deve mante-las apenas em memoria durante a sessao nativa de liveness.

## Permissões mínimas

A role do backend precisa de:

- `rekognition:CreateFaceLivenessSession`
- `rekognition:GetFaceLivenessSessionResults`
- `cognito-identity:GetOpenIdTokenForDeveloperIdentity`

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
