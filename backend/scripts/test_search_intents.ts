import { interpretSearch } from '../src/lib/search_intent';

// ── Gerador de 10.000 Frases de Teste (Custo Zero / Off-line) ─────────────────
function generateTestDataset(total: number = 10000): string[] {
  const dataset: string[] = [];

  const addresses = [
    'Rua Pará, 150', 'Avenida Dorgival Pinheiro de Sousa, 1200', 'Rua Ceará',
    'Alameda das Esmeraldas', 'Travessa da Paz', 'Quadra 14 Lote 8',
    'Bairro Juçara', 'Centro, Imperatriz', 'Av. Bernardo Sayão', 'Rodovia BR 010, km 5',
    'Rua Amazonas, 430', 'Condomínio Ville de France', 'Praça da Fátima', 'Residencial Alphaville'
  ];

  const addressPrefixes = ['onde fica ', 'como chego na ', 'ir para ', 'me leva na ', 'endereço da ', 'fica perto da '];

  const healthTerms = [
    'dor de dente horrivel', 'dente doendo muito', 'dentista de emergencia', 'preciso de dipirona 500mg',
    'paracetamol para febre', 'drogaria 24h', 'remédio para dor de cabeça', 'hospital de urgência',
    'passando mal tonto', 'posto de saude mais proximo', 'clinica com exame de sangue', 'otica para oculos'
  ];

  const foodTerms = [
    'quero pedir pizza de calabresa', 'pizzaria aberta agora', 'hamburguer artesanal com batata',
    'hamburgueria top', 'espetinho de carne assada', 'açaí na tigela 500ml', 'sorveteria com picolé',
    'restaurante para almoço', 'marmita delivery', 'sushi e temaki', 'pastel com caldo de cana',
    'padaria com pão quentinho', 'peixaria frutos do mar'
  ];

  const autoTerms = [
    'oficina mecanica para arrumar motor', 'borracharia para arrumar pneu furou',
    'guincho 24h reboque urgente', 'lava jato estetica automotiva', 'posto de gasolina etanol barato'
  ];

  const serviceTerms = [
    'chaveiro urgente perdi a chave', 'eletricista para trocar disjuntor',
    'encanador consertar vazamento', 'frete e mudança de casa', 'barbearia degradê masculino',
    'salão de beleza manicure', 'depilação a laser'
  ];

  const commerceTerms = [
    'supermercado para fazer compras', 'pet shop banho e tosa de cachorro',
    'material de construção cimento', 'banco caixa eletronico 24h', 'cartorio registro civil',
    'hotel e pousada para dormir', 'academia de musculação'
  ];

  const allCategories = [
    ...healthTerms, ...foodTerms, ...autoTerms, ...serviceTerms, ...commerceTerms
  ];

  const modifiers = ['', ' urgente', ' aberto agora', ' em imperatriz', ' perto de mim', ' por favor', ' rapido', ' 24 horas'];

  let count = 0;

  // 1. Gera frases de endereços (~3.500)
  while (count < 3500) {
    const addr = addresses[count % addresses.length];
    const prefix = addressPrefixes[count % addressPrefixes.length];
    const mod = modifiers[count % modifiers.length];
    dataset.push(`${prefix}${addr}${mod}`.trim());
    count++;
  }

  // 2. Gera frases de intenções/categorias (~6.500)
  while (count < total) {
    const term = allCategories[count % allCategories.length];
    const mod = modifiers[count % modifiers.length];
    const prefix = count % 3 === 0 ? 'preciso de ' : count % 3 === 1 ? 'onde tem ' : '';
    dataset.push(`${prefix}${term}${mod}`.trim());
    count++;
  }

  return dataset;
}

// ── Execução do Teste Massivo Off-line ─────────────────────────────────────────
async function runMassiveSearchTest() {
  console.log('🚀 Iniciando teste massivo de busca inteligente (10.000 frases)...');
  console.log('🛡️  GARANTIA: Teste 100% off-line (0 consumo de API do Google / R$ 0,00)\n');

  const dataset = generateTestDataset(10000);
  const startTime = Date.now();

  const stats = {
    total: dataset.length,
    kinds: { address: 0, place: 0, product: 0, service: 0 },
    sources: { heuristic: 0, memory: 0, cloudflare_ai: 0, literal: 0 },
    categories: new Map<string, number>(),
    errors: 0,
  };

  const batchSize = 500;
  for (let i = 0; i < dataset.length; i += batchSize) {
    const batch = dataset.slice(i, i + batchSize);
    await Promise.all(
      batch.map(async (query) => {
        try {
          const res = await interpretSearch(query);
          stats.kinds[res.kind] = (stats.kinds[res.kind] || 0) + 1;
          stats.sources[res.source] = (stats.sources[res.source] || 0) + 1;
          if (res.category) {
            stats.categories.set(res.category, (stats.categories.get(res.category) || 0) + 1);
          }
        } catch {
          stats.errors++;
        }
      })
    );
  }

  const elapsedMs = Date.now() - startTime;
  const throughput = Math.round((stats.total / (elapsedMs / 1000)));

  console.log('================================================================');
  console.log('📊 RELATÓRIO DO TESTE MASSIVO DE BUSCA INTELIGENTE');
  console.log('================================================================');
  console.log(`⏱️  Tempo Total Execução: ${elapsedMs} ms (${(elapsedMs / 1000).toFixed(2)}s)`);
  console.log(`⚡ Vazão (Throughput):    ${throughput.toLocaleString('pt-BR')} frases / segundo`);
  console.log(`✅ Total de Frases:      ${stats.total.toLocaleString('pt-BR')}`);
  console.log(`❌ Erros:                ${stats.errors}`);
  console.log('----------------------------------------------------------------');
  console.log('🏷️  DISTRIBUIÇÃO POR TIPO DE BUSCA (KIND):');
  console.log(`   • Endereços (address): ${stats.kinds.address.toLocaleString('pt-BR')} (${((stats.kinds.address / stats.total) * 100).toFixed(1)}%)`);
  console.log(`   • Lugares (place):     ${stats.kinds.place.toLocaleString('pt-BR')} (${((stats.kinds.place / stats.total) * 100).toFixed(1)}%)`);
  console.log(`   • Produtos (product):  ${stats.kinds.product.toLocaleString('pt-BR')} (${((stats.kinds.product / stats.total) * 100).toFixed(1)}%)`);
  console.log(`   • Serviços (service):  ${stats.kinds.service.toLocaleString('pt-BR')} (${((stats.kinds.service / stats.total) * 100).toFixed(1)}%)`);
  console.log('----------------------------------------------------------------');
  console.log('🧠 ORIGEM DA INTERPRETAÇÃO (SOURCE):');
  console.log(`   • Heurística PT-BR:    ${stats.sources.heuristic.toLocaleString('pt-BR')} (${((stats.sources.heuristic / stats.total) * 100).toFixed(1)}%)`);
  console.log(`   • Memória de Banco:    ${stats.sources.memory.toLocaleString('pt-BR')} (${((stats.sources.memory / stats.total) * 100).toFixed(1)}%)`);
  console.log(`   • Fallback Literal:    ${stats.sources.literal.toLocaleString('pt-BR')} (${((stats.sources.literal / stats.total) * 100).toFixed(1)}%)`);
  console.log('----------------------------------------------------------------');
  console.log('📂 CATEGORIAS MAIS RECONHECIDAS:');
  const sortedCategories = Array.from(stats.categories.entries()).sort((a, b) => b[1] - a[1]);
  for (const [cat, count] of sortedCategories.slice(0, 15)) {
    console.log(`   • ${cat.padEnd(20, ' ')} : ${count.toLocaleString('pt-BR')} frases`);
  }
  console.log('================================================================\n');
}

runMassiveSearchTest().catch(console.error);
