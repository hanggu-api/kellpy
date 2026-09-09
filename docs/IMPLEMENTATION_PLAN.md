# Plano de Implantação por Etapas

## Etapa 0: ambiente reproduzível

Objetivo: qualquer execução local deve apontar para o backend correto.

- usar `docker compose up -d db`;
- executar migrations e iniciar uma única API;
- iniciar Flutter com `tools/run_flutter_local.sh`;
- confirmar `/api/v1/health` e a URL exibida no log do app;
- manter chaves em `.env`, `local.properties` e variáveis de ambiente ignoradas pelo Git.

Critério de aceite: cadastro no aparelho físico e no emulador, sem `localhost` indevido.

## Etapa 1: MVP de corrida

Fluxo obrigatório:

1. cliente recebe localização e endereço;
2. seleciona destino em até 50 km;
3. rota, distância, tempo e tarifa são calculados;
4. escolhe carro ou moto;
5. API cria pedido e despacha;
6. prestador recebe oferta;
7. oferta é aceita uma única vez;
8. estados avançam de forma válida;
9. cliente acompanha e avalia.

Critério de aceite: `tools/e2e_test.py` verde e teste manual no app.

## Etapa 2: central de simulação

- motoristas: 30 carros e 50 motos em Imperatriz;
- passageiros: quantidade configurável, padrão 10;
- pedidos: categoria carro/moto, origem e destino aleatórios dentro da cidade;
- movimento: rotas de ruas via Directions, não linha reta;
- aceite: motorista compatível e mais próximo;
- execução: somente em ambiente local/homologação.

Comandos:

```bash
cd backend
npm run simulate
npm run simulate:passengers
```

É possível ajustar `SIM_CAR_COUNT`, `SIM_MOTO_COUNT`, `SIM_PASSENGER_COUNT` e `SIM_REQUEST_INTERVAL_MS`.

## Etapa 3: qualidade contínua

- lint, typecheck, testes backend e análise Flutter;
- testes de contrato para respostas JSON;
- teste E2E com banco isolado;
- teste de carga antes do piloto;
- logs estruturados sem tokens;
- métricas de latência, erros, despacho e WebSocket.

## Etapa 4: homologação e piloto

- ambiente separado;
- domínio HTTPS e WebSocket seguro;
- chave Maps Android restrita ao pacote e SHA-1 release;
- chave de servidor somente na API;
- piloto controlado em Imperatriz;
- plano de rollback e suporte operacional.

## Etapa 5: produção

Só publicar após os critérios anteriores. A migração para Cloudflare do SRS deve ser uma iniciativa própria, com ADR, modelo de dados, compatibilidade de API, plano de migração e teste de rollback.
