# Consolidação de Backend-Driven UI

## Objetivo

Ter um único contrato versionado para telas, ações, slots nativos, estados e uploads, permitindo que as equipes componham fluxos sem duplicar layout, mapas ou protocolos de arquivo.

## Diagnóstico atual

- O app já tem `LayoutService`, `ScreenLayoutBody` e `LayoutDocumentRenderer`, mas mantém dois formatos de tela (`blocks` legado e `document`), além de fallbacks particulares por tela.
- O registro de rotas/telas existe no Flutter e no Worker, com listas e regras repetidas que podem divergir.
- Slots, estados de visibilidade e permissões de ação são validados em mais de um lugar, também com listas duplicadas.
- Telas extensas concentram UI, estado, chamadas HTTP, regras de negócio, modais e upload; isso impede reutilização entre equipes.
- Uploads seguem pelo menos três protocolos: envio direto pelo Worker, reserva + PUT no R2 e URL pré-assinada. As validações de tipo, tamanho, ciclo de vida e erro não são um módulo único.
- Mapa, rastreio, pedido, chat e loja ainda são compostos individualmente por cada fluxo em vez de usarem contratos de slot e estado compartilhados.

## Tarefas

- [x] Definir `ScreenManifest` único no Worker com audiência, versão, slots, bindings, ações e política de fallback. O manifesto acompanha cada resposta de layout; o Flutter o valida antes de renderizar. A rota continua local nesta primeira etapa porque o roteador precisa registrar páginas nativas no boot.
- [ ] Migrar gradualmente layouts para somente `document` v3; manter adaptador de leitura temporário para `blocks` v2. → Verificar: uma tela piloto é publicada, validada e renderizada sem depender de blocos legados.
- [ ] Criar contrato compartilhado de `NativeSlot`, `LayoutState` e `ScreenAction`, com validação no Worker e no Flutter. → Verificar: slot/ação desconhecido é rejeitado no servidor e não chega a renderizar no app.
- [ ] Extrair controladores de fluxo por domínio (`ride`, `store`, `chat`, `profile`) e deixar telas como composição de slots. → Verificar: tela piloto não contém chamadas HTTP nem regra de transição de domínio.
- [ ] Criar `MediaUploadService` único: criar sessão, validar metadados, enviar bytes, confirmar, cancelar e expor progresso. → Verificar: perfil, loja, chat e verificação usam o mesmo ciclo de upload; somente a política de destino varia.
- [ ] Padronizar `MapSlot` e `TrackingSlot`: câmera, marcadores, rota, permissões, carregamento e erro. → Verificar: Home, corrida e entrega reutilizam o mesmo contrato e preservam suas regras de negócio.
- [ ] Criar catálogo de componentes de documento com propriedades tipadas e exemplos de layout. → Verificar: cada componente tem validador, renderer, acessibilidade e teste de compatibilidade.
- [ ] Migrar por risco: autenticação/perfil, depois loja, depois corrida/rastreio; não reescrever todas as telas de uma vez. → Verificar: métricas de erro, fallback e tempo de renderização não pioram a cada migração.
- [ ] Adicionar testes de contrato Worker↔Flutter para manifesto, documento, ação e upload. → Verificar: alterações incompatíveis falham no CI antes de chegar ao app.

## Decisões

- Backend controla composição, cópia, ordem, visibilidade e habilitação; Flutter continua dono de hardware, mapas, pagamento, upload de bytes e interações complexas através de slots nativos.
- Não haverá execução arbitrária de código vinda do backend: tipos, props, slots, ações, bindings e estados permanecem em listas permitidas e versionadas.
- A migração será incremental e com fallback local seguro. Nenhuma tela crítica perde o fluxo nativo caso o documento remoto esteja ausente ou inválido.

## Concluído quando

- [ ] Há uma fonte de verdade para manifesto de tela e contrato de layout.
- [ ] Não há novo upload, mapa ou fluxo de layout criado fora dos módulos compartilhados.
- [ ] Pelo menos uma tela de cada domínio usa o contrato novo e os testes de compatibilidade passam.
