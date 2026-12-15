# Busca universal inline na Home

## Objetivo

Separar a busca universal da busca de destino da corrida, mantendo mapa, rota `/client/home` e rodapé durante a pesquisa.

## Tarefas

- [x] Criar estado exclusivo da busca universal na Home e preservar `_destinationSearchOpen` para “Pedir carro”.
- [x] Adaptar a descoberta para expor somente campo e resultados universais, sem mapa/categorias do Explore.
- [x] Montar o painel universal no mesmo `Scaffold` da Home, com mapa no topo e rodapé fixo.
- [x] Restaurar a busca de endereço/destino no fluxo “Pedir carro”.
- [x] Adicionar teste de widget para toque, permanência na Home, rodapé e fechamento da busca.
- [x] Formatar, executar análise estática e testes afetados.

## Concluído quando

- [x] Tocar na busca da Home abre resultados inline sem navegar.
- [x] O rodapé continua visível e clicável.
- [x] Tocar em “Pedir carro” abre apenas a busca de destino da corrida.
- [x] Home e Explore usam a mesma lógica de resultados universais.
