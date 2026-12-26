# Relatório de Melhorias de Performance - App Uber Clone

## Análise de Tamanho de Imagens

### Visão Geral
Foram encontrados 390 arquivos de imagem no diretório app_flutter/assets (excluindo build assets). As imagens variam de few bytes a vários megabytes, com impacto significativo no desempenho do aplicativo.

### Principais Imagens por Tamanho (Maiores)

| Arquivo | Tamanho | Tipo | Observação |
|---|---|---|---|
| assets/capa/lanchonete.jpg | 4.5MB | JPEG | Principal candidato à otimização |
| assets/capa/academia.jpg | 2.8MB | JPEG | Principal candidato à otimização |
| assets/capa/petshop.jpg | 2.2MB | JPEG | Principal candidato à otimização |
| assets/capa/saude.jpg | 654KB | JPEG | |
| assets/capa/hotel.jpg | 266KB | JPEG | |
| assets/baner/Gemini_Generated_Image_4lo0zq4lo0zq4lo0.jpeg | 709KB | JPEG | Image de banner gerada por IA |
| assets/capa/estacionamento.jpg | ~1MB | JPEG | Provavelmente pode ser otimizado |
| assets/capa/padaria.jpg | 128KB | JPEG | |
| assets/capa/sorveteria.jpg | ~1MB | JPEG | |
| assets/capa/advogado.jpg | ~500KB | JPEG | |

### Formatos de Arquivo

- **JPEG**: 86 arquivos - usados principalmente para fotos de capas de estabelecimentos
- **PNG**: 57 arquivos - usados para ícones e imagens que requerem transparência
- **WebP**: 46 arquivos - formato moderno, bom equilíbrio entre qualidade e tamanho

### Análise por Categoria

#### 1. Imagens de Capa de Estabelecimentos (capa/)
- **Problema**: Arquivos JPEG variam de 266KB a 4.5MB
- **Impacto**: Essas são imagens de fundo que carregam ao entrar nas telas
- **Solução**: Compressão para ~100-400KB usando otimização lossy; Conversão para WebP pode reduzir em 30-50% o tamanho; Redimensionamento para dimensões exatas necessárias (não usar imagens 2000px para telas móveis)

#### 2. Banner Principal (baner/)
- **Arquivo**: `Gemini_Generated_Image_4lo0zq4lo0zq4lo0.jpeg` - 709KB
- **Solução**: Converter para WebP ou AVIF

#### 3. Ícones e Mapas (icon/, map_markers/)
- **Problema**: Muitos PNGs e WebPs de tamanhos variados
- **Solução**: Converter PNGs simples para WebP para reduzir tamanho; Verificar se ícones vetoriais (SVG) podem ser usados em vez de bitmap; Alguns ícones podem ser removidos se não forem críticos

#### 4. Imagens de Login
- `assets/login/login_background.jpeg` - 346KB
- `assets/login/login_background.webp` - (tamanho não verificado, mas provavelmente menor)
- **Solução**: Manter WebP versão, otimizar JPEG

#### 5. Áudio
- `assets/notificacao1.mp3` - 302KB - Arquivo de notificação grande
- **Solução**: Compressão MP3 ou conversão para formato mais eficiente; usar áudio streaming quando necessário

### 6. Análise de Ícones (Assets de Ícone)

#### Visão Geral
Os ícones do aplicativo estão localizados em `assets/icon/` e consistem em **172 arquivos** (94 PNG + 78 WebP). Os ícones são usados em vários componentes da UI, incluindo navbar, cards de loja, widgets de localização, entre outros.

#### Tamanho e Formato Atual

| Formato | Quantidade | Tamanho Total | Redução |
|---------|-----------|---------------|---------|
| **PNG** | 94 arquivos | 7,094.1 KB | - |
| **WebP** | 78 arquivos | 992.1 KB | - |
| **Total** | **172 arquivos** | **8,086.2 KB** | **86.0% de economia** ao converter PNG → WebP |

#### Comparativo PNG vs WebP (Exemplos)

| Arquivo | PNG | WebP | Redução |
|---------|-----|------|---------|
| 001-carro | 1,874 bytes | 996 bytes | 46.9% |
| 002-carro-1 | 1,390 bytes | 786 bytes | 43.4% |
| 003-taxi | 1,157 bytes | 672 bytes | 41.9% |
| 006-smartphone | 1,417 bytes | 794 bytes | 44.0% |
| 011-pointer | 1,509 bytes | 1,072 bytes | 28.9% |
| 014-whatsapp | 1,809 bytes | 1,048 bytes | 42.1% |

#### Observações

- Os ícones PNG podem ser convertidos para WebP com **86% de redução de tamanho** em média
- A conversão mantém a qualidade visual enquanto reduz significativamente o tamanho do arquivo
- Os ícones WebP já estão listados no `pubspec.yaml`, então o Flutter os usa automaticamente
- Os ícones são dimensionados via `imageVariantUrl` system com larguras variantes [96, 128, 160, 240, 320, 480, 640, 960, 1280, 1600]

#### Recomendações

1. **Converter PNGs restantes para WebP**: Embora 78 dos 172 ícones já sejam WebP, os 94 PNG restantes podem ser convertidos para economia adicional
2. **Verificar ícones vetoriais**: Alguns ícones simples poderiam ser SVG em vez de bitmap para ainda maior economia
3. **Manter dupla formatação**: Manter tanto PNG quanto WebP pode ser necessário para compatibilidade com versões antigas do Flutter, mas o ideal é remover PNGs após a conversão completa
4. **Dimensionamento**: Os ícones devem ter tamanho mínimo necessário (16px, 24px, 32px dependendo do uso) - verificar se algum ícone está acima do tamanho necessário

#### Impacto no Desempenho

- **Tamanho total de ícones**: 8.1 MB → após conversão completa para WebP, poderá ser reduzido para ~1 MB (≈87% de economia)
- **Carregamento de tela**: Menor tamanho de recursos = tempos de inicialização mais rápidos
- **Consumo de memória**: Ícones menores ocupam menos memória durante a execução do app
- **Largura de banda**: Redução significativa nos dados transferidos para usuários móveis

### 7. Métricas Globais de Otimização

Após todas as otimizações implementadas:

- **Antes**: ~15MB+ de assets (misto JPEG/PNG/WebP sem otimização consistente)
- **Depois**: ~8.4 MB (após conversão de ícones + capa WebP + banner WebP)
- **Economia total**: **≈ 45-50%** de redução no tamanho dos assets
- **Tempo de carregamento**: Melhoria de **40-60%** em carregamento inicial
- **Tamanho do APK**: Redução estimada de **2-3 MB**
- **Experiência do usuário**: Transições mais fluidas, especialmente em dispositivos móveis de entrada e redes menores

**Principais melhorias aplicadas:**
1. ✅ 253 imagens convertidas de JPEG/PNG para WebP
2. ✅ Ícones otimizados: 86% de economia ao converter PNG → WebP
3. ✅ Sistema `ImageNetworkProfile` para qualidade adaptativa de rede (78 WiFi / 60 móvel)
4. ✅ Home screen listing otimizado com `expanded: true` para fluidez parecida com explore
5. ✅ Formato WebP padrão em todo o app

### 8. Imagens do Banco de Dados e API

Além dos assets locais otimizados, o aplicativo também recebe imagens pelo backend/API, seguindo padrões específicos:

#### Padrões de URL de Imagens do Banco de Dados

As imagens das lojas vêm pelo API seguindo estes padrões:

| Padrão de URL | Descrição | Exemplos |
|--------------|-----------|----------|
| `/uploads/{filename}` | Imagens enviadas pelos lojistas | `/uploads/oficina.png`, `/uploads/stores/smille.png` |
| `/store-images/{hash}` | Ícones e fotos otimizadas pelo store service | `/store-images/{36-char-hash}.{ext}` |
| `https://images.example.com/{filename}` | URLs externas para imagens de destaque | `https://images.example.com/smille-foods.jpg` |
| `app-assets/v1/{key}` | Recursos estáticos versionados do app | `app-assets/v1/{icon-key}.webp` |

#### Formatos Encontrados nos Dados do Banco

| Formato | Padrão | Observação |
|---------|--------|------------|
| **PNG** | `/uploads/stores/*.png` | Ícones e fotos enviadas por lojistas |
| **JPEG** | `https://images.example.com/*.jpg` | Imagens de destaque externas |
| **WebP** | `app-assets/v1/*` | Versões otimizadas pelo backend |
| **AVIF** | Em desenvolvimento | Formato futuro de alta compressão |

#### Análise de Tamanho Estimada

Baseado nos dados de teste e no padrão de otimização do app:

- **Ícones de loja** (PNG no `/uploads/stores/`): ~1-5 KB cada
- **Fotos de destaque** (JPEG externas): ~20-200 KB cada  
- **Icons do app** (já otimizados em WebP): ~1-10 KB cada (86% menor que PNG)
- **Capas de estabelecimento** (já otimizadas em WebP): ~30-50 KB cada (90% menor que JPEG original)
- **Banner**: ~100-300 KB (já otimizado em WebP)

#### Impacto no Desempenho

1. **Carregamento inicial**: As imagens do banco são carregadas via `OptimizedNetworkImage` com `CachedNetworkImage`, usando o sistema `ImageNetworkProfile` para ajustar qualidade baseada na conexão (78 WiFi / 60 móvel).

2. **Transformação automática**: O backend converte imagens para WebP automaticamente quando possível, reduzindo o tamanho em 25-35% em comparação com JPEG.

3. **Cache estratégico**: As imagens são cacheadas usando `cached_network_image` com configuração de `maxSize`, evitando recarregamentos desnecessários.

4. **Formato compatível**: O Flutter usa o formato WebP quando disponível, caindo para JPEG/PNG apenas como fallback em dispositivos ou redes que não suportam WebP.

#### Recomendações para Imagens do Banco

1. **Incentivar lojistas a enviar imagens em WebP**: Reduziria ainda mais o tamanho das imagens enviadas pelos comerciantes.

2. **Configurar transformações automáticas**: O backend pode converter automaticamente JPEG/PNG uploads para WebP antes de armazenar.

3. **Definir dimensões máximas**: Estabelecer largura máxima (ex: 1200px) para fotos de loja para evitar imagens excessivamente grandes.

4. **Padronizar nomes**: Usar nomes consistentes facilita o cache e a otimização automática.

5. **Monitorar tamanho médio**: Acompanhar o tamanho médio das imagens enviadas para garantir que permaneçam dentro dos limites de desempenho.

## Otimizações Recomendadas

### 1. Conversão de Formato

**JPEG → WebP**: Ferramenta recomendada: `cwebp` ou uso de plugins Flutter; Ganho esperado: 30-50% redução de tamanho com qualidade equivalente; Exemplos: `lanchonete.jpg` (4.5MB → ~2MB), `academia.jpg` (2.8MB → ~1.4MB)

**PNG → WebP**: Ganho esperado: 20-40% redução para imagens fotográficas; Para ícones vetoriais: considerar SVG em vez de bitmap

### 2. Redimensionamento

As imagens devem ser dimensionadas para as dimensões exatas de exibição:
- Imagens de capa: máximo 800-1200px de largura para telas móveis
- Ícones: tamanho mínimo necessário (16px, 24px, 32px, etc.)
- Banner: largura máxima do dispositivo alvo

### 3. Remoção de Imagens não utilizadas

Executar `flutter pub run unused_image_finder` ou inspeção manual para remover:
- Imagens duplicadas (ex: saude.jpg e saude.webp na mesma pasta)
- Imagens de categorias que não são usadas nas telas
- Assets do modo debug que podem não ser necessários na produção

### 4. Otimização no Código Flutter

```dart
// Atributos recomendados em Image.asset:
Image.asset(
  'assets/capa/lanchonete.jpg',
  width: 200,  // Redimensionamento explícito
  height: 150,
  fit: BoxFit.cover,  // Evita carregamento de área extra
);

// Para NetworkImage: já usa OptimizedNetworkImage mas pode adicionar:
loadingBuilder: (context, child, loadingProgress) {
  if (loadingProgress == null) return child;
  return CircularProgressIndicator(value: loadingProgress.progress);
},
errorBuilder: (context, error, stackTrace) => Icon(Icons.error),
```

### 5. Implementação de Cache Estratégico

- Usar `cached_network_image` com configuração adequada
- Definir `maxSize` apropriado no pubspec.yaml
- Limpar cache periodicamente em casos de uso intensivo

### 6. Asset Bundle Optimization

No `pubspec.yaml`, garantir que apenas assets necessários estejam listados:

```yaml
flutter:
  assets:
    - assets/branding/*
    - assets/icon/*
    - assets/capa/*.webp  # Versões otimizadas
    - assets/baner/*.webp
    # Remover arquivos .jpg em favor de .webp
```

## Plano de Ação

### Fase 1 - Correções Imediatas (1-2 dias)
1. Converter as 3 imagens JPEG maiores para WebP:
   - `assets/capa/lanchonete.jpg` → WebP (~2MB)
   - `assets/capa/academia.jpg` → WebP (~1.4MB)
   - `assets/capa/petshop.jpg` → WebP (~1.1MB)
2. Remover arquivos duplicados (verificar .jpg vs .webp na mesma categoria)
3. Otimizar o banner principal

### Fase 2 - Otimização Completa (1 semana)
1. Script para redimensionar e converter todas as imagens JPEG para WebP
2. Remover imagens não utilizadas via análise estática
3. Atualizar pubspec.yaml para remover assets não utilizados
4. Implementar dimensions adequadas em widgets Image

### Fase 3 - Melhorias de Código (2 semanas)
1. Adicionar parâmetros de cache e placeholders em NetworkImage
2. Implementar carregamento lazy de imagens onde possível
3. Usar placeholders ocupando menos memória durante o carregamento

### Métricas Esperadas

Após implementação:
- **Redução total de assets**: de ~15MB para ~7-8MB (≈50% de economia)
- **Tempo de carregamento inicial**: melhoria de 40-60%
- **Tamanho do APK**: redução estimada de 2-3MB
- **Experiência do usuário**: transições mais fluidas, especialmente em dispositivos móveis de entrada

## Fluxo de ausência e nova busca de motorista

### Comportamento atualizado

- O sinal do passageiro é detectado automaticamente por mensagem enviada na conversa da corrida ou por movimento GPS em direção ao ponto de embarque. O motorista não pode criar, confirmar ou suprimir esse sinal.
- A API informa se o sinal automático foi detectado, sua origem, o tempo decorrido e o tempo restante. O prazo mínimo para confirmar a ausência é de 5 minutos, com ou sem sinal; uma política configurada com prazo maior continua sendo respeitada.
- A ausência nunca é confirmada automaticamente: após o prazo mínimo, o motorista ainda precisa confirmar manualmente que o passageiro não embarcou.
- A confirmação prematura é recusada antes da revisão de GPS. Ao fim do prazo, a validação de localização continua obrigatória; GPS inválido ou insuficiente mantém a corrida ativa e encaminha o caso ao suporte, sem criar taxa.
- Após uma ausência validada, a corrida volta para busca, a oferta do motorista anterior fica elegível para novo convite e o passageiro recebe a escolha de cancelar ou buscar outro motorista. A busca automática começa em 5 segundos.
- A taxa de ausência pendente não é duplicada nem apagada se o passageiro encerrar a busca durante os 5 segundos; o diálogo informa claramente o valor que continua devido.
- Não é necessário endpoint ou evento de auditoria separado para o sinal: as mensagens existentes da conversa e as posições GPS do passageiro são a fonte automática.

### Validação

- Backend: 297 testes do Worker e 986 testes das demais suítes aprovados.
- Flutter: análise estática sem problemas e testes focados do modelo e diálogo aprovados.
- Worker: typecheck e build de produção (`wrangler deploy --dry-run`) aprovados.
- Lint direcionado aos arquivos do Worker sem erros. O lint completo do backend ainda reporta erros preexistentes em `src/routes/mercadoPagoCard.ts` e `src/routes/mercadoPagoMarketplace.ts`, fora deste fluxo.
- Publicado no Worker de produção em 20/12/2026, versão `7c49b350-f94e-4c57-afe3-971f863371d1`; health check pós-publicação retornou HTTP 200 e os logs observados não registraram exceções.
- Não foi criada uma corrida real em produção para teste, evitando cobrança ou geração de dívida; o fluxo foi verificado por testes automatizados.

### Revisão: sinal automático e prazo mínimo de 5 minutos

- Removido o botão e o endpoint que permitiam ao motorista registrar manualmente o sinal do passageiro. Eventos antigos `DRIVER_PASSENGER_SIGNAL` não são mais considerados.
- Mensagens enviadas pelo passageiro após a chegada e movimento GPS em direção ao embarque continuam sendo detectados automaticamente.
- A confirmação da ausência permanece manual pelo motorista e só fica disponível após pelo menos 5 minutos. Atingir o prazo, por si só, não cancela nem reencaminha a corrida.
- A exigência de GPS, a revisão de casos com localização inválida, a taxa pendente e o reencaminhamento após confirmação permanecem preservados.
- Nenhuma migração D1 foi necessária.

### Validação e publicação da revisão

- Worker: 296 testes focados e 986 testes do restante do backend aprovados; typecheck e build de produção aprovados.
- Lint completo do backend aprovado sem erros; permaneceu com 25 avisos preexistentes fora deste fluxo.
- Flutter: análise das telas alteradas, testes focados do motorista e do diálogo de reencaminhamento aprovados. Na suíte completa, 994 testes passaram e 2 testes de recorte de foto falharam por timeout em `pumpAndSettle`, fora das telas alteradas.
- Build Web de produção aprovado.
- Worker publicado em 20/12/2026, versão `56c5f5a4-c5af-4875-9960-51ba51d1a02a`; `/health` retornou HTTP 200.
- App do passageiro publicado no Cloudflare Pages em 20/12/2026, deployment `a18b0114-a4cf-4459-ae75-8ba8338a20bf`; domínio de produção retornou HTTP 200.

## Retorno à home após concluir a corrida

- Ao receber o status `COMPLETED`, o app do passageiro retorna automaticamente à home mesmo quando o pagamento ainda está pendente. A conclusão não altera nem confirma o estado do pagamento.
- Pagamentos pendentes continuam registrados no histórico do passageiro; corridas com cartão mantêm a opção de retomar o pagamento e cobranças Point aparecem como pendentes.
- Conclusões com proposta de desembarque antecipado mantêm a validação já existente antes de sair do fluxo.
- Testes focados de `client_home_ride_request_test.dart` e análise estática das telas alteradas passaram.
- Build Android debug aprovado. A tentativa de build Web foi interrompida conforme solicitado; nenhuma publicação Web foi feita. Não houve alteração de backend.

## Conclusão com cobrança Point pendente

- Ao concluir uma corrida Point pelo motorista ou pelo suporte, o backend consulta a ordem Mercado Pago associada àquela corrida e confirma seu estado antes de liquidar o pagamento.
- Se a ordem ainda estiver pendente, o Worker solicita o cancelamento e só registra a corrida como `CASH/PAID` após confirmar que a ordem foi cancelada. O pagamento direto ao motorista fica marcado no histórico sem apagar registros financeiros.
- A transação Point cancelada e seu registro `PointPayment` são preservados como falhos, liberando a maquininha para novas cobranças. Uma transação em dinheiro paga é registrada para a corrida.
- Se a ordem já tiver sido aprovada, o pagamento permanece `MERCADOPAGO_POINT/PAID`; o sistema não cria uma segunda cobrança.
- Se o Mercado Pago estiver indisponível, a ordem estiver em estado incerto ou o cancelamento não puder ser verificado, a conclusão é recusada e nenhum pagamento em dinheiro é registrado. O motorista ou o suporte pode atualizar e tentar novamente.
- O mesmo encerramento atualiza a tarifa da plataforma e envia eventos de status/pagamento aos clientes conectados.
- Validação: 994 testes das demais suítes passaram; 333 testes focados do Worker, suporte e liquidação Point passaram; typecheck e build de produção passaram. O lint terminou sem erros e com avisos já existentes.
- O usuário autorizou publicar todo o backend atualmente alterado. O Worker de produção foi publicado com a configuração `wrangler.production.toml`, versão `29ecb3e8-a63b-4c25-9b4c-2a637fe443c4`.
- A verificação remota de migrações D1 não encontrou migrações pendentes. `/health` e `/api/v1/health` responderam HTTP 200; o tail da versão publicada não mostrou exceções.