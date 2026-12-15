# Encontrar carro

## Objetivo

Transformar a tela atual em um localizador direcional para o passageiro encontrar o motorista quando ele estaciona perto, mas fora do campo de visão. A tela deve mostrar a posição real dos dois e orientar o passageiro a virar o celular até apontar para o carro.

## Histórico

- A tela anterior mostrava uma rota a pé e deixava uma área vazia; isso não explicava claramente como localizar um carro que não está visível.
- Uma versão intermediária reduziu o mapa a 60% da tela, aplicou inclinação visual de 52° ao mapa raster e desenhou uma linha em “L” quando o aparelho não estava alinhado.
- Essa inclinação era uma transformação visual do Flutter, não um mapa com edifícios 3D reais.
- O radar já utiliza GPS do passageiro, posição do motorista recebida em tempo real e bússola para calcular o alinhamento.

## Etapa 1: mapa 3D

- Implementada com Mapbox Standard nativo em Android e iOS, objetos 3D habilitados, mapa em tela inteira e zoom adaptativo até o nível 20.
- O fallback Web permanece raster, limitado ao zoom 19, pois `mapbox_maps_flutter` não oferece suporte Web.
- O usuário confirmou que o mapa 3D apareceu ao executar a tela.

## Roteiro

1. **Mapa 3D e enquadramento** — concluído; Mapbox Standard nativo em Android/iOS e fallback raster Web.
2. **Orientação pelo celular** — a linha muda de cor conforme o aparelho se alinha; dentro do semicírculo há uma seta verde fixa na direção correta e uma seta azul móvel, ampliada em 50%, para indicar o giro. As duas ficam dentro do contorno do arco, não junto ao texto. Não é uma bússola nem fica no painel inferior. Falta validar a resposta em aparelho real.
3. **Aproximação** — destacar o carro com mira e identificação quando o passageiro estiver perto, sem afirmar que o carro está visível fisicamente.
4. **Resiliência e acabamento** — validar precisão GPS, permissões, perda de conexão, carregamento do mapa, acessibilidade e desempenho em Android e iOS.

## Registro de execução

- 2026-12-10: criado o mapa Mapbox Standard 3D nativo, o fallback raster Web e o enquadramento de tela inteira.
- 2026-12-11: ligada a cor dinâmica da orientação à linha nativa e Web; a próxima validação visual deve ser feita no aparelho com `flutter run`.
- 2026-12-11: aproximado o enquadramento nativo para zoom 20 sem tirar passageiro e motorista da área útil.
- 2026-12-11: adicionado ao mapa o indicador graduado de alinhamento, com marca verde do carro, marcador azul móvel do celular e instrução de giro; sem aparência de bússola ou card.
- 2026-12-11: ampliado o semicírculo para quase toda a largura da tela, mantendo sua base alinhada ao marcador azul do passageiro.
- 2026-12-11: reposicionado o indicador sobre o painel inferior; o semicírculo termina junto ao topo do painel e as instruções ficaram dentro do cartão, em preto.
- 2026-12-11: dobrado o tamanho dos marcadores de pedestre e veículo nos mapas nativo e Web, ampliando também seus contornos para preservar o espaço interno.
- 2026-12-11: removido o valor em graus da instrução, aumentado o texto e adicionadas setas verdes para o lado do giro e azul rotativa para apontar o rumo.
- 2026-12-11: movida a seta azul da instrução para o marcador do semicírculo, ampliada em 50%, e transformada a marca verde em seta apontando para a direção correta.
- 2026-12-11: reposicionadas as setas azul e verde para ficarem inteiramente dentro do contorno do arco.
- 2026-12-11: substituídos os pontos por ícones de seta de navegação, azul móvel e verde fixa, com direção legível no semicírculo.
- 2026-12-11: compactados os dados de distância, tempo e precisão no painel inferior; a redução da altura move o semicírculo mais para baixo, mantendo-o junto ao cartão.
- 2026-12-11: colocada a linha de orientação abaixo dos marcadores no Mapbox para que apareça conectada às bordas, sem atravessar os ícones.
- 2026-12-11: reduzida em 50% a altura do arco, mantendo a largura e o alinhamento das setas com a curva.
- 2026-12-11: simplificado o topo do radar da corrida para Voltar à esquerda e o código de embarque à direita quando o motorista chega; o cabeçalho de entregas permanece igual.
- 2026-12-11: serializadas as operações de criação/exclusão/atualização das linhas Mapbox para evitar atualizar uma anotação após ela ser removida.
