# Revisão do fluxo de corrida — 23/09/2026

## Correções locais

- `client_home.dart`: acompanhamento calcula a rota motorista → embarque; após o PIN, motorista → destino. Escuta eventos da API e mantém polling sem requisições sobrepostas. PIN visível durante o embarque. Etapas substituem porcentagens fictícias.
- `provider_home.dart`: simulação publica localização na API, termina no último segmento e solicita ARRIVED após publicar a posição final. Falhas são exibidas. GPS real não sobrescreve simulação. MISSED_PICKUP navega ao embarque. Conclusão permanece ação do motorista.
- `ws_service.dart`: conecta ao WebSocket autenticado da API, interpreta seu contrato e reconecta. Remove dependência de formatos legados de eventos de tabelas.
- `osm_map.dart`: usa o controlador fornecido e preserva os widgets de marcadores também no Android, em vez de convertê-los em pontos genéricos.
- API Node: omite PIN em respostas gerais e ofertas do motorista; considera MISSED_PICKUP corrida ativa ao aceitar ofertas. Proximidade não anuncia chegada confirmada.

## Evidências

- Build TypeScript aprovado; 65 testes backend aprovados, incluindo regressão de exposição do PIN na listagem.
- 7 testes Flutter de provider/mapa aprovados e 1 teste de eventos aprovado com servidor WebSocket local real.
- Análise Flutter encontrou avisos, mas o analisador também apresentou erro operacional `Too many open files`; não considerar essa análise uma validação limpa.

## Pendências para homologação

- Publicar as alterações Node no backend usado pelos aparelhos. O ambiente Flutter aponta para `flowi.101service.com.br`.
- Confirmar a versão instalada nos dois aparelhos e executar corrida completa com duas sessões: pedido, aceite, deslocamento, retorno ao embarque, chegada, PIN incorreto/correto, viagem, conclusão e reabertura.
- Verificar cancelamento/reconexão durante simulação e contabilização de espera no servidor.
- A linha reta de fallback na tela alternativa foi removida; respostas vazias permitem nova tentativa da rota.
- Auditar endpoints alternativos e simuladores externos antes de liberar produção. A revisão e os testes acima não equivalem a auditoria completa desses caminhos.

Não considerar a demonstração homologada antes do teste integrado nos dois aparelhos.
