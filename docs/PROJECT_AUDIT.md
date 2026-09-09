# Auditoria do VeloDireto

Data da auditoria: 2026-09-06

## Escopo e fonte de verdade

O arquivo `/home/irismar/Downloads/Documento sem título.pdf` anexado contém somente os capítulos 39 e 40 do SRS. Ele define qualidade, testes, CI/CD, ambientes, implantação piloto e evolução do produto. Não contém os 40 capítulos completos nem especifica todos os contratos de tela e API.

O projeto executável atual é:

- `app_flutter`: aplicativo Flutter principal para cliente e prestador.
- `backend`: API Express/TypeScript, Prisma, PostgreSQL e WebSocket.
- `frontend`: painel web administrativo.
- `mobile_app`: esqueleto experimental, fora do fluxo principal.
- `supabase`: infraestrutura local separada, não usada pelo backend principal.

## Divergências encontradas

1. O SRS cita Cloudflare Workers, D1, R2 e Durable Objects; o código atual usa Node/Express, PostgreSQL e `ws`. Esta é uma decisão arquitetural pendente, não uma simples configuração. O MVP deve permanecer em uma única arquitetura até haver migração planejada.
2. A execução manual do Flutter no aparelho iniciou com `http://localhost:3001`. Em um aparelho físico, `localhost` é o aparelho, portanto cadastro e corridas falham ou expiram. O script `tools/run_flutter_local.sh` deve ser o caminho oficial para desenvolvimento local.
3. O log do aparelho registrou mais de mil frames perdidos ao abrir a tela com mapa. Os avisos nativos do Google Maps não são todos erros do app, mas o tempo de inicialização precisa ser medido separando mapa, GPS, rede e reconstruções Flutter.
4. O WebSocket da tela de acompanhamento não recebia token nem entrava na sala da corrida. O backend também enviava status sem `serviceId`. Ambos os contratos foram corrigidos.
5. A resposta de atualização de status era curta demais para `ServiceRequest.fromJson` no Flutter. O backend agora retorna o objeto completo serializado.
6. O simulador original criava 30 prestadores divididos em 15 carros e 15 motos. Ele agora suporta 30 carros e 50 motos por padrão, com seleção por menor distância.
7. Não havia simulador de passageiros integrado ao fluxo HTTP. Foi criado `passenger_simulator.ts` para criar usuários e pedidos reais na API.
8. O mapa depende de duas credenciais distintas: chave Android para renderização no app e chave de servidor para Geocoding, Places e Directions. Uma chave de servidor não deve ser embutida no Flutter.

## O que já existe

- autenticação por e-mail/telefone com JWT;
- roles `CLIENT`, `PROVIDER` e `ADMIN`;
- cálculo de tarifa centralizado;
- busca de prestadores por H3 e distância real;
- busca de endereço, detalhes, geocodificação reversa e rota pelo backend;
- localização de prestadores e marcadores de veículos;
- PostgreSQL versionado por migrations Prisma;
- testes unitários do backend e widget test básico do Flutter;
- teste E2E HTTP em `tools/e2e_test.py`;
- assinatura release Android e restrições de chave Maps já preparadas.

## Riscos P0 antes de homologação

- validar sempre `API_BASE_URL` e `WS_BASE_URL` no dispositivo usado;
- garantir que o backend local escute em uma interface acessível pelo celular;
- testar cadastro, criação, despacho, aceite, início, conclusão e avaliação em uma única execução;
- testar WebSocket com token real e reconexão;
- não publicar com `GOOGLE_MAPS_API_KEY` de servidor no APK;
- separar banco e credenciais de desenvolvimento, homologação e produção;
- adicionar rate limit, auditoria e monitoramento antes de produção pública.

## Limites conhecidos do simulador

O movimento usa rotas do Google Directions e atualiza posições no banco. Ele não representa tráfego real, não deve ser usado para medir capacidade de produção e pode consumir cota da API. A simulação automática é exclusiva de desenvolvimento/homologação e deve ser desativada em produção.
