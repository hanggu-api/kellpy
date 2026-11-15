# Cloudflare R2 para documentos de verificação

Documentos de identidade, fotos e vídeos dos veículos são enviados diretamente
para um bucket privado do Cloudflare R2. O R2 cifra todos os objetos e seus
metadados em repouso com AES-256 e protege o tráfego com TLS. Essa criptografia
gerenciada é automática; o aplicativo não mantém uma chave própria para esses
arquivos.

## Criar o bucket e a credencial

1. No painel Cloudflare, abra **R2 Object Storage** e crie um bucket de
   produção separado do bucket de staging, por exemplo
   `velodireto-verification-prod`.
2. Mantenha o acesso público desativado. Não conecte um domínio público ao
   bucket nem habilite acesso anônimo.
3. Crie um R2 API token limitado a esse bucket, com permissão de leitura e
   gravação de objetos. Não use uma chave global da conta.
4. Copie o Account ID e as credenciais S3 do token para o arquivo privado
   `/opt/flowai-backend/deploy/vps/.env`:

   ```dotenv
   CLOUDFLARE_R2_ACCOUNT_ID=<account-id>
   CLOUDFLARE_R2_BUCKET=velodireto-verification-prod
   CLOUDFLARE_R2_ACCESS_KEY_ID=<access-key-id>
   CLOUDFLARE_R2_SECRET_ACCESS_KEY=<secret-access-key>
   ```

   Nunca coloque esses valores no app, no repositório ou em mensagens de chat.

## CORS para o app web

Se documentos forem enviados pelo Flutter Web, configure CORS no bucket para
permitir somente a origem pública do app. Para configurar com Wrangler, use o
formato `rules` esperado pela API:

```json
{
  "rules": [
    {
      "allowed": {
        "origins": ["https://velodireto-passageiro.pages.dev"],
        "methods": ["GET", "HEAD", "PUT"],
        "headers": ["content-type"]
      },
      "exposeHeaders": ["ETag"],
      "maxAgeSeconds": 3600
    }
  ]
}
```

Salve o JSON em `cors.json` e aplique/verifique com:

```bash
wrangler r2 bucket cors set velodireto-verification-prod --file cors.json
wrangler r2 bucket cors list velodireto-verification-prod
```

O app Android envia os mesmos arquivos por HTTPS e não precisa de CORS.

## Fluxo e proteção

- O backend cria URLs pré-assinadas de `PUT` com validade de 10 minutos.
- A chave do objeto inclui o usuário e um identificador aleatório; ela nunca é
  devolvida como referência pública de download.
- A análise administrativa usa URLs pré-assinadas de `GET` válidas por 60
  segundos.
- Os originais permanecem privados no R2. Uma cópia da identidade só é enviada
  à Stripe se ela exigir e o motorista tiver dado consentimento.
- Arquivos antigos com chaves sem o prefixo `r2/` continuam sendo lidos do S3
  legado enquanto esse armazenamento estiver configurado; os novos uploads vão
  exclusivamente para o R2.
- O Face Liveness permanece no AWS Rekognition; as credenciais AWS não são
  usadas para armazenar os documentos novos.

Depois de preencher o `.env` da VPS, recrie a API para carregar as variáveis:

```bash
cd /opt/flowai-backend
docker compose --project-name flowai-backend -f deploy/vps/docker-compose.yml up -d --force-recreate api
```

Não registre nem compartilhe o conteúdo do `.env` ao validar a configuração.

Referências oficiais:

- [R2 Data Security](https://developers.cloudflare.com/r2/reference/data-security/)
- [R2 Presigned URLs](https://developers.cloudflare.com/r2/api/s3/presigned-urls/)
- [R2 API Tokens](https://developers.cloudflare.com/r2/api/tokens/)
