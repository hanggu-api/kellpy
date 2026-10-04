# Politica de Privacidade do VeloDireto

Ultima atualizacao: 29/09/2026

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

A localizacao e solicitada somente com permissao do sistema. Durante uma corrida
ativa, o app captura a posicao do passageiro e do prestador aproximadamente a
cada 15 segundos enquanto a tela da corrida esta em primeiro plano. Cada um
compartilha sua posicao somente com a outra parte da mesma corrida. O app nao
solicita localizacao em segundo plano nesta versao.

Se a conexao cair, as amostras ficam em uma fila local limitada a 500 pontos por
corrida e participante. O app tenta sincroniza-las quando a conexao volta; pontos
com mais de 30 dias sao descartados. O mapa identifica quando a ultima posicao
recebida pelo servidor esta desatualizada.

## Compartilhamento e retencao

Dados podem ser compartilhados entre passageiro e prestador somente quando
necessario para a corrida. A trilha de posicoes da corrida e aceita dentro de
uma janela de 30 dias e os registros vencidos sao removidos durante a
sincronizacao. O ultimo snapshot operacional do prestador e substituido por
atualizacoes posteriores ou removido com o cadastro; somente posicoes recentes
sao usadas para despacho. O acesso aos registros e restrito.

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
