# Configuracao AWS para verificacao

O VeloDireto usa o Rekognition Face Liveness para a sessao facial e um bucket
S3 privado para documentos, fotos e videos de veiculos. O aplicativo nao
recebe credenciais AWS de longa duracao.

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

## Bucket criado

O bucket de homologacao foi criado na regiao `us-east-1`:

```text
velodireto-verification-139294832953-us-east-1
```

Ele foi configurado com bloqueio dos quatro acessos publicos, ownership
`BucketOwnerEnforced` e criptografia padrao AES-256. Documentos nunca devem ser
servidos por URL publica; o backend fornece somente URLs pre-assinadas de PUT
com validade curta.

## Permissoes minimas

A role do backend precisa de:

- `rekognition:CreateFaceLivenessSession`
- `rekognition:GetFaceLivenessSessionResults`
- `s3:PutObject` somente em `arn:aws:s3:::BUCKET/verification/*`
- `s3:GetObject` somente em `arn:aws:s3:::BUCKET/verification/*` (HeadObject de validação e URLs de leitura temporárias para administradores)
- `cognito-identity:GetOpenIdTokenForDeveloperIdentity`

O acesso de leitura e exclusao deve ficar restrito ao processo autorizado de
analise. Nao use `AmazonRekognitionFullAccess` ou `AmazonS3FullAccess` em
producao quando uma politica limitada for suficiente.

## Fluxo

1. O cliente consente e o backend cria uma sessao Face Liveness.
2. O componente oficial FaceLivenessDetector executa o desafio no aparelho.
3. O backend consulta o resultado e guarda somente status e confianca.
4. O prestador solicita URLs pre-assinadas para documento frente/verso, foto e
   video do veiculo.
5. O arquivo vai direto ao S3 privado e o prestador envia a submissao para
   analise administrativa.

Face Liveness confirma presenca fisica, mas nao prova sozinho que a pessoa do
video e a titular do documento. Comparacao de identidade, aprovacao dos
documentos e politica de retencao precisam de analise autorizada e revisao
LGPD.

## Estado atual

Backend, migration, telas de verificacao, upload pre-assinado, bucket de
homologacao, Identity Pool e endpoint STS estao preparados. A ponte mobile
permanece sem credenciais estaticas; a captura oficial ainda depende de
embutir e testar o componente FaceLivenessDetector oficial no Android e iOS.
