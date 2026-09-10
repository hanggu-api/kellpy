# Politica de Privacidade do VeloDireto

Ultima atualizacao: 07/09/2026

O VeloDireto e uma plataforma de mobilidade em validacao local. Esta politica
explica, de forma resumida, quais dados sao usados para operar o aplicativo.

## Dados utilizados

- Nome, telefone e e-mail para criar e proteger a conta.
- Localizacao do aparelho quando o usuario autoriza, para definir a origem,
  mostrar o mapa e calcular rota e distancia.
- Endereco de origem e destino informados pelo passageiro para solicitar a
  corrida.
- Dados da corrida, veiculo, motorista, tarifa, pagamento, avaliacao e suporte
  para executar e auditar o servico.
- Registros tecnicos de seguranca, como data, identificador da requisicao e
  eventos de autenticacao, para prevenir abuso e investigar incidentes.

## Como usamos os dados

Usamos os dados para autenticar usuarios, conectar passageiro e prestador,
calcular estimativas, exibir rotas, acompanhar a corrida, processar o modo de
pagamento escolhido e atender solicitacoes de suporte. Nao vendemos dados
pessoais.

O mapa e renderizado com dados do OpenStreetMap e a busca de enderecos, a
geocodificacao e as rotas passam pelo nosso servidor (provedor padrao OSM/OSRM,
custo zero). Os dados enviados sao limitados ao necessario para a funcao
solicitada. O provedor Google Maps pode ser ativado como opt-in no servidor;
nesta versao o padrao e OSM/OSRM, sem chave de mapas no aplicativo.

## Localizacao

A localizacao e solicitada somente com permissao do sistema. Na versao atual,
o uso e em primeiro plano durante a abertura do mapa e a corrida. O app nao
solicita localizacao em segundo plano nesta versao.

## Compartilhamento e retencao

Dados podem ser compartilhados entre passageiro e prestador somente quando
necessario para a corrida. Mantemos registros pelo periodo necessario para
seguranca, atendimento, obrigacoes legais e conciliacao, com acesso restrito.

## Seguranca

Usamos autenticacao, controle de papeis, revogacao de sessao, limitacao de
requisicoes, auditoria e conexao HTTPS no ambiente publicado. Nenhum segredo
de servidor deve ser colocado no aplicativo ou no repositorio.

## Direitos e contato

O usuario pode solicitar acesso, correcao ou exclusao de seus dados, observadas
as obrigacoes legais e os registros necessarios para seguranca. O canal de
contato do controlador deve ser preenchido antes da publicacao na loja:

**E-mail de privacidade:** privacidade@velodireto.com.br

Esta politica deve ser publicada em uma URL HTTPS publica e revisada pelo
responsavel legal antes do envio para a loja.
