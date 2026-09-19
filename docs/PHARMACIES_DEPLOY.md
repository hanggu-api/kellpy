# Farmácias — implantação online em 17/09/2026

## Ambiente confirmado

- API: https://flowi.101service.com.br/api/v1
- VPS: 104.251.211.12
- Banco exclusivo do app: `uber_irismar`, PostgreSQL no container `supabase-db`.
- Aplicação: `/opt/uber-irismar-backend` na VPS.

## Implantação

Migration `20260917150000_add_pharmacies` aplicada pelo Prisma: cria somente
`Pharmacy`, `Medicine`, `PharmacyStock`, índices e relacionamentos. RLS habilitado
sem políticas públicas; acesso pelo backend autenticado usando o proprietário das tabelas.

Importados 9 cadastros (8 em Imperatriz/MA, 1 na região de Sítio Novo do Tocantins/TO)
e 8 produtos genéricos de catálogo. Nenhum preço ou estoque fictício importado.
Campos de contato/imagens ausentes continuam sem preenchimento; o cadastro não
comprova horário de funcionamento nem disponibilidade de medicamentos.

O seed não gera estoque em produção. Em desenvolvimento, ofertas fictícias
exigem a opção explícita `--demo`. Não usar essa opção para dados reais.

A consulta `/pharmacies/medicines/:id/nearby` retorna o diretório por distância
em linha reta, incluindo estabelecimentos sem estoque integrado com
`availability: "unconfirmed"` e `price: null`. Isso não significa que vendem o
produto selecionado. A distância também consta dentro do objeto `pharmacy`
para compatibilidade com o aplicativo Flutter.

Somente o container API foi recriado; não houve alteração de configurações de
rede, credenciais ou atualização dos demais serviços.

## Validação

- Backend: 32 testes passaram; typecheck e build passaram.
- Flutter: análise do serviço de farmácias sem problemas.
- HTTPS público: health 200/db ok; login de cliente teste 200.
- Listagem: 9 farmácias ordenadas por distância.
- Busca/click em dipirona: 9 resultados, preços nulos e disponibilidade não confirmada.
- Sem autenticação: 401; coordenadas inválidas: 400.
- Testes HTTPS executados com curl: o cliente urllib Python recebeu 403/1010
  do Cloudflare; nenhuma regra de proteção foi alterada.

## Backup / reversão

Na VPS, `/opt/backups/uber-pharmacies-20260917/` contém `database.dump`,
`database-contents.txt`, `backend-source.tar.gz` e logs da construção.
O dump foi validado com `pg_restore --list` (não foi feito teste de restauração).
Imagem anterior: `uber-irismar-backend-api:before-pharmacies-20260917`.
Em reversão do backend, reutilizar a imagem anterior; as três tabelas aditivas
podem permanecer, evitando perda de dados. Não restaurar o banco inteiro sobre
produção sem avaliar as gravações posteriores ao backup.

## Aplicativo

O código Flutter já usa essa API online por padrão. A mensagem de preço foi
ajustada para "Preço e disponibilidade a consultar". Não foi gerado nem instalado
novo APK nesta implantação; instalações antigas precisam da versão com a tela
Farmácias. Não foi feita validação visual no emulador nesta rodada.
