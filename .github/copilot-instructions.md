# Instruções PagBank

Para qualquer alteração que envolva PagBank, leia primeiro [docs/PAGBANK.md](../docs/PAGBANK.md) e consulte a operação atual no índice oficial: <https://developer.pagbank.com.br/llms.txt>.

- Trate o contrato OpenAPI da página oficial como fonte de verdade.
- Não exponha credenciais, tokens, dados de cartão, CPF ou payloads sensíveis.
- Valores são inteiros em centavos; confirme pedido, valor e estado pelo PagBank antes de marcar uma corrida como paga.
- Preserve a validação de webhook no payload bruto e atualize testes e documentação ao acrescentar operações.
