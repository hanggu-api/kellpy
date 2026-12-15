# Experiência de corrida para lançamento

## Goal
Entregar corrida rastreável e persistente, com navegação, alertas, cancelamento justo e deploy verificável.

## Tasks
- [ ] Corrigir a base móvel atual e tornar o painel de oferta colapsável sobre o mapa → `flutter analyze` sem erros.
- [ ] Adicionar escolha persistente de navegação (Mapbox, Google Maps, Waze/outros instalados) → preferência sobrevive ao reinício.
- [ ] Exibir rota real e câmera de acompanhamento para motorista e passageiro → rota não usa deslocamento em linha reta.
- [ ] Registrar movimento/etapas da corrida e aplicar cobrança proporcional de cancelamento somente após partida → testes de política cobrem os limites.
- [ ] Enviar alertas de proximidade (500 m) e chegada com push/foreground → testes de payload e eventos passam.
- [ ] Auditar persistência e simulação de corridas contra a API → corrida permanece após reiniciar o app.
- [ ] Executar análise, testes, builds e fluxo no emulador → evidências registradas antes do deploy.
- [ ] Fazer backup, migration e deploy do Worker; validar health/logs → API saudável e rollback disponível.

## Done When
- [ ] Motorista e passageiro acompanham uma corrida real com rotas e estados persistidos.
- [ ] Notificações e a política de cancelamento são explicadas e executadas corretamente.
