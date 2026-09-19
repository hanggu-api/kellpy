# Imagens das farmácias — 17/09/2026

## Logotipos confirmados e cadastrados online

Os cabeçalhos dos sites oficiais forneceram estas imagens de marca (não fotos
das filiais). As duas URLs retornaram HTTP 200 com conteúdo SVG na VPS.

| Cadastro | Fonte | Imagem |
| --- | --- | --- |
| Drogaria Pague Menos — Centro (Rua Alagoas) | https://www.paguemenos.com.br | https://paguemenos.vtexassets.com/assets/vtex.file-manager-graphql/images/84b4424f-4ef4-4416-b7e2-b99e0bb85b36___68269e20361759a8824dbee847873a53.svg |
| Drogaria Extra Farma — Beira-Rio (Rua Paraíba) | https://www.extrafarma.com.br | https://extrafarmav2.vtexassets.com/arquivos/logo-extrafarma.svg |

Atualizados somente os campos `logoUrl` desses dois registros no banco
`uber_irismar`, em transação. Antes da alteração, ambos eram nulos.
A leitura posterior confirmou os valores. Log local: `/tmp/pharmacy-logos-update.log`.
O seed preserva imagens existentes quando não há uma nova imagem confirmada.

## Pendências de pesquisa

Não foram confirmadas imagens correspondentes aos cadastros de Drogaria Big Bem,
Drogaria Alves, Drogaria Juline, Farmácia Centro, Farmácia Ceará,
Farmácia Nova Imperatriz e Farmácia do Trabalhador de Sítio Novo.
A página de Juline no Locais do Brasil apareceu na pesquisa, mas bloqueou
a consulta HTTP com 403. A busca específica de imagens retornou limite 429.
Não foram atribuídas marcas de empresas homônimas nem fotos genéricas a elas.
Nenhuma foto de fachada foi cadastrada nesta atualização.

## Aplicativo

A tela aceita logos SVG e raster e exibe `imageUrl` como foto quando cadastrado.
Falhas de imagem mantêm o ícone ou omitem a foto. O suporte a SVG requer uma
nova compilação do app; nenhum APK foi instalado nesta atualização.
