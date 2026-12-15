# Remoção da rede social do motorista

## Objetivo

Remover completamente do app Flutter a rede social do motorista e o módulo social legado, mantendo intactos o backend, seus endpoints, banco de dados e dados persistidos.

## Decisões confirmadas

- Remover a entrada “Rede do motorista”, telas, navegação e integrações Flutter exclusivas da rede.
- Remover também o módulo Flutter legado `app_flutter/lib/social_media_app/`.
- Preservar o chat compartilhado por corridas e pedidos, movendo-o para nomes e componentes genéricos.
- Não alterar Workers, rotas, migrations, armazenamento ou testes do backend.
- Remover também o envio de códigos/cliques de indicação do cliente Flutter, mantendo as rotas backend intactas.
- Preservar recursos de conversa usados por corridas e pedidos; remover conversas diretas/grupo exclusivas da rede.

## Execução

- [x] Mapear entradas, rotas e dependências compartilhadas.
- [x] Criar branch dedicada sem descartar alterações locais existentes.
- [x] Remover telas, opções de perfil, rotas, estado e testes exclusivos da rede.
- [x] Generalizar a tela e o avatar de conversa usados por corridas e pedidos.
- [x] Remover o módulo social legado e limpar somente referências/dependências exclusivas.
- [x] Executar testes Flutter direcionados e análise estática; confirmar que o backend permaneceu intacto.

## Validação

- Testes direcionados de conversa, autenticação/cadastro, perfil, API, rotas e aparência passaram.
- `dart analyze` nos arquivos Flutter alterados passou sem problemas.
- A análise Flutter global ainda aponta avisos em arquivos não relacionados; não foram alterados nesta tarefa.
- Nenhum arquivo de backend foi alterado nesta tarefa.

## Critérios de conclusão

- Nenhuma tela ou rota Flutter abre a rede do motorista.
- Não restam imports ou símbolos Flutter exclusivos da rede social removida.
- Conversas de corridas e pedidos continuam funcionando.
- Código, dados e rotas do backend da rede permanecem sem alterações.
