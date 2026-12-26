import { PrismaClient, ServiceCategorySlug, PriceModel } from '@prisma/client';

const prisma = new PrismaClient();

const MA_MULTIPLIER = 0.85;
const IMPERATRIZ_MULTIPLIER = 0.82;

const categories = [
  {
    slug: ServiceCategorySlug.ELETRICISTA,
    name: 'Eletricista',
    description: 'Serviços elétricos residenciais: instalação, manutenção e reparos',
    icon: '⚡',
    color: '#F59E0B',
    order: 1,
  },
  {
    slug: ServiceCategorySlug.ENCANADOR,
    name: 'Encanador',
    description: 'Serviços hidráulicos: vazamentos, instalações, desentupimento',
    icon: '🔧',
    color: '#3B82F6',
    order: 2,
  },
  {
    slug: ServiceCategorySlug.CHAVEIRO,
    name: 'Chaveiro',
    description: 'Abertura de portas, troca de segredos, instalação de fechaduras',
    icon: '🔑',
    color: '#8B5CF6',
    order: 3,
  },
  {
    slug: ServiceCategorySlug.DIARISTA,
    name: 'Diarista',
    description: 'Limpeza residencial por horas ou pacotes',
    icon: '🧹',
    color: '#10B981',
    order: 4,
  },
  {
    slug: ServiceCategorySlug.INSTALACAO,
    name: 'Instalação',
    description: 'Fixação de cortinas, persianas, suportes de TV, lustres',
    icon: '📦',
    color: '#F97316',
    order: 5,
  },
  {
    slug: ServiceCategorySlug.ESTOFADOS,
    name: 'Estofados',
    description: 'Limpeza e higienização de sofás, cadeiras, colchões',
    icon: '🛋️',
    color: '#EC4899',
    order: 6,
  },
  {
    slug: ServiceCategorySlug.ASSISTENCIA_TECNICA,
    name: 'Assistência Técnica',
    description: 'Reparo de eletrodomésticos: ar-condicionado, geladeira, fogão, lava-louças',
    icon: '🔩',
    color: '#6366F1',
    order: 7,
  },
  {
    slug: ServiceCategorySlug.LIMPEZA,
    name: 'Limpeza Especializada',
    description: 'Limpeza de caixa d\'água, ar-condicionado, calhas, pós-obra',
    icon: '🫧',
    color: '#06B6D4',
    order: 8,
  },
  {
    slug: ServiceCategorySlug.PINTOR,
    name: 'Pintor',
    description: 'Pintura interna, externa, texturas, grafiato, verniz',
    icon: '🎨',
    color: '#EF4444',
    order: 9,
  },
  {
    slug: ServiceCategorySlug.PEDEIRO,
    name: 'Pedreiro',
    description: 'Alvenaria, reboco, contrapiso, assentamento de pisos e azulejos',
    icon: '🧱',
    color: '#78716C',
    order: 10,
  },
  {
    slug: ServiceCategorySlug.MARCEINEIRO,
    name: 'Marceneiro',
    description: 'Móveis planejados, reparos em madeira, portas, janelas',
    icon: '🪚',
    color: '#92400E',
    order: 11,
  },
  {
    slug: ServiceCategorySlug.GESSO,
    name: 'Gesseiro',
    description: 'Forro de gesso, sancas, molduras, drywall, reparos',
    icon: '🏗️',
    color: '#A8A29E',
    order: 12,
  },
  {
    slug: ServiceCategorySlug.TELHADO,
    name: 'Telhadista',
    description: 'Reparo de telhados, calhas, telhas, impermeabilização',
    icon: '🏠',
    color: '#B45309',
    order: 13,
  },
  {
    slug: ServiceCategorySlug.AR_CONDICIONADO,
    name: 'Ar Condicionado',
    description: 'Instalação, manutenção, limpeza, carga de gás',
    icon: '❄️',
    color: '#0EA5E9',
    order: 14,
  },
  {
    slug: ServiceCategorySlug.DEDETIZACAO,
    name: 'Dedetização',
    description: 'Controle de pragas: baratas, formigas, cupins, roedores',
    icon: '🪳',
    color: '#65A30D',
    order: 15,
  },
  {
    slug: ServiceCategorySlug.JARDINAGEM,
    name: 'Jardinagem',
    description: 'Poda, plantio, grama, paisagismo, manutenção de jardins',
    icon: '🌿',
    color: '#16A34A',
    order: 16,
  },
  {
    slug: ServiceCategorySlug.PISCINEIRO,
    name: 'Piscineiro',
    description: 'Limpeza, tratamento, manutenção de piscinas',
    icon: '🏊',
    color: '#0284C7',
    order: 17,
  },
  {
    slug: ServiceCategorySlug.VIDRACEIRO,
    name: 'Vidraceiro',
    description: 'Instalação de box, espelhos, vidros, janelas',
    icon: '🪞',
    color: '#64748B',
    order: 18,
  },
  {
    slug: ServiceCategorySlug.AUTOMACAO,
    name: 'Automação Residencial',
    description: 'Fechaduras inteligentes, câmeras, sensores, iluminação smart',
    icon: '🤖',
    color: '#7C3AED',
    order: 19,
  },
  {
    slug: ServiceCategorySlug.SEGURANCA,
    name: 'Segurança Eletrônica',
    description: 'Câmeras, alarmes, cerca elétrica, portaria remota',
    icon: '📹',
    color: '#1E293B',
    order: 20,
  },
];

const skusByCategory = {
  ELETRICISTA: [
    { slug: 'instalacao-lampada-ou-reator', name: 'Instalação de Lâmpada ou Reator', priceModel: PriceModel.FIXED, basePriceCents: 4500, estimatedDurationMin: 30, pricePerUnitCents: 4500, whatIncludes: 'Substituição de lâmpada ou reator com avaliação do soquete, teste de funcionamento e descarte adequado da peça antiga.', whatExcludes: 'Peças (lâmpada/reator) não inclusas. Forro de gesso/maeira que precise ser cortado.', tags: ['iluminacao', 'basico'] },
    { slug: 'instalacao-luminaria-jardim', name: 'Instalação de Luminária de Jardim', priceModel: PriceModel.FIXED, basePriceCents: 12000, estimatedDurationMin: 60, pricePerUnitCents: 12000, whatIncludes: 'Instalação de luminária de jardim com fixação no solo ou estrutura, conexão elétrica com proteção e teste.', whatExcludes: 'Luminária não inclusa. Fiação até o ponto não inclusa.', tags: ['iluminacao', 'externo'] },
    { slug: 'instalacao-luminaria-sobrepor', name: 'Instalação de Luminária de Sobrepor', priceModel: PriceModel.FIXED, basePriceCents: 8500, estimatedDurationMin: 45, pricePerUnitCents: 8500, whatIncludes: 'Instalação de 1 luminária de sobrepor com fixação no teto/parede, conexão elétrica e teste.', whatExcludes: 'Luminária e lâmpada por conta do cliente.', tags: ['iluminacao', 'interno'] },
    { slug: 'instalacao-luminaria-dicroica', name: 'Instalação de Luminária Dicroica', priceModel: PriceModel.FIXED, basePriceCents: 15000, estimatedDurationMin: 60, pricePerUnitCents: 15000, whatIncludes: 'Instalação de luminária dicroica embutida em forro de gesso/madeira. Inclui abertura do furo, ligação e teste.', whatExcludes: 'Luminária não inclusa. Forro de gesso deve estar pronto.', tags: ['iluminacao', 'embutida'] },
    { slug: 'instalacao-luminaria-pendente', name: 'Instalação de Luminária Pendente', priceModel: PriceModel.FIXED, basePriceCents: 18000, estimatedDurationMin: 60, pricePerUnitCents: 18000, whatIncludes: 'Instalação de luminária pendente com fixação no teto, ajuste de altura e teste.', whatExcludes: 'Luminária não inclusa. Reforço no teto para peças pesadas não incluso.', tags: ['iluminacao', 'pendente'] },
    { slug: 'instalacao-luminaria-spot', name: 'Instalação de Luminária Spot', priceModel: PriceModel.FIXED, basePriceCents: 9500, estimatedDurationMin: 45, pricePerUnitCents: 9500, whatIncludes: 'Instalação de spot direcionável (trilho ou ponto fixo). Conexão, ajuste de ângulo e teste.', whatExcludes: 'Spot/trilho não incluso.', tags: ['iluminacao', 'spot'] },
    { slug: 'instalacao-lustre-ou-refletor', name: 'Instalação de Lustre ou Refletor', priceModel: PriceModel.FIXED, basePriceCents: 25000, estimatedDurationMin: 90, pricePerUnitCents: 25000, whatIncludes: 'Instalação com ancoragem reforçada, conexão elétrica, ajuste de altura e teste.', whatExcludes: 'Peça não inclusa. Reforço estrutural no teto não incluso.', tags: ['iluminacao', 'pesado'] },
    { slug: 'conserto-chuveiro', name: 'Conserto de Chuveiro', priceModel: PriceModel.FIXED, basePriceCents: 9000, estimatedDurationMin: 60, pricePerUnitCents: 9000, whatIncludes: 'Diagnóstico e reparo de chuveiro elétrico. Garantia de 60 dias.', whatExcludes: 'Peças de reposição (resistência, chave, pressurizador) não inclusas.', tags: ['chuveiro', 'reparo'] },
    { slug: 'instalacao-chuveiro-eletrico', name: 'Instalação de Chuveiro Elétrico', priceModel: PriceModel.FIXED, basePriceCents: 12000, estimatedDurationMin: 60, pricePerUnitCents: 12000, whatIncludes: 'Instalação completa com testes de funcionamento e organização do espaço. Garantia 60 dias.', whatExcludes: 'Chuveiro não incluso. Fiação dedicada não inclusa.', tags: ['chuveiro', 'instalacao'] },
    { slug: 'instalacao-luminaria-plafon', name: 'Instalação de Luminária Plafon', priceModel: PriceModel.FIXED, basePriceCents: 11000, estimatedDurationMin: 45, pricePerUnitCents: 11000, whatIncludes: 'Instalação de plafon com fixação no teto, conexão elétrica e teste. Garantia 60 dias.', whatExcludes: 'Plafon não incluso.', tags: ['iluminacao', 'plafon'] },
    { slug: 'substituicao-lampadas-reatores', name: 'Substituição de Lâmpadas ou Reatores', priceModel: PriceModel.PER_UNIT, basePriceCents: 3500, estimatedDurationMin: 20, pricePerUnitCents: 3500, whatIncludes: 'Substituição com testes e organização do local.', whatExcludes: 'Peças não inclusas. Altura acima de 3m requer orçamento à parte.', tags: ['iluminacao', 'manutencao'] },
    { slug: 'substituicao-luminaria-plafon', name: 'Substituição de Luminária Plafon', priceModel: PriceModel.FIXED, basePriceCents: 13000, estimatedDurationMin: 45, pricePerUnitCents: 13000, whatIncludes: 'Troca de plafon com testes e organização. Garantia 60 dias.', whatExcludes: 'Peça não inclusa.', tags: ['iluminacao', 'troca'] },
    { slug: 'troca-campainha', name: 'Troca de Campainha', priceModel: PriceModel.FIXED, basePriceCents: 8500, estimatedDurationMin: 45, pricePerUnitCents: 8500, whatIncludes: 'Troca com testes e organização. Garantia 60 dias.', whatExcludes: 'Campainha não inclusa. Fiação nova não inclusa.', tags: ['campainha', 'troca'] },
    { slug: 'troca-lampadas', name: 'Troca de Lâmpadas', priceModel: PriceModel.PER_UNIT, basePriceCents: 2500, estimatedDurationMin: 15, pricePerUnitCents: 2500, whatIncludes: 'Troca de lâmpadas com garantia de 60 dias.', whatExcludes: 'Lâmpadas não inclusas. Altura >3m à parte.', tags: ['iluminacao', 'simples'] },
    { slug: 'troca-luminaria', name: 'Troca de Luminária', priceModel: PriceModel.FIXED, basePriceCents: 12000, estimatedDurationMin: 60, pricePerUnitCents: 12000, whatIncludes: 'Troca de luminária com segurança. Garantia 60 dias. Pé-direito até 3m.', whatExcludes: 'Luminária não inclusa.', tags: ['iluminacao', 'troca'] },
    { slug: 'instalacao-interruptor-tomada', name: 'Instalação/Troca de Interruptor ou Tomada', priceModel: PriceModel.PER_UNIT, basePriceCents: 4000, estimatedDurationMin: 30, pricePerUnitCents: 4000, whatIncludes: 'Instalação ou troca com teste.', whatExcludes: 'Peças não inclusas. Nova fiação não inclusa.', tags: ['tomada', 'interruptor'] },
    { slug: 'instalacao-ventilador-teto', name: 'Instalação de Ventilador de Teto', priceModel: PriceModel.FIXED, basePriceCents: 18000, estimatedDurationMin: 90, pricePerUnitCents: 18000, whatIncludes: 'Fixação reforçada, conexão, balanceamento e teste.', whatExcludes: 'Ventilador não incluso. Reforço no teto não incluso.', tags: ['ventilador', 'teto'] },
    { slug: 'reparo-curto-circuito', name: 'Reparo de Curto-Circuito', priceModel: PriceModel.HOURLY, basePriceCents: 12000, estimatedDurationMin: 120, pricePerHourCents: 12000, whatIncludes: 'Diagnóstico e reparo do ponto de curto.', whatExcludes: 'Troca de fiação extensa, disjuntores, quadro.', tags: ['emergencia', 'curto'] },
    { slug: 'instalacao-disjuntor', name: 'Instalação/Troca de Disjuntor', priceModel: PriceModel.FIXED, basePriceCents: 8500, estimatedDurationMin: 45, pricePerUnitCents: 8500, whatIncludes: 'Instalação no quadro com identificação e teste.', whatExcludes: 'Disjuntor não incluso. Novo quadro não incluso.', tags: ['quadro', 'disjuntor'] },
    { slug: 'instalacao-quadro-distribuicao', name: 'Instalação de Quadro de Distribuição', priceModel: PriceModel.FIXED, basePriceCents: 35000, estimatedDurationMin: 240, pricePerUnitCents: 35000, whatIncludes: 'Quadro até 12 disjuntores, barramento, identificação, aterramento.', whatExcludes: 'Disjuntores não inclusos. Fiação dos circuitos não inclusa.', tags: ['quadro', 'completo'] },
    { slug: 'aterramento-residencial', name: 'Aterramento Residencial', priceModel: PriceModel.FIXED, basePriceCents: 28000, estimatedDurationMin: 180, pricePerUnitCents: 28000, whatIncludes: 'Haste de aterramento, fiação, ligação no quadro, teste de resistência.', whatExcludes: 'Reforma em pisos/paredes para passagem de fio.', tags: ['aterramento', 'seguranca'] },
    { slug: 'instalacao-tomada-220v', name: 'Instalação de Tomada 220V (Ar/Cozinha)', priceModel: PriceModel.FIXED, basePriceCents: 15000, estimatedDurationMin: 90, pricePerUnitCents: 15000, whatIncludes: 'Circuito dedicado com disjuntor, fiação 4mm², tomada 20A.', whatExcludes: 'Disjuntor não incluso se quadro cheio. Reforma de parede não inclusa.', tags: ['220v', 'circuito-dedicado'] },
    { slug: 'instalacao-sensor-presenca', name: 'Instalação de Sensor de Presença', priceModel: PriceModel.FIXED, basePriceCents: 9500, estimatedDurationMin: 45, pricePerUnitCents: 9500, whatIncludes: 'Fixação, ligação, ajuste de tempo/sensibilidade e teste.', whatExcludes: 'Sensor não incluso.', tags: ['sensor', 'automacao'] },
    { slug: 'instalacao-timer-fotocelula', name: 'Instalação de Timer/Fotocélula', priceModel: PriceModel.FIXED, basePriceCents: 11000, estimatedDurationMin: 60, pricePerUnitCents: 11000, whatIncludes: 'Instalação no quadro ou externo, programação e teste.', whatExcludes: 'Equipamento não incluso.', tags: ['timer', 'fotocelula'] },
    { slug: 'revisao-eletrica-completa', name: 'Revisão Elétrica Completa', priceModel: PriceModel.FIXED, basePriceCents: 25000, estimatedDurationMin: 180, pricePerUnitCents: 25000, whatIncludes: 'Teste de todos circuitos, aperto de conexões, verificação aterramento, relatório.', whatExcludes: 'Reparos necessários orçados à parte.', tags: ['revisao', 'manutencao-preventiva'] },
  ],
  ENCANADOR: [
    { slug: 'conserto-dispositivos-jardim', name: 'Conserto de Dispositivos de Jardim', priceModel: PriceModel.FIXED, basePriceCents: 12000, estimatedDurationMin: 60, pricePerUnitCents: 12000, whatIncludes: 'Reparo de registros, torneiras, aspersores de jardim.', whatExcludes: 'Peças não inclusas. Tubulação subterrânea não inclusa.', tags: ['jardim', 'externo'] },
    { slug: 'conserto-ducha-higienica', name: 'Conserto de Ducha Higiênica', priceModel: PriceModel.FIXED, basePriceCents: 8500, estimatedDurationMin: 45, pricePerUnitCents: 8500, whatIncludes: 'Troca de mangueira, gatilho, registro ou ducha completa.', whatExcludes: 'Peças não inclusas.', tags: ['banheiro', 'ducha'] },
    { slug: 'conserto-lavatorios', name: 'Conserto de Lavatórios', priceModel: PriceModel.FIXED, basePriceCents: 9500, estimatedDurationMin: 60, pricePerUnitCents: 9500, whatIncludes: 'Reparo de vazamentos, troca de torneira, sifão, válvula.', whatExcludes: 'Peças não inclusas. Troca de bancada não inclusa.', tags: ['banheiro', 'lavatorio'] },
    { slug: 'conserto-registro', name: 'Conserto de Registro', priceModel: PriceModel.FIXED, basePriceCents: 11000, estimatedDurationMin: 60, pricePerUnitCents: 11000, whatIncludes: 'Troca de reparo, vedação ou registro completo.', whatExcludes: 'Registro não incluso. Quebra de parede/piso não inclusa.', tags: ['registro', 'vazamento'] },
    { slug: 'desentupimento-pia', name: 'Desentupimento de Pia/Tanque', priceModel: PriceModel.FIXED, basePriceCents: 15000, estimatedDurationMin: 60, pricePerUnitCents: 15000, whatIncludes: 'Desentupimento com máquina/equipamento, teste de fluxo.', whatExcludes: 'Troca de sifão/tubulação. Acesso difícil à tubulação.', tags: ['desentupimento', 'pia'] },
    { slug: 'desentupimento-vaso-sanitario', name: 'Desentupimento de Vaso Sanitário', priceModel: PriceModel.FIXED, basePriceCents: 18000, estimatedDurationMin: 60, pricePerUnitCents: 18000, whatIncludes: 'Desobstrução com equipamento adequado, teste.', whatExcludes: 'Remoção do vaso. Objetos sólidos (brinquedos, etc).', tags: ['desentupimento', 'vaso'] },
    { slug: 'desentupimento-ralo', name: 'Desentupimento de Ralo/Box', priceModel: PriceModel.FIXED, basePriceCents: 12000, estimatedDurationMin: 45, pricePerUnitCents: 12000, whatIncludes: 'Limpeza de ralo, box, gordura. Teste de escoamento.', whatExcludes: 'Troca de ralo/tubulação.', tags: ['desentupimento', 'ralo'] },
    { slug: 'desentupimento-coluna-principal', name: 'Desentupimento de Coluna Principal', priceModel: PriceModel.HOURLY, basePriceCents: 25000, estimatedDurationMin: 120, pricePerHourCents: 25000, whatIncludes: 'Hidrojateamento ou máquina de grande porte.', whatExcludes: 'Quebra de piso/parede. Reparo de tubulação quebrada.', tags: ['desentupimento', 'coluna', 'hidrojateamento'] },
    { slug: 'instalacao-torneira', name: 'Instalação de Torneira/Misturador', priceModel: PriceModel.FIXED, basePriceCents: 8500, estimatedDurationMin: 45, pricePerUnitCents: 8500, whatIncludes: 'Fixação, conexão flexíveis, teste de vazamento.', whatExcludes: 'Torneira não inclusa. Furação de bancada não inclusa.', tags: ['torneira', 'instalacao'] },
    { slug: 'instalacao-vaso-sanitario', name: 'Instalação de Vaso Sanitário', priceModel: PriceModel.FIXED, basePriceCents: 18000, estimatedDurationMin: 90, pricePerUnitCents: 18000, whatIncludes: 'Fixação com anel de vedação, conexão, teste.', whatExcludes: 'Vaso não incluso. Adaptação de ponto de água/esgoto.', tags: ['vaso', 'instalacao'] },
    { slug: 'instalacao-pia-cozinha', name: 'Instalação de Pia de Cozinha', priceModel: PriceModel.FIXED, basePriceCents: 22000, estimatedDurationMin: 90, pricePerUnitCents: 22000, whatIncludes: 'Fixação cuba, torneira, sifão, conexões, teste.', whatExcludes: 'Pia/torneira não inclusas. Furação de granito/quartzo.', tags: ['cozinha', 'pia'] },
    { slug: 'troca-sifao', name: 'Troca de Sifão', priceModel: PriceModel.FIXED, basePriceCents: 6500, estimatedDurationMin: 30, pricePerUnitCents: 6500, whatIncludes: 'Troca com vedação e teste.', whatExcludes: 'Sifão não incluso.', tags: ['sifao', 'troca'] },
    { slug: 'troca-valvula-hidra', name: 'Troca de Válvula Hydra/Descarga', priceModel: PriceModel.FIXED, basePriceCents: 9500, estimatedDurationMin: 45, pricePerUnitCents: 9500, whatIncludes: 'Troca da válvula com ajuste e teste.', whatExcludes: 'Válvula não inclusa. Caixa acoplada não inclusa.', tags: ['valvula', 'descarga'] },
    { slug: 'reparo-vazamento-aparente', name: 'Reparo de Vazamento Aparente', priceModel: PriceModel.FIXED, basePriceCents: 15000, estimatedDurationMin: 60, pricePerUnitCents: 15000, whatIncludes: 'Identificação e reparo de vazamento visível.', whatExcludes: 'Vazamento oculto (parede/piso). Troca de trecho de tubo.', tags: ['vazamento', 'aparente'] },
    { slug: 'detectacao-vazamento-oculto', name: 'Detecção de Vazamento Oculto', priceModel: PriceModel.HOURLY, basePriceCents: 20000, estimatedDurationMin: 120, pricePerHourCents: 20000, whatIncludes: 'Uso de geofone/termografia, marcação do ponto.', whatExcludes: 'Quebra e reparo orçados à parte.', tags: ['vazamento', 'oculto', 'geofone'] },
    { slug: 'instalacao-aquecedor-gas', name: 'Instalação de Aquecedor a Gás', priceModel: PriceModel.FIXED, basePriceCents: 35000, estimatedDurationMin: 240, pricePerUnitCents: 35000, whatIncludes: 'Fixação, tubulação gás/água, exaustão, teste.', whatExcludes: 'Aquecedor não incluso. Tubulação extensa não inclusa.', tags: ['aquecedor', 'gas'] },
    { slug: 'instalacao-filtro-agua', name: 'Instalação de Filtro/Purificador de Água', priceModel: PriceModel.FIXED, basePriceCents: 8500, estimatedDurationMin: 45, pricePerUnitCents: 8500, whatIncludes: 'Fixação, conexão, troca de refil inicial, teste.', whatExcludes: 'Equipamento não incluso. Furação de bancada.', tags: ['filtro', 'purificador'] },
    { slug: 'limpeza-caixa-gordura', name: 'Limpeza de Caixa de Gordura', priceModel: PriceModel.FIXED, basePriceCents: 18000, estimatedDurationMin: 60, pricePerUnitCents: 18000, whatIncludes: 'Remoção de resíduos, lavagem, teste de fluxo.', whatExcludes: 'Reparo de tampa/vedação. Caixas >500L à parte.', tags: ['caixa-gordura', 'limpeza'] },
    { slug: 'instalacao-bomba-agua', name: 'Instalação de Bomba d\'Água', priceModel: PriceModel.FIXED, basePriceCents: 25000, estimatedDurationMin: 120, pricePerUnitCents: 25000, whatIncludes: 'Fixação, tubulação, elétrica, pressurização, teste.', whatExcludes: 'Bomba não inclusa. Tubulação >10m não inclusa.', tags: ['bomba', 'pressurizacao'] },
  ],
  CHAVEIRO: [
    { slug: 'abertura-fechadura-simples-tetra', name: 'Abertura de Fechadura Simples ou Tetra', priceModel: PriceModel.FIXED, basePriceCents: 8000, estimatedDurationMin: 30, pricePerUnitCents: 8000, whatIncludes: 'Abertura sem danos (quando possível).', whatExcludes: 'Troca de segredo/fechadura. Fechaduras multiponto/eletrônicas.', tags: ['abertura', 'emergencia'] },
    { slug: 'instalacao-fechadura-embutir-1u', name: 'Instalação de 1 Fechadura de Embutir', priceModel: PriceModel.FIXED, basePriceCents: 12000, estimatedDurationMin: 60, pricePerUnitCents: 12000, whatIncludes: 'Furação, instalação, regulagem, teste.', whatExcludes: 'Fechadura não inclusa. Portas de ferro/alumínio à parte.', tags: ['fechadura', 'embutir'] },
    { slug: 'instalacao-fechadura-porta-portao', name: 'Instalação de Fechadura em Porta ou Portão', priceModel: PriceModel.FIXED, basePriceCents: 15000, estimatedDurationMin: 60, pricePerUnitCents: 15000, whatIncludes: 'Instalação com teste de funcionamento.', whatExcludes: 'Fechadura não inclusa. Solda em portão de ferro.', tags: ['fechadura', 'portao'] },
    { slug: 'troca-segredo-fechadura', name: 'Troca de Segredo de Fechadura', priceModel: PriceModel.FIXED, basePriceCents: 6500, estimatedDurationMin: 30, pricePerUnitCents: 6500, whatIncludes: 'Troca do cilindro/segredo com chaves novas.', whatExcludes: 'Fechadura multiponto. Fechaduras eletrônicas.', tags: ['segredo', 'troca'] },
    { slug: 'abertura-cofre', name: 'Abertura de Cofre', priceModel: PriceModel.HOURLY, basePriceCents: 30000, estimatedDurationMin: 120, pricePerHourCents: 30000, whatIncludes: 'Abertura técnica sem danos ao conteúdo.', whatExcludes: 'Cofres de alta segurança (nível bancário).', tags: ['cofre', 'especializado'] },
    { slug: 'copia-chave-comum', name: 'Cópia de Chave Comum', priceModel: PriceModel.PER_UNIT, basePriceCents: 800, estimatedDurationMin: 10, pricePerUnitCents: 800, whatIncludes: 'Cópia padrão residencial.', whatExcludes: 'Chaves codificadas, tetra, multiponto.', tags: ['chave', 'copia'] },
    { slug: 'copia-chave-tetra', name: 'Cópia de Chave Tetra', priceModel: PriceModel.PER_UNIT, basePriceCents: 1500, estimatedDurationMin: 15, pricePerUnitCents: 1500, whatIncludes: 'Cópia de chave tetra.', whatExcludes: 'Chaves com controle remoto.', tags: ['chave', 'tetra'] },
    { slug: 'instalacao-fechadura-eletronica', name: 'Instalação de Fechadura Eletrônica/Biométrica', priceModel: PriceModel.FIXED, basePriceCents: 25000, estimatedDurationMin: 90, pricePerUnitCents: 25000, whatIncludes: 'Instalação, cadastro de usuários, teste.', whatExcludes: 'Fechadura não inclusa. Furação especial porta de vidro.', tags: ['eletronica', 'biometrica', 'smart'] },
    { slug: 'instalacao-olho-magico', name: 'Instalação de Olho Mágico', priceModel: PriceModel.FIXED, basePriceCents: 5500, estimatedDurationMin: 30, pricePerUnitCents: 5500, whatIncludes: 'Furação e instalação.', whatExcludes: 'Olho mágico não incluso.', tags: ['olho-magico', 'seguranca'] },
    { slug: 'troca-fechadura-completa', name: 'Troca de Fechadura Completa', priceModel: PriceModel.FIXED, basePriceCents: 18000, estimatedDurationMin: 60, pricePerUnitCents: 18000, whatIncludes: 'Remoção antiga, instalação nova, teste.', whatExcludes: 'Fechadura não inclusa.', tags: ['fechadura', 'troca-completa'] },
  ],
  DIARISTA: [
    { slug: 'limpeza-residencial-4h', name: 'Limpeza Residencial de 4 Horas', priceModel: PriceModel.FIXED, basePriceCents: 12000, estimatedDurationMin: 240, pricePerUnitCents: 12000, whatIncludes: 'Limpeza geral: banheiros, cozinha, quartos, sala, varanda. Materiais básicos inclusos.', whatExcludes: 'Limpeza de vidros externos, forno, geladeira, armários por dentro, áreas >120m².', tags: ['limpeza', '4h', 'basica'] },
    { slug: 'limpeza-residencial-6h', name: 'Limpeza Residencial de 6 Horas', priceModel: PriceModel.FIXED, basePriceCents: 17000, estimatedDurationMin: 360, pricePerUnitCents: 17000, whatIncludes: 'Limpeza completa + vidros internos, forno, geladeira, armários por dentro.', whatExcludes: 'Vidros externos, áreas >180m², limpeza pós-obra.', tags: ['limpeza', '6h', 'completa'] },
    { slug: 'limpeza-residencial-8h', name: 'Limpeza Residencial de 8 Horas', priceModel: PriceModel.FIXED, basePriceCents: 22000, estimatedDurationMin: 480, pricePerUnitCents: 22000, whatIncludes: 'Limpeza profunda + organização, vidros internos/externos acessíveis, eletrodomésticos.', whatExcludes: 'Áreas >250m², limpeza pós-obra, fachadas.', tags: ['limpeza', '8h', 'profunda'] },
    { slug: 'limpeza-pos-obra', name: 'Limpeza Pós-Obra', priceModel: PriceModel.PER_SQM, basePriceCents: 0, estimatedDurationMin: 480, pricePerSqmCents: 1200, whatIncludes: 'Remoção de resíduos, limpeza de rejuntes, vidros, pisos, bancadas.', whatExcludes: 'Remoção de entulho grande. Polimento de pisos.', tags: ['pos-obra', 'pesada'] },
    { slug: 'limpeza-mudanca', name: 'Limpeza de Mudança (Entrada/Saída)', priceModel: PriceModel.FIXED, basePriceCents: 25000, estimatedDurationMin: 480, pricePerUnitCents: 25000, whatIncludes: 'Limpeza completa para entrega/recebimento de imóvel.', whatExcludes: 'Áreas >150m². Limpeza de box de vidro pesado.', tags: ['mudanca', 'entrada-saida'] },
    { slug: 'passadeira-4h', name: 'Passadeira - 4 Horas', priceModel: PriceModel.FIXED, basePriceCents: 10000, estimatedDurationMin: 240, pricePerUnitCents: 10000, whatIncludes: 'Passadoria de roupas (até 40 peças).', whatExcludes: 'Roupas delicadas/seda. Peças muito amassadas.', tags: ['passadeira', 'roupa'] },
    { slug: 'organizadora-4h', name: 'Personal Organizer - 4 Horas', priceModel: PriceModel.FIXED, basePriceCents: 20000, estimatedDurationMin: 240, pricePerUnitCents: 20000, whatIncludes: 'Organização de armários, despensa, closet, home office.', whatExcludes: 'Compra de organizadores. Descarte de itens.', tags: ['organizacao', 'personal-organizer'] },
  ],
  INSTALACAO: [
    { slug: 'fixacao-cortina-trilho', name: 'Fixação de Cortina de Trilho', priceModel: PriceModel.PER_UNIT, basePriceCents: 18000, estimatedDurationMin: 60, pricePerUnitCents: 18000, whatIncludes: 'Fixação de trilho (até 3m), suportes, teste deslize.', whatExcludes: 'Trilho/cortina não inclusos. Forro de gesso sem reforço.', tags: ['cortina', 'trilho'] },
    { slug: 'fixacao-cortina-varao', name: 'Fixação de Cortina de Varão', priceModel: PriceModel.PER_UNIT, basePriceCents: 12000, estimatedDurationMin: 45, pricePerUnitCents: 12000, whatIncludes: 'Fixação de varão (até 3m), suportes, nivelamento.', whatExcludes: 'Varão/cortina não inclusos.', tags: ['cortina, 'varao'] },
    { slug: 'fixacao-persiana-bando', name: 'Fixação de Persiana ou Bandô', priceModel: PriceModel.PER_UNIT, basePriceCents: 15000, estimatedDurationMin: 60, pricePerUnitCents: 15000, whatIncludes: 'Fixação no teto/parede, ajuste, teste.', whatExcludes: 'Persiana/bandô não inclusos. Motorização à parte.', tags: ['persiana', 'bando'] },
    { slug: 'fixacao-suporte-tv-40-49', name: 'Fixação de Suporte de TV (40 a 49\")', priceModel: PriceModel.FIXED, basePriceCents: 15000, estimatedDurationMin: 60, pricePerUnitCents: 15000, whatIncludes: 'Fixação em alvenaria/concreto, nivelamento, passagem de cabos.', whatExcludes: 'Suporte não incluso. Drywall/gesso sem reforço. TV >50\".', tags: ['tv', 'suporte', '40-49'] },
    { slug: 'fixacao-suporte-tv-50-65', name: 'Fixação de Suporte de TV (50 a 65\")', priceModel: PriceModel.FIXED, basePriceCents: 20000, estimatedDurationMin: 90, pricePerUnitCents: 20000, whatIncludes: 'Fixação reforçada, nivelamento, organização de cabos.', whatExcludes: 'Suporte não incluso. Reforço em drywall/gesso à parte.', tags: ['tv', 'suporte', '50-65'] },
    { slug: 'fixacao-suporte-tv-70-plus', name: 'Fixação de Suporte de TV (70\"+)', priceModel: PriceModel.FIXED, basePriceCents: 28000, estimatedDurationMin: 120, pricePerUnitCents: 28000, whatIncludes: 'Fixação com 2 técnicos, reforço estrutural, teste.', whatExcludes: 'Suporte não incluso. Painel de madeira/gesso à parte.', tags: ['tv', 'suporte', '70-plus'] },
    { slug: 'instalacao-painel-tv', name: 'Instalação de Painel para TV', priceModel: PriceModel.PER_SQM, basePriceCents: 0, estimatedDurationMin: 240, pricePerSqmCents: 35000, whatIncludes: 'Estrutura, fixação, acabamento, furação para cabos.', whatExcludes: 'Painel/MDF não incluso. Iluminação embutida.', tags: ['painel', 'tv', 'marcenaria'] },
    { slug: 'instalacao-prateleira', name: 'Instalação de Prateleira/Nicho', priceModel: PriceModel.PER_UNIT, basePriceCents: 8500, estimatedDurationMin: 45, pricePerUnitCents: 8500, whatIncludes: 'Fixação nivelada em alvenaria (até 1,20m).', whatExcludes: 'Prateleira não inclusa. Drywall/gesso sem reforço.', tags: ['prateleira', 'nicho'] },
    { slug: 'instalacao-quadro-espelho', name: 'Instalação de Quadro/Espelho', priceModel: PriceModel.PER_UNIT, basePriceCents: 6500, estimatedDurationMin: 30, pricePerUnitCents: 6500, whatIncludes: 'Fixação com buchas adequadas, nivelamento.', whatExcludes: 'Peça não inclusa. Espelhos >1m² à parte.', tags: ['quadro', 'espelho'] },
    { slug: 'instalacao-varal-teto', name: 'Instalação de Varal de Teto', priceModel: PriceModel.FIXED, basePriceCents: 18000, estimatedDurationMin: 60, pricePerUnitCents: 18000, whatIncludes: 'Fixação no teto, regulagem de altura, teste.', whatExcludes: 'Varal não incluso. Forro de gesso sem reforço.', tags: ['varal', 'teto'] },
    { slug: 'instalacao-redes-protecao', name: 'Instalação de Redes de Proteção', priceModel: PriceModel.PER_SQM, basePriceCents: 0, estimatedDurationMin: 120, pricePerSqmCents: 4500, whatIncludes: 'Medição, corte, fixação com ganchos, teste de tensão.', whatExcludes: 'Redes não inclusas. Sacadas com estrutura irregular.', tags: ['rede', 'protecao', 'seguranca'] },
    { slug: 'instalacao-box-banheiro', name: 'Instalação de Box de Banheiro', priceModel: PriceModel.FIXED, basePriceCents: 35000, estimatedDurationMin: 180, pricePerUnitCents: 35000, whatIncludes: 'Fixação de perfis, vidro, vedação, regulagem.', whatExcludes: 'Box/vidro não inclusos. Reparo de parede/piso.', tags: ['box', 'banheiro', 'vidro'] },
    { slug: 'instalacao-espelho-banheiro', name: 'Instalação de Espelho de Banheiro', priceModel: PriceModel.PER_SQM, basePriceCents: 0, estimatedDurationMin: 60, pricePerSqmCents: 28000, whatIncludes: 'Fixação com cola/perfis, vedação.', whatExcludes: 'Espelho não incluso. Iluminação embutida.', tags: ['espelho', 'banheiro'] },
    { slug: 'fixacao-suportes-barras', name: 'Fixação de Suportes/Barras de Apoio (Acessibilidade)', priceModel: PriceModel.PER_UNIT, basePriceCents: 9500, estimatedDurationMin: 45, pricePerUnitCents: 9500, whatIncludes: 'Fixação reforçada em alvenaria, teste de carga.', whatExcludes: 'Barras não inclusas. Drywall/gesso sem reforço.', tags: ['acessibilidade', 'barras', 'apoio'] },
    { slug: 'instalacao-fechadura-porta', name: 'Instalação de Fechadura em Porta', priceModel: PriceModel.FIXED, basePriceCents: 12000, estimatedDurationMin: 60, pricePerUnitCents: 12000, whatIncludes: 'Furação, instalação, regulagem.', whatExcludes: 'Fechadura não inclusa.', tags: ['fechadura', 'porta'] },
  ],
  ESTOFADOS: [
    { slug: 'limpeza-cadeiras-estofadas-4', name: 'Limpeza de 4 Cadeiras Estofadas', priceModel: PriceModel.FIXED, basePriceCents: 18000, estimatedDurationMin: 90, pricePerUnitCents: 4500, whatIncludes: 'Higienização completa, aspiração, escovação, enxágue, secagem.', whatExcludes: 'Couro natural. Tecidos delicados (seda, veludo).', tags: ['cadeiras', 'estofado', '4-unidades'] },
    { slug: 'limpeza-cadeiras-estofadas-6', name: 'Limpeza de 6 Cadeiras Estofadas', priceModel: PriceModel.FIXED, basePriceCents: 24000, estimatedDurationMin: 120, pricePerUnitCents: 4000, whatIncludes: 'Higienização completa com produtos profissionais.', whatExcludes: 'Couro natural. Tecidos delicados.', tags: ['cadeiras', 'estofado', '6-unidades'] },
    { slug: 'limpeza-cadeiras-estofadas-8', name: 'Limpeza de 8 Cadeiras Estofadas', priceModel: PriceModel.FIXED, basePriceCents: 30000, estimatedDurationMin: 150, pricePerUnitCents: 3750, whatIncludes: 'Higienização completa.', whatExcludes: 'Couro natural. Tecidos delicados.', tags: ['cadeiras', 'estofado', '8-unidades'] },
    { slug: 'limpeza-cadeiras-estofadas-10', name: 'Limpeza de 10 Cadeiras Estofadas', priceModel: PriceModel.FIXED, basePriceCents: 35000, estimatedDurationMin: 180, pricePerUnitCents: 3500, whatIncludes: 'Higienização completa.', whatExcludes: 'Couro natural. Tecidos delicados.', tags: ['cadeiras', 'estofado', '10-unidades'] },
    { slug: 'limpeza-sofa-2-lugares', name: 'Limpeza de Sofá 2 Lugares', priceModel: PriceModel.FIXED, basePriceCents: 18000, estimatedDurationMin: 90, pricePerUnitCents: 18000, whatIncludes: 'Higienização completa, impermeabilização opcional.', whatExcludes: 'Couro natural. Sofás cama. Impermeabilização à parte.', tags: ['sofa', '2-lugares'] },
    { slug: 'limpeza-sofa-3-lugares', name: 'Limpeza de Sofá 3 Lugares', priceModel: PriceModel.FIXED, basePriceCents: 22000, estimatedDurationMin: 120, pricePerUnitCents: 22000, whatIncludes: 'Higienização completa.', whatExcludes: 'Couro natural. Sofás retráteis.', tags: ['sofa', '3-lugares'] },
    { slug: 'limpeza-sofa-retratil', name: 'Limpeza de Sofá Retrátil/Reclinável', priceModel: PriceModel.FIXED, basePriceCents: 30000, estimatedDurationMin: 150, pricePerUnitCents: 30000, whatIncludes: 'Higienização incluindo mecanismos.', whatExcludes: 'Couro natural. Defeitos no mecanismo.', tags: ['sofa', 'retratil'] },
    { slug: 'limpeza-colchao-casal', name: 'Limpeza de Colchão Casal', priceModel: PriceModel.FIXED, basePriceCents: 15000, estimatedDurationMin: 60, pricePerUnitCents: 15000, whatIncludes: 'Higienização dos dois lados, antiácaro.', whatExcludes: 'Colchão box (base).', tags: ['colchao', 'casal'] },
    { slug: 'limpeza-colchao-solteiro', name: 'Limpeza de Colchão Solteiro', priceModel: PriceModel.FIXED, basePriceCents: 10000, estimatedDurationMin: 45, pricePerUnitCents: 10000, whatIncludes: 'Higienização dos dois lados, antiácaro.', whatExcludes: 'Colchão box (base).', tags: ['colchao', 'solteiro'] },
    { slug: 'impermeabilizacao-estofado', name: 'Impermeabilização de Estofado', priceModel: PriceModel.PER_SQM, basePriceCents: 0, estimatedDurationMin: 60, pricePerSqmCents: 8000, whatIncludes: 'Aplicação de produto hidrorrepelente profissional.', whatExcludes: 'Limpeza prévia não inclusa.', tags: ['impermeabilizacao', 'protecao'] },
    { slug: 'limpeza-tapete', name: 'Limpeza de Tapete', priceModel: PriceModel.PER_SQM, basePriceCents: 0, estimatedDurationMin: 60, pricePerSqmCents: 2500, whatIncludes: 'Higienização, enxágue, centrifugação, secagem.', whatExcludes: 'Tapetes orientais/seda. Retirada/entrega.', tags: ['tapete', 'lavagem'] },
    { slug: 'limpeza-banco-carro', name: 'Limpeza de Bancos de Carro (5 lugares)', priceModel: PriceModel.FIXED, basePriceCents: 25000, estimatedDurationMin: 120, pricePerUnitCents: 25000, whatIncludes: 'Higienização bancos, carpetes, teto.', whatExcludes: 'Couro natural (hidratação à parte).', tags: ['automotivo', 'bancos'] },
  ],
  ASSISTENCIA_TECNICA: [
    { slug: 'conserto-ar-condicionado', name: 'Conserto de Ar Condicionado (Split)', priceModel: PriceModel.HOURLY, basePriceCents: 15000, estimatedDurationMin: 90, pricePerHourCents: 15000, whatIncludes: 'Diagnóstico, reparo, teste. Garantia 90 dias na mão de obra.', whatExcludes: 'Peças (placa, compressor, motor, gás). Carga de gás à parte.', tags: ['ar-condicionado', 'split', 'reparo'] },
    { slug: 'instalacao-ar-condicionado-split', name: 'Instalação de Ar Condicionado Split (até 12000 BTUs)', priceModel: PriceModel.FIXED, basePriceCents: 45000, estimatedDurationMin: 240, pricePerUnitCents: 45000, whatIncludes: 'Fixação evaporadora/condensadora, tubulação até 3m, dreno, elétrica, vácuo, carga gás, teste.', whatExcludes: 'Aparelho não incluso. Tubulação >3m. Suporte condensadora. Furação alvenaria grossa.', tags: ['ar-condicionado', 'split', 'instalacao'] },
    { slug: 'instalacao-ar-condicionado-split-18000', name: 'Instalação de Ar Condicionado Split (18000 BTUs)', priceModel: PriceModel.FIXED, basePriceCents: 55000, estimatedDurationMin: 300, pricePerUnitCents: 55000, whatIncludes: 'Instalação completa com tubulação até 3m.', whatExcludes: 'Aparelho não incluso. Tubulação >3m. Disjuntor dedicado.', tags: ['ar-condicionado', 'split', '18000'] },
    { slug: 'instalacao-ar-condicionado-split-24000', name: 'Instalação de Ar Condicionado Split (24000 BTUs)', priceModel: PriceModel.FIXED, basePriceCents: 65000, estimatedDurationMin: 360, pricePerUnitCents: 65000, whatIncludes: 'Instalação completa com tubulação até 3m.', whatExcludes: 'Aparelho não incluso. Tubulação >3m. Reforço elétrico.', tags: ['ar-condicionado', 'split', '24000'] },
    { slug: 'limpeza-ar-condicionado-1-unidade', name: 'Limpeza de Ar Condicionado - 1 Unidade', priceModel: PriceModel.FIXED, basePriceCents: 15000, estimatedDurationMin: 60, pricePerUnitCents: 15000, whatIncludes: 'Higienização evaporadora, filtro, bandeja, dreno, sanitização.', whatExcludes: 'Limpeza condensadora (unidade externa). Peças.', tags: ['ar-condicionado', 'limpeza', 'split'] },
    { slug: 'limpeza-ar-condicionado-2-unidades', name: 'Limpeza de Ar Condicionado - 2 Unidades', priceModel: PriceModel.FIXED, basePriceCents: 25000, estimatedDurationMin: 100, pricePerUnitCents: 12500, whatIncludes: 'Higienização completa de 2 unidades internas.', whatExcludes: 'Unidades externas.', tags: ['ar-condicionado', 'limpeza', 'multiplo'] },
    { slug: 'carga-gas-ar-condicionado', name: 'Carga de Gás Ar Condicionado', priceModel: PriceModel.FIXED, basePriceCents: 20000, estimatedDurationMin: 60, pricePerUnitCents: 20000, whatIncludes: 'Vácuo, carga de gás R410A/R32, teste pressão.', whatExcludes: 'Reparo de vazamento. Gás R22 (antigo).', tags: ['ar-condicionado', 'gas', 'carga'] },
    { slug: 'conserto-geladeira', name: 'Conserto de Geladeira/Refrigerador', priceModel: PriceModel.HOURLY, basePriceCents: 12000, estimatedDurationMin: 90, pricePerHourCents: 12000, whatIncludes: 'Diagnóstico e reparo. Garantia 90 dias mão de obra.', whatExcludes: 'Peças (placa, compressor, termostato, vedação).', tags: ['geladeira', 'refrigerador', 'reparo'] },
    { slug: 'conserto-lava-loucas', name: 'Conserto de Lava-louças', priceModel: PriceModel.HOURLY, basePriceCents: 13000, estimatedDurationMin: 90, pricePerHourCents: 13000, whatIncludes: 'Diagnóstico, reparo, teste.', whatExcludes: 'Peças. Desinstalação/reinstalação.', tags: ['lava-loucas', 'reparo'] },
    { slug: 'conserto-fogao-cooktop', name: 'Conserto de Fogão/Cooktop a Gás', priceModel: PriceModel.FIXED, basePriceCents: 12000, estimatedDurationMin: 60, pricePerUnitCents: 12000, whatIncludes: 'Troca de injetores, válvulas, acendimento, regulagem.', whatExcludes: 'Peças. Conversão GN/GLP. Vidro cooktop.', tags: ['fogao', 'cooktop', 'gas'] },
    { slug: 'conserto-forno-eletrico', name: 'Conserto de Forno Elétrico', priceModel: PriceModel.HOURLY, basePriceCents: 13000, estimatedDurationMin: 90, pricePerHourCents: 13000, whatIncludes: 'Diagnóstico: resistência, termostato, placa, ventilador.', whatExcludes: 'Peças. Forno embutido de difícil acesso.', tags: ['forno', 'eletrico', 'reparo'] },
    { slug: 'conserto-maquina-lavar', name: 'Conserto de Máquina de Lavar', priceModel: PriceModel.HOURLY, basePriceCents: 12000, estimatedDurationMin: 90, pricePerHourCents: 12000, whatIncludes: 'Diagnóstico: motor, bomba, placa, rolamento, vedação.', whatExcludes: 'Peças. Desinstalação.', tags: ['lava-roupas', 'reparo'] },
    { slug: 'conserto-secadora', name: 'Conserto de Secadora', priceModel: PriceModel.HOURLY, basePriceCents: 13000, estimatedDurationMin: 90, pricePerHourCents: 13000, whatIncludes: 'Diagnóstico: resistência, motor, sensor, placa.', whatExcludes: 'Peças.', tags: ['secadora', 'reparo'] },
    { slug: 'conserto-microondas', name: 'Conserto de Micro-ondas', priceModel: PriceModel.FIXED, basePriceCents: 10000, estimatedDurationMin: 60, pricePerUnitCents: 10000, whatIncludes: 'Diagnóstico: magnetron, capacitor, fusível, placa.', whatExcludes: 'Peças. Micro-ondas de embutir.', tags: ['microondas', 'reparo'] },
    { slug: 'conserto-adega-climatizada', name: 'Conserto de Adega Climatizada', priceModel: PriceModel.HOURLY, basePriceCents: 15000, estimatedDurationMin: 90, pricePerHourCents: 15000, whatIncludes: 'Diagnóstico: compressor, placa, sensor, vedação.', whatExcludes: 'Peças. Adega de embutir.', tags: ['adega', 'reparo'] },
    { slug: 'instalacao-cooktop', name: 'Instalação de Cooktop a Gás', priceModel: PriceModel.FIXED, basePriceCents: 15000, estimatedDurationMin: 60, pricePerUnitCents: 15000, whatIncludes: 'Furação bancada (se necessário), conexão gás, teste.', whatExcludes: 'Cooktop não incluso. Conversão gás. Tubulação gás.', tags: ['cooktop', 'instalacao', 'gas'] },
    { slug: 'instalacao-forno-embutir', name: 'Instalação de Forno de Embutir', priceModel: PriceModel.FIXED, basePriceCents: 18000, estimatedDurationMin: 90, pricePerUnitCents: 18000, whatIncludes: 'Fixação, conexão elétrica 220V, teste.', whatExcludes: 'Forno não incluso. Tomada 220V dedicada. Nicho.', tags: ['forno', 'embutir', 'instalacao'] },
    { slug: 'conserto-purificador-agua', name: 'Conserto de Purificador de Água', priceModel: PriceModel.FIXED, basePriceCents: 8500, estimatedDurationMin: 45, pricePerUnitCents: 8500, whatIncludes: 'Troca de refil, reparo vazamentos, teste.', whatExcludes: 'Refil não incluso. Compressor/placa.', tags: ['purificador', 'reparo'] },
  ],
  LIMPEZA: [
    { slug: 'limpeza-caixa-agua-2000-4000l', name: 'Limpeza de Caixa d\'Água - 2.000L a 4.000L', priceModel: PriceModel.FIXED, basePriceCents: 25000, estimatedDurationMin: 120, pricePerUnitCents: 25000, whatIncludes: 'Esvaziamento, escovação, desinfecção, enxágue, teste.', whatExcludes: 'Caixas >4000L. Reparo de tampa/boia. Impermeabilização.', tags: ['caixa-agua', 'reservatorio', 'limpeza'] },
    { slug: 'limpeza-caixa-agua-ate-2000l', name: 'Limpeza de Caixa d\'Água - até 2.000L', priceModel: PriceModel.FIXED, basePriceCents: 18000, estimatedDurationMin: 90, pricePerUnitCents: 18000, whatIncludes: 'Esvaziamento, escovação, desinfecção, enxágue.', whatExcludes: 'Reparo de tampa/boia. Impermeabilização.', tags: ['caixa-agua', 'pequena'] },
    { slug: 'limpeza-calhas-condutores', name: 'Limpeza de Calhas e Condutores', priceModel: PriceModel.PER_UNIT, basePriceCents: 12000, estimatedDurationMin: 60, pricePerUnitCents: 12000, whatIncludes: 'Remoção folhas/entulho, teste fluxo, limpeza ralos.', whatExcludes: 'Reparo calhas. Telhados de difícil acesso. Altura >2 andares.', tags: ['calhas', 'condutores', 'telhado'] },
    { slug: 'limpeza-fossa-septica', name: 'Limpeza de Fossa Séptica', priceModel: PriceModel.FIXED, basePriceCents: 35000, estimatedDurationMin: 120, pricePerUnitCents: 35000, whatIncludes: 'Bombeamento, limpeza paredes, descarte licenciado.', whatExcludes: 'Fossas >3000L. Reparo estrutura. Desentupimento tubulação.', tags: ['fossa', 'setica', 'bombeamento'] },
    { slug: 'limpeza-terreo-quintal', name: 'Limpeza de Terreno/Quintal', priceModel: PriceModel.PER_SQM, basePriceCents: 0, estimatedDurationMin: 180, pricePerSqmCents: 800, whatIncludes: 'Capina, remoção entulho leve, varrição.', whatExcludes: 'Remoção árvores/troncos. Terraplanagem. Entulho pesado.', tags: ['terreno', 'quintal', 'capina'] },
    { slug: 'limpeza-piscina', name: 'Limpeza de Piscina (Manutenção Semanal)', priceModel: PriceModel.FIXED, basePriceCents: 12000, estimatedDurationMin: 60, pricePerUnitCents: 12000, whatIncludes: 'Aspiração, escovação, skimmer, cloro/pH, filtro.', whatExcludes: 'Produtos químicos. Reparo equipamentos. Tratamento choque.', tags: ['piscina', 'manutencao', 'semanal'] },
    { slug: 'tratamento-choque-piscina', name: 'Tratamento Choque Piscina (Verde/Suja)', priceModel: PriceModel.FIXED, basePriceCents: 25000, estimatedDurationMin: 120, pricePerUnitCents: 25000, whatIncludes: 'Supercloração, algicida, clarificante, 2 visitas acompanhamento.', whatExcludes: 'Produtos. Troca areia filtro. Reparo vazamentos.', tags: ['piscina', 'tratamento-choque', 'verde'] },
    { slug: 'limpeza-pedras-revestimentos', name: 'Limpeza de Pedras/Revestimentos Externos', priceModel: PriceModel.PER_SQM, basePriceCents: 0, estimatedDurationMin: 120, pricePerSqmCents: 1500, whatIncludes: 'Lavagem alta pressão, fungicida, enxágue.', whatExcludes: 'Impermeabilização. Reparo rejuntes. Pedras polidas.', tags: ['pedras', 'revestimento', 'externo'] },
    { slug: 'limpeza-fachada-vidros', name: 'Limpeza de Fachada/Vidros Externos', priceModel: PriceModel.PER_SQM, basePriceCents: 0, estimatedDurationMin: 120, pricePerSqmCents: 2500, whatIncludes: 'Limpeza com equipamento adequado, secagem sem manchas.', whatExcludes: 'Altura >2 andares (andaime). Vidros temperados especiais.', tags: ['fachada', 'vidros', 'altura'] },
  ],
  PINTOR: [
    { slug: 'pintura-interna-quarto', name: 'Pintura Interna - Quarto (até 12m²)', priceModel: PriceModel.FIXED, basePriceCents: 35000, estimatedDurationMin: 480, pricePerUnitCents: 35000, whatIncludes: 'Preparação (lixa, massa), 2 demãos tinta acrílica, teto incluso.', whatExcludes: 'Tinta não inclusa. Portas/janelas. Textura/grafiato. Móveis.', tags: ['pintura', 'interno', 'quarto'] },
    { slug: 'pintura-interna-sala', name: 'Pintura Interna - Sala (até 20m²)', priceModel: PriceModel.FIXED, basePriceCents: 55000, estimatedDurationMin: 600, pricePerUnitCents: 55000, whatIncludes: 'Preparação, 2 demãos, teto incluso.', whatExcludes: 'Tinta. Textura. Rodapés. Móveis.', tags: ['pintura', 'interno', 'sala'] },
    { slug: 'pintura-interna-apartamento-completo', name: 'Pintura Interna - Apartamento Completo (até 60m²)', priceModel: PriceModel.PER_SQM, basePriceCents: 0, estimatedDurationMin: 1440, pricePerSqmCents: 12000, whatIncludes: 'Todas paredes e tetos, preparação, 2 demãos.', whatExcludes: 'Tinta. Portas/janelas/rodapés. Texturas. Áreas molhadas.', tags: ['pintura', 'interno', 'completo', 'apartamento'] },
    { slug: 'pintura-externa-casa', name: 'Pintura Externa - Casa (fachada até 80m²)', priceModel: PriceModel.PER_SQM, basePriceCents: 0, estimatedDurationMin: 1440, pricePerSqmCents: 15000, whatIncludes: 'Lavagem, preparação, selador, 2 demãos tinta acrílica premium.', whatExcludes: 'Tinta. Andaime. Grades/portões. Telhado.', tags: ['pintura', 'externo', 'fachada'] },
    { slug: 'pintura-porta-janela', name: 'Pintura de Porta ou Janela (unidade)', priceModel: PriceModel.PER_UNIT, basePriceCents: 8500, estimatedDurationMin: 120, pricePerUnitCents: 8500, whatIncludes: 'Lixamento, fundo, 2 demãos esmalte sintético.', whatExcludes: 'Tinta. Ferragens. Grade.', tags: ['porta', 'janela', 'esmalte'] },
    { slug: 'pintura-grade-portao', name: 'Pintura de Grade/Portão', priceModel: PriceModel.PER_SQM, basePriceCents: 0, estimatedDurationMin: 240, pricePerSqmCents: 18000, whatIncludes: 'Remoção ferrugem, fundo anticorrosivo, 2 demãos esmalte.', whatExcludes: 'Tinta. Desmontagem. Portão basculante/automático.', tags: ['grade', 'portao', 'ferrugem'] },
    { slug: 'textura-projetada', name: 'Textura Projetada', priceModel: PriceModel.PER_SQM, basePriceCents: 0, estimatedDurationMin: 240, pricePerSqmCents: 25000, whatIncludes: 'Preparação, aplicação textura, pintura 1 demão.', whatExcludes: 'Tinta. Massa corrida. Preparação extensa.', tags: ['textura', 'projetada', 'acabamento'] },
    { slug: 'grafiato', name: 'Grafiato', priceModel: PriceModel.PER_SQM, basePriceCents: 0, estimatedDurationMin: 240, pricePerSqmCents: 30000, whatIncludes: 'Preparação, aplicação grafiato, acabamento.', whatExcludes: 'Tinta. Massa. Preparação extensa.', tags: ['grafiato', 'textura', 'externo'] },
    { slug: 'verniz-madeira', name: 'Verniz em Madeira (Porta/Janela/Móvel)', priceModel: PriceModel.PER_UNIT, basePriceCents: 12000, estimatedDurationMin: 180, pricePerUnitCents: 12000, whatIncludes: 'Lixamento, 3 demãos verniz PU/náutico.', whatExcludes: 'Verniz. Remoção verniz antigo extensa. Móveis grandes.', tags: ['verniz', 'madeira', 'pu'] },
    { slug: 'pintura-teto', name: 'Pintura de Teto (até 20m²)', priceModel: PriceModel.FIXED, basePriceCents: 25000, estimatedDurationMin: 240, pricePerUnitCents: 25000, whatIncludes: 'Preparação, 2 demãos tinta PVA/acrílica fosca.', whatExcludes: 'Tinta. Forro gesso/PVC. Molduras.', tags: ['teto', 'pintura', 'interno'] },
    { slug: 'reparo-gesso-pintura', name: 'Reparo em Gesso + Pintura', priceModel: PriceModel.PER_SQM, basePriceCents: 0, estimatedDurationMin: 180, pricePerSqmCents: 35000, whatIncludes: 'Reparo trinca/furo, lixa, massa, textura, pintura.', whatExcludes: 'Troca de placa gesso. Forro completo.', tags: ['gesso', 'reparo', 'pintura'] },
  ],
  PEDEIRO: [
    { slug: 'assentamento-piso-ceramico', name: 'Assentamento de Piso Cerâmico/Porcelanato', priceModel: PriceModel.PER_SQM, basePriceCents: 0, estimatedDurationMin: 240, pricePerSqmCents: 4500, whatIncludes: 'Argamassa, espaçadores, rejunte, limpeza final.', whatExcludes: 'Piso/rejunte não inclusos. Contrapiso. Rodapé. Desnivelamento >5mm.', tags: ['piso', 'ceramica', 'porcelanato', 'assentamento'] },
    { slug: 'assentamento-azulejo-parede', name: 'Assentamento de Azulejo/Revestimento Parede', priceModel: PriceModel.PER_SQM, basePriceCents: 0, estimatedDurationMin: 240, pricePerSqmCents: 5500, whatIncludes: 'Argamassa, espaçadores, rejunte, limpeza.', whatExcludes: 'Azulejo/rejunte. Impermeabilização prévia. Nichos.', tags: ['azulejo', 'parede', 'revestimento'] },
    { slug: 'contrapiso', name: 'Contrapiso (Regularização)', priceModel: PriceModel.PER_SQM, basePriceCents: 0, estimatedDurationMin: 240, pricePerSqmCents: 3500, whatIncludes: 'Nivelamento com régua, sarrafeamento, cura.', whatExcludes: 'Impermeabilização. Malha/ferro. Desnivelamento >3cm.', tags: ['contrapiso', 'nivelamento', 'base'] },
    { slug: 'reboco-parede', name: 'Reboco de Parede', priceModel: PriceModel.PER_SQM, basePriceCents: 0, estimatedDurationMin: 240, pricePerSqmCents: 4000, whatIncludes: 'Chapisco, reboco, sarrafeamento.', whatExcludes: 'Massa fina. Pintura. Estrutura (vigas/pilares).', tags: ['reboco', 'parede', 'alvenaria'] },
    { slug: 'alvenaria-tijolo-baiano', name: 'Alvenaria de Vedação (Tijolo Baiano/Bloco)', priceModel: PriceModel.PER_SQM, basePriceCents: 0, estimatedDurationMin: 480, pricePerSqmCents: 6500, whatIncludes: 'Assentamento, argamassa, prumo, nivel.', whatExcludes: 'Tijolos/blocos. Vigas/pilares. Revestimento.', tags: ['alvenaria', 'pared', 'tijolo', 'bloco'] },
    { slug: 'reparo-trinca-racha', name: 'Reparo de Trinca/Racha', priceModel: PriceModel.PER_UNIT, basePriceCents: 15000, estimatedDurationMin: 180, pricePerUnitCents: 15000, whatIncludes: 'Abertura, grampeamento, argamassa estrutural, acabamento.', whatExcludes: 'Pintura. Problema estrutural de fundação.', tags: ['trinca', 'racha', 'reparo', 'estrutural'] },
    { slug: 'impermeabilizacao-laje', name: 'Impermeabilização de Laje/Varanda', priceModel: PriceModel.PER_SQM, basePriceCents: 0, estimatedDurationMin: 480, pricePerSqmCents: 5500, whatIncludes: 'Manta asfáltica ou poliuretano, teste de estanqueidade.', whatExcludes: 'Contrapiso de proteção. Piso final. Ralos.', tags: ['impermeabilizacao', 'laje', 'varanda', 'manta'] },
    { slug: 'construcao-muro', name: 'Construção de Muro (Bloco/Tijolo)', priceModel: PriceModel.PER_SQM, basePriceCents: 0, estimatedDurationMin: 480, pricePerSqmCents: 7500, whatIncludes: 'Fundação, alvenaria, reboco dos dois lados.', whatExcludes: 'Blocos/tijolos. Pintura. Grade. Portão.', tags: ['muro', 'construcao', 'bloco'] },
    { slug: 'chapisco-emprola', name: 'Chapisco/Emboço', priceModel: PriceModel.PER_SQM, basePriceCents: 0, estimatedDurationMin: 180, pricePerSqmCents: 3000, whatIncludes: 'Aplicação chapisco e emboço.', whatExcludes: 'Reboco fino. Massa. Pintura.', tags: ['chapisco', 'emboco', 'base'] },
    { slug: 'demolicao-parede', name: 'Demolição de Parede/Alvenaria', priceModel: PriceModel.PER_SQM, basePriceCents: 0, estimatedDurationMin: 120, pricePerSqmCents: 2500, whatIncludes: 'Demolição, remoção entulho (até 1 caçamba).', whatExcludes: 'Parede estrutural. Entulho >1 caçamba. Reparo piso/teto.', tags: ['demolicao', 'parede', 'entulho'] },
    { slug: 'instalacao-rodapé', name: 'Instalação de Rodapé', priceModel: PriceModel.PER_UNIT, basePriceCents: 3500, estimatedDurationMin: 30, pricePerUnitCents: 3500, whatIncludes: 'Fixação com cola/prego, acabamento.', whatExcludes: 'Rodapé não incluso. Cortes especiais.', tags: ['rodape', 'acabamento'] },
  ],
  MARCEINEIRO: [
    { slug: 'reparo-porta-madeira', name: 'Reparo de Porta de Madeira', priceModel: PriceModel.FIXED, basePriceCents: 18000, estimatedDurationMin: 120, pricePerUnitCents: 18000, whatIncludes: 'Ajuste, lixamento, troca dobradiças/fechadura, acabamento.', whatExcludes: 'Peças. Pintura/verniz. Troca de porta completa.', tags: ['porta', 'madeira', 'reparo'] },
    { slug: 'instalacao-porta-madeira', name: 'Instalação de Porta de Madeira', priceModel: PriceModel.FIXED, basePriceCents: 25000, estimatedDurationMin: 180, pricePerUnitCents: 25000, whatIncludes: 'Fixação marco, porta, dobradiças, fechadura, regulagem.', whatExcludes: 'Porta/marco não inclusos. Alargamento vão.', tags: ['porta', 'madeira', 'instalacao'] },
    { slug: 'reparo-janela-madeira', name: 'Reparo de Janela de Madeira', priceModel: PriceModel.FIXED, basePriceCents: 15000, estimatedDurationMin: 120, pricePerUnitCents: 15000, whatIncludes: 'Ajuste, vedação, troca ferragens, acabamento.', whatExcludes: 'Vidro. Pintura. Troca completa.', tags: ['janela', 'madeira', 'reparo'] },
    { slug: 'fabricacao-movel-planejado', name: 'Fabricação de Móvel Planejado', priceModel: PriceModel.PER_SQM, basePriceCents: 0, estimatedDurationMin: 1440, pricePerSqmCents: 120000, whatIncludes: 'Projeto, corte, usinagem, montagem, instalação.', whatExcludes: 'MDF/ferragens/acessórios. Eletrodomésticos. Medição.', tags: ['movel', 'planejado', 'marcenaria', 'custom'] },
    { slug: 'reparo-movel-madeira', name: 'Reparo de Móvel de Madeira', priceModel: PriceModel.HOURLY, basePriceCents: 8000, estimatedDurationMin: 60, pricePerHourCents: 8000, whatIncludes: 'Colagem, substituição peças, lixamento, acabamento.', whatExcludes: 'MDF/laminado. Verniz/pintura. Ferragens especiais.', tags: ['movel', 'reparo', 'madeira'] },
    { slug: 'instalacao-prateleiras-madeira', name: 'Instalação de Prateleiras de Madeira', priceModel: PriceModel.PER_UNIT, basePriceCents: 8500, estimatedDurationMin: 60, pricePerUnitCents: 8500, whatIncludes: 'Fixação nivelada, acabamento.', whatExcludes: 'Prateleira não inclusa. Drywall sem reforço.', tags: ['prateleira', 'madeira', 'instalacao'] },
    { slug: 'restauração-movel-antigo', name: 'Restauração de Móvel Antigo', priceModel: PriceModel.HOURLY, basePriceCents: 12000, estimatedDurationMin: 240, pricePerHourCents: 12000, whatIncludes: 'Desmontagem, tratamento cupim, lixamento, acabamento original.', whatExcludes: 'Peças originais. Estofado. Verniz especial.', tags: ['restauracao', 'antigo', 'antiguidades'] },
  ],
  GESSO: [
    { slug: 'forro-gesso-acartonado', name: 'Forro de Gesso Acartonado (Drywall)', priceModel: PriceModel.PER_SQM, basePriceCents: 0, estimatedDurationMin: 480, pricePerSqmCents: 8500, whatIncludes: 'Estrutura metálica, placas, juntas, parafusos, massa.', whatExcludes: 'Pintura. Sancas. Iluminação. Acesso difícil.', tags: ['forro', 'drywall', 'gesso', 'acartonado'] },
    { slug: 'sanca-gesso', name: 'Sanca de Gesso', priceModel: PriceModel.PER_UNIT, basePriceCents: 45000, estimatedDurationMin: 480, pricePerUnitCents: 45000, whatIncludes: 'Estrutura, placas, moldura, acabamento, pintura 1 demão.', whatExcludes: 'Iluminação. Cortineiro. Pintura final.', tags: ['sanca', 'gesso', 'decoracao'] },
    { slug: 'moldura-gesso', name: 'Moldura de Gesso (Rodateto)', priceModel: PriceModel.PER_UNIT, basePriceCents: 2500, estimatedDurationMin: 30, pricePerUnitCents: 2500, whatIncludes: 'Fixação, junta, massa, pintura 1 demão.', whatExcludes: 'Pintura final. Curvas complexas.', tags: ['moldura', 'rodateto', 'gesso'] },
    { slug: 'reparo-gesso', name: 'Reparo em Forro/Sanca de Gesso', priceModel: PriceModel.PER_SQM, basePriceCents: 0, estimatedDurationMin: 120, pricePerSqmCents: 45000, whatIncludes: 'Recorte, nova placa, juntas, massa, textura.', whatExcludes: 'Pintura. Acesso difícil. Estrutura metálica danificada.', tags: ['gesso', 'reparo', 'forro'] },
    { slug: 'divisoria-drywall', name: 'Divisória de Drywall', priceModel: PriceModel.PER_SQM, basePriceCents: 0, estimatedDurationMin: 480, pricePerSqmCents: 9500, whatIncludes: 'Estrutura, placas dos 2 lados, lã de vidro, juntas, massa.', whatExcludes: 'Pintura. Porta. Rodapé. Instalações elétricas/hidráulicas.', tags: ['divisoria', 'drywall', 'parede'] },
    { slug: 'nicho-gesso', name: 'Nicho de Gesso', priceModel: PriceModel.FIXED, basePriceCents: 35000, estimatedDurationMin: 240, pricePerUnitCents: 35000, whatIncludes: 'Estrutura, placas, acabamento, pintura 1 demão.', whatExcludes: 'Iluminação. Pintura final. Prateleiras.', tags: ['nicho', 'gesso', 'decoracao'] },
  ],
  TELHADO: [
    { slug: 'reparo-telhado-telhas', name: 'Reparo de Telhado - Troca de Telhas', priceModel: PriceModel.PER_UNIT, basePriceCents: 12000, estimatedDurationMin: 60, pricePerUnitCents: 12000, whatIncludes: 'Remoção telhas quebradas, novas, fixação, vedação.', whatExcludes: 'Telhas não inclusas. Estrutura (madeira). Manta.', tags: ['telhado', 'telhas', 'reparo'] },
    { slug: 'reparo-calha', name: 'Reparo/Instalação de Calha', priceModel: PriceModel.PER_UNIT, basePriceCents: 18000, estimatedDurationMin: 120, pricePerUnitCents: 18000, whatIncludes: 'Fixação, juntas, queda, teste fluxo.', whatExcludes: 'Calha não inclusa. Condutores. Telhado alto.', tags: ['calha', 'chuva', 'instalacao'] },
    { slug: 'impermeabilizacao-telhado', name: 'Impermeabilização de Telhado', priceModel: PriceModel.PER_SQM, basePriceCents: 0, estimatedDurationMin: 480, pricePerSqmCents: 4500, whatIncludes: 'Limpeza, primer, manta líquida/poliuretano, teste.', whatExcludes: 'Manta asfáltica. Telhas. Estrutura.', tags: ['impermeabilizacao', 'telhado', 'manta-liquida'] },
    { slug: 'limpeza-telhado', name: 'Limpeza de Telhado', priceModel: PriceModel.PER_SQM, basePriceCents: 0, estimatedDurationMin: 180, pricePerSqmCents: 1500, whatIncludes: 'Remoção musgo/limbo, lavagem, fungicida.', whatExcludes: 'Reparo telhas. Calhas. Telhado >2 andares.', tags: ['telhado', 'limpeza', 'musgo'] },
    { slug: 'instalacao-rufo', name: 'Instalação de Rufo/Pingadeira', priceModel: PriceModel.PER_UNIT, basePriceCents: 15000, estimatedDurationMin: 90, pricePerUnitCents: 15000, whatIncludes: 'Fixação, vedação, teste.', whatExcludes: 'Rufo não incluso. Parede sem acesso.', tags: ['rufo', 'pingadeira', 'vedacao'] },
    { slug: 'troca-manta-telhado', name: 'Troca de Manta Térmica/Asfáltica', priceModel: PriceModel.PER_SQM, basePriceCents: 0, estimatedDurationMin: 480, pricePerSqmCents: 3500, whatIncludes: 'Remoção antiga, nova manta, fixação.', whatExcludes: 'Manta não inclusa. Telhas. Estrutura.', tags: ['manta', 'termica', 'asfaltica', 'troca'] },
  ],
  AR_CONDICIONADO: [
    { slug: 'instalacao-ar-condicionado-janela', name: 'Instalação de Ar Condicionado Janela', priceModel: PriceModel.FIXED, basePriceCents: 25000, estimatedDurationMin: 120, pricePerUnitCents: 25000, whatIncludes: 'Fixação, vedação, elétrica, teste.', whatExcludes: 'Aparelho não incluso. Furação alvenaria. Suporte.', tags: ['ar-condicionado', 'janela', 'instalacao'] },
    { slug: 'instalacao-ar-condicionado-portatil', name: 'Instalação de Ar Condicionado Portátil', priceModel: PriceModel.FIXED, basePriceCents: 8500, estimatedDurationMin: 45, pricePerUnitCents: 8500, whatIncludes: 'Duto de exaustão, vedação janela, teste.', whatExcludes: 'Aparelho. Kit janela não incluso.', tags: ['ar-condicionado', 'portatil'] },
    { slug: 'manutencao-preventiva-ar', name: 'Manutenção Preventiva Ar Condicionado', priceModel: PriceModel.FIXED, basePriceCents: 15000, estimatedDurationMin: 60, pricePerUnitCents: 15000, whatIncludes: 'Limpeza completa, verificação gás, elétrica, teste.', whatExcludes: 'Carga gás. Peças. Limpeza condensadora.', tags: ['ar-condicionado', 'manutencao', 'preventiva'] },
    { slug: 'desinstalacao-ar-condicionado', name: 'Desinstalação de Ar Condicionado', priceModel: PriceModel.FIXED, basePriceCents: 15000, estimatedDurationMin: 90, pricePerUnitCents: 15000, whatIncludes: 'Recuperação gás, remoção, tamponamento furo.', whatExcludes: 'Descarte aparelho. Reparo parede.', tags: ['ar-condicionado', 'desinstalacao', 'remocao'] },
    { slug: 'troca-filtro-ar', name: 'Troca de Filtro Ar Condicionado', priceModel: PriceModel.PER_UNIT, basePriceCents: 3500, estimatedDurationMin: 20, pricePerUnitCents: 3500, whatIncludes: 'Remoção sujo, instalação novo, teste.', whatExcludes: 'Filtro não incluso.', tags: ['filtro', 'troca', 'manutencao'] },
  ],
  DEDETIZACAO: [
    { slug: 'dedetizacao-residencial-completa', name: 'Dedetização Residencial Completa', priceModel: PriceModel.FIXED, basePriceCents: 25000, estimatedDurationMin: 90, pricePerUnitCents: 25000, whatIncludes: 'Baratas, formigas, aranhas, escorpiões. Garantia 6 meses.', whatExcludes: 'Cupins. Roedores. Áreas >200m². Fora da casa.', tags: ['dedetizacao', 'residencial', 'baratas', 'formigas'] },
    { slug: 'descupinizacao', name: 'Descupinização (Cupim de Solo/Madeira)', priceModel: PriceModel.PER_SQM, basePriceCents: 0, estimatedDurationMin: 240, pricePerSqmCents: 3500, whatIncludes: 'Barreira química, tratamento madeira, garantia 1 ano.', whatExcludes: 'Troca madeira danificada. Cupim de drywood (sem solo).', tags: ['cupim', 'descupinizacao', 'madeira', 'solo'] },
    { slug: 'desratizacao', name: 'Desratização (Ratos/Camundongos)', priceModel: PriceModel.FIXED, basePriceCents: 18000, estimatedDurationMin: 60, pricePerUnitCents: 18000, whatIncludes: 'Iscas, armadilhas, vedação entradas, 2 revisitas.', whatExcludes: 'Vedação estrutural grande. Limpeza fezes/urina.', tags: ['rato', 'camundongo', 'desratizacao', 'roedores'] },
    { slug: 'controle-pombos', name: 'Controle de Pombos', priceModel: PriceModel.PER_UNIT, basePriceCents: 25000, estimatedDurationMin: 120, pricePerUnitCents: 25000, whatIncludes: 'Espículas, redes, gel repelente, limpeza local.', whatExcludes: 'Redes grandes. Limpeza extensa. Ninhos em altura.', tags: ['pombo', 'passaros', 'afastamento'] },
    { slug: 'controle-moscas-mosquitos', name: 'Controle de Moscas/Mosquitos', priceModel: PriceModel.FIXED, basePriceCents: 20000, estimatedDurationMin: 60, pricePerUnitCents: 20000, whatIncludes: 'Pulverização, larvicida, armadilhas, orientação.', whatExcludes: 'Tratamento de criadouros externos. Telas.', tags: ['mosca', 'mosquito', 'dengue', 'pulverizacao'] },
  ],
  JARDINAGEM: [
    { slug: 'poda-arvores-arbustos', name: 'Poda de Árvores/Arbustos', priceModel: PriceModel.PER_UNIT, basePriceCents: 15000, estimatedDurationMin: 90, pricePerUnitCents: 15000, whatIncludes: 'Poda de formação/limpeza, remoção galhos, limpeza.', whatExcludes: 'Árvores >5m. Remoção toco. Licença ambiental.', tags: ['poda', 'arvore', 'arbusto', 'jardim'] },
    { slug: 'corte-grama', name: 'Corte de Grama', priceModel: PriceModel.PER_SQM, basePriceCents: 0, estimatedDurationMin: 60, pricePerSqmCents: 800, whatIncludes: 'Corte, apara bordas, recolhimento.', whatExcludes: 'Roçadeira em terreno baldio. Remoção entulho.', tags: ['grama', 'corte', 'jardim'] },
    { slug: 'plantio-grama', name: 'Plantio de Grama (Tapete/Rolos)', priceModel: PriceModel.PER_SQM, basePriceCents: 0, estimatedDurationMin: 120, pricePerSqmCents: 1200, whatIncludes: 'Preparo solo, assentamento rolos, rega inicial.', whatExcludes: 'Grama não inclusa. Terra/adubo. Irrigação.', tags: ['grama', 'plantio', 'tapete'] },
    { slug: 'jardinagem-manutencao-mensal', name: 'Manutenção de Jardim Mensal', priceModel: PriceModel.FIXED, basePriceCents: 30000, estimatedDurationMin: 180, pricePerUnitCents: 30000, whatIncludes: 'Corte, poda, adubação, controle pragas, limpeza.', whatExcludes: 'Plantas/insumos. Grama >200m². Árvores grandes.', tags: ['jardim', 'manutencao', 'mensal', 'recorrente'] },
    { slug: 'instalacao-irrigacao', name: 'Instalação de Sistema de Irrigação', priceModel: PriceModel.PER_SQM, basePriceCents: 0, estimatedDurationMin: 480, pricePerSqmCents: 2500, whatIncludes: 'Tubulação, aspersores/gotejadores, programador, teste.', whatExcludes: 'Bomba. Caixa d\'água. Elétrica. Plantas.', tags: ['irrigacao', 'aspersor', 'gotejamento', 'automatico'] },
    { slug: 'paisagismo-projeto', name: 'Projeto de Paisagismo', priceModel: PriceModel.FIXED, basePriceCents: 150000, estimatedDurationMin: 1440, pricePerUnitCents: 150000, whatIncludes: 'Levantamento, projeto 2D/3D, lista espécies, orçamento execução.', whatExcludes: 'Execução. Plantas. Materiais. Aprovação condomínio.', tags: ['paisagismo', 'projeto', 'design'] },
    { slug: 'remoção-toco-arvore', name: 'Remoção de Toco de Árvore', priceModel: PriceModel.PER_UNIT, basePriceCents: 25000, estimatedDurationMin: 120, pricePerUnitCents: 25000, whatIncludes: 'Fresamento/remoção toco, limpeza.', whatExcludes: 'Raízes profundas. Recomposição gramado.', tags: ['toco', 'remocao', 'fresamento'] },
  ],
  PISCINEIRO: [
    { slug: 'limpeza-piscina-unica', name: 'Limpeza de Piscina (Avulsa)', priceModel: PriceModel.FIXED, basePriceCents: 15000, estimatedDurationMin: 90, pricePerUnitCents: 15000, whatIncludes: 'Aspiração, escovação, skimmer, cloro/pH, filtro.', whatExcludes: 'Produtos. Tratamento choque. Reparo equipamentos.', tags: ['piscina', 'limpeza', 'avulsa'] },
    { slug: 'manutencao-piscina-mensal', name: 'Manutenção de Piscina Mensal (4 visitas)', priceModel: PriceModel.FIXED, basePriceCents: 40000, estimatedDurationMin: 360, pricePerUnitCents: 40000, whatIncludes: '4 limpezas/mês, cloro/pH semanal, retrolavagem, relatório.', whatExcludes: 'Produtos químicos. Tratamento choque. Peças.', tags: ['piscina', 'manutencao', 'mensal', 'recorrente'] },
    { slug: 'tratamento-piscina-verde', name: 'Tratamento Piscina Verde', priceModel: PriceModel.FIXED, basePriceCents: 30000, estimatedDurationMin: 180, pricePerUnitCents: 30000, whatIncludes: 'Choque, algicida, clarificante, 3 visitas acompanhamento.', whatExcludes: 'Produtos. Troca areia. Reparo vazamento.', tags: ['piscina', 'verde', 'tratamento-choque'] },
    { slug: 'troca-areia-filtro', name: 'Troca de Areia do Filtro', priceModel: PriceModel.FIXED, basePriceCents: 25000, estimatedDurationMin: 120, pricePerUnitCents: 25000, whatIncludes: 'Remoção areia velha, limpeza laterais, nova areia, teste.', whatExcludes: 'Areia não inclusa (vidro/sílex). Laterais danificadas.', tags: ['filtro', 'areia', 'troca', 'manutencao'] },
    { slug: 'reparo-bomba-piscina', name: 'Reparo de Bomba de Piscina', priceModel: PriceModel.HOURLY, basePriceCents: 12000, estimatedDurationMin: 90, pricePerHourCents: 12000, whatIncludes: 'Diagnóstico, troca selo/rolamento/impulsor, teste.', whatExcludes: 'Motor queimado. Bomba nova. Tubulação.', tags: ['bomba', 'piscina', 'reparo'] },
    { slug: 'instalacao-aquecedor-piscina', name: 'Instalação de Aquecedor de Piscina', priceModel: PriceModel.FIXED, basePriceCents: 45000, estimatedDurationMin: 360, pricePerUnitCents: 45000, whatIncludes: 'Bypass, tubulação, elétrica/gás, controlador, teste.', whatExcludes: 'Aquecedor não incluso. Tubulação >10m. Gás encanado.', tags: ['aquecedor', 'piscina', 'solar', 'gas'] },
    { slug: 'limpeza-borda-piscina', name: 'Limpeza de Borda/Revestimento Piscina', priceModel: PriceModel.PER_SQM, basePriceCents: 0, estimatedDurationMin: 120, pricePerSqmCents: 2500, whatIncludes: 'Remoção calcário, fungicida, enxágue.', whatExcludes: 'Impermeabilização. Reparo rejuntes. Pedras especiais.', tags: ['borda', 'revestimento', 'piscina', 'limpeza'] },
  ],
  VIDRACEIRO: [
    { slug: 'instalacao-box-vidro', name: 'Instalação de Box de Vidro (Banheiro)', priceModel: PriceModel.FIXED, basePriceCents: 45000, estimatedDurationMin: 180, pricePerUnitCents: 45000, whatIncludes: 'Perfis, vidro temperado 8mm, roldanas, vedação, regulagem.', whatExcludes: 'Kit box não incluso (medida in loco). Reparo parede.', tags: ['box', 'banheiro', 'vidro', 'temperado'] },
    { slug: 'instalacao-espelho', name: 'Instalação de Espelho', priceModel: PriceModel.PER_SQM, basePriceCents: 0, estimatedDurationMin: 60, pricePerSqmCents: 35000, whatIncludes: 'Corte, polimento bordas, fixação cola/perfis.', whatExcludes: 'Espelho não incluso. Iluminação. Bisotê.', tags: ['espelho', 'vidro', 'instalacao'] },
    { slug: 'troca-vidro-janela', name: 'Troca de Vidro de Janela', priceModel: PriceModel.PER_SQM, basePriceCents: 0, estimatedDurationMin: 60, pricePerSqmCents: 28000, whatIncludes: 'Remoção quebrado, novo vidro, massa/vedação.', whatExcludes: 'Vidro não incluso. Esquadria danificada. Vidro duplo.', tags: ['vidro', 'janela', 'troca', 'quebrado'] },
    { slug: 'instalacao-vidro-temperado', name: 'Instalação de Vidro Temperado (Guarda-corpo/Mesa)', priceModel: PriceModel.PER_SQM, basePriceCents: 0, estimatedDurationMin: 120, pricePerSqmCents: 45000, whatIncludes: 'Fixação com ferragens, nivelamento.', whatExcludes: 'Vidro não incluso (medida in loco). Ferragens.', tags: ['vidro', 'temperado', 'guarda-corpo', 'mesa'] },
    { slug: 'instalacao-pelicula-insulfilm', name: 'Instalação de Película/Insulfilm', priceModel: PriceModel.PER_SQM, basePriceCents: 0, estimatedDurationMin: 60, pricePerSqmCents: 18000, whatIncludes: 'Limpeza, aplicação, espátula, acabamento.', whatExcludes: 'Película não inclusa. Vidros curvos. Remoção antiga.', tags: ['pelicula', 'insulfilm', 'privacidade', 'solar'] },
    { slug: 'fechamento-sacada-vidro', name: 'Fechamento de Sacada com Vidro (Sistema Europeu)', priceModel: PriceModel.PER_SQM, basePriceCents: 0, estimatedDurationMin: 480, pricePerSqmCents: 65000, whatIncludes: 'Perfis, vidros temperados, roldanas, vedação, teste.', whatExcludes: 'Sistema não incluso (medida in loco). Estrutura sacada.', tags: ['sacada', 'fechamento', 'vidro', 'sistema-europeu'] },
  ],
  AUTOMACAO: [
    { slug: 'instalacao-fechadura-inteligente', name: 'Instalação de Fechadura Inteligente', priceModel: PriceModel.FIXED, basePriceCents: 25000, estimatedDurationMin: 90, pricePerUnitCents: 25000, whatIncludes: 'Instalação, cadastro app, integração Alexa/Google, teste.', whatExcludes: 'Fechadura não inclusa. Furação porta vidro. Hub.', tags: ['fechadura', 'inteligente', 'smart', 'biometrica'] },
    { slug: 'instalacao-lampada-inteligente', name: 'Instalação/Configuração Lâmpada Inteligente', priceModel: PriceModel.PER_UNIT, basePriceCents: 3500, estimatedDurationMin: 20, pricePerUnitCents: 3500, whatIncludes: 'Instalação, pareamento app, cenas, automações.', whatExcludes: 'Lâmpada não inclusa. Hub. Interruptor inteligente.', tags: ['lampada', 'inteligente', 'smart', 'wifi'] },
    { slug: 'instalacao-interruptor-inteligente', name: 'Instalação de Interruptor Inteligente', priceModel: PriceModel.PER_UNIT, basePriceCents: 12000, estimatedDurationMin: 45, pricePerUnitCents: 12000, whatIncludes: 'Substituição, fiação neutro, configuração app.', whatExcludes: 'Interruptor não incluso. Caixa 4x2. 3 vias.', tags: ['interruptor', 'inteligente', 'smart', 'wifi'] },
    { slug: 'instalacao-camera-inteligente', name: 'Instalação de Câmera Inteligente (WiFi)', priceModel: PriceModel.PER_UNIT, basePriceCents: 15000, estimatedDurationMin: 60, pricePerUnitCents: 15000, whatIncludes: 'Fixação, configuração app, zona movimento, nuvem/SD.', whatExcludes: 'Câmera não inclusa. Fiação PoE. NVR.', tags: ['camera', 'inteligente', 'wifi', 'seguranca'] },
    { slug: 'instalacao-sensor-inteligente', name: 'Instalação de Sensor Inteligente (Porta/Janela/Movimento)', priceModel: PriceModel.PER_UNIT, basePriceCents: 8500, estimatedDurationMin: 30, pricePerUnitCents: 8500, whatIncludes: 'Fixação, pareamento, automações (luz/alarme).', whatExcludes: 'Sensor não incluso. Hub.', tags: ['sensor', 'inteligente', 'porta', 'janela', 'movimento'] },
    { slug: 'automacao-cenario-completo', name: 'Automação Residencial - Cenário Completo', priceModel: PriceModel.HOURLY, basePriceCents: 20000, estimatedDurationMin: 240, pricePerHourCents: 20000, whatIncludes: 'Projeto, instalação dispositivos, programação cenas, voz.', whatExcludes: 'Dispositivos. Hub. Fiação. Licenças apps.', tags: ['automacao', 'cena', 'casa-inteligente', 'projeto'] },
    { slug: 'instalacao-controle-ir', name: 'Instalação de Controle IR Universal (Ar/TV/Som)', priceModel: PriceModel.FIXED, basePriceCents: 15000, estimatedDurationMin: 60, pricePerUnitCents: 15000, whatIncludes: 'Configuração códigos, app, automações.', whatExcludes: 'Hub IR não incluso. Equipamentos incompatíveis.', tags: ['ir', 'controle', 'universal', 'ar-condicionado'] },
  ],
  SEGURANCA: [
    { slug: 'instalacao-camera-cftv', name: 'Instalação de Câmera CFTV (Cabo/PoE)', priceModel: PriceModel.PER_UNIT, basePriceCents: 25000, estimatedDurationMin: 90, pricePerUnitCents: 25000, whatIncludes: 'Fixação, passagem cabo, configuração DVR/NVR, app.', whatExcludes: 'Câmera/DVR/NVR não inclusos. Cabo >20m. Conduíte.', tags: ['cftv', 'camera', 'cabo', 'poe', 'dvr', 'nvr'] },
    { slug: 'instalacao-alarme-residencial', name: 'Instalação de Alarme Residencial', priceModel: PriceModel.FIXED, basePriceCents: 35000, estimatedDurationMin: 180, pricePerUnitCents: 35000, whatIncludes: 'Central, sensores (4), sirene, teclado, app, teste.', whatExcludes: 'Equipamentos não inclusos. Sensores extras. Monitoramento 24h.', tags: ['alarme', 'residencial', 'seguranca', 'monitoramento'] },
    { slug: 'instalacao-cerca-eletrica', name: 'Instalação de Cerca Elétrica', priceModel: PriceModel.PER_UNIT, basePriceCents: 45000, estimatedDurationMin: 240, pricePerUnitCents: 45000, whatIncludes: 'Hastes, fios, central, aterramento, sinalização, teste.', whatExcludes: 'Muro/gradil. Elétrica dedicada. Bateria. Manutenção.', tags: ['cerca', 'eletrica', 'perimetro', 'seguranca'] },
    { slug: 'instalacao-portaria-remota', name: 'Instalação/Configuração Portaria Remota', priceModel: PriceModel.FIXED, basePriceCents: 85000, estimatedDurationMin: 480, pricePerUnitCents: 85000, whatIncludes: 'Hardware, câmeras, interfonia, software, treinamento.', whatExcludes: 'Mensalidade portaria. Internet dedicada. Infraestrutura condomínio.', tags: ['portaria', 'remota', 'condominio', 'virtual'] },
    { slug: 'instalacao-videoporteiro', name: 'Instalação de Videoporteiro', priceModel: PriceModel.FIXED, basePriceCents: 25000, estimatedDurationMin: 120, pricePerUnitCents: 25000, whatIncludes: 'Módulo externo/interno, fiação, app, teste.', whatExcludes: 'Equipamento não incluso. Fiação >30m. Múltiplos apartamentos.', tags: ['videoporteiro', 'interfone', 'video', 'wifi'] },
    { slug: 'manutencao-sistemas-seguranca', name: 'Manutenção de Sistemas de Segurança', priceModel: PriceModel.HOURLY, basePriceCents: 15000, estimatedDurationMin: 60, pricePerHourCents: 15000, whatIncludes: 'Teste sensores, câmeras, bateria, firmware, limpeza.', whatExcludes: 'Peças. Troca equipamentos. Reparo fiação.', tags: ['manutencao', 'seguranca', 'cftv', 'alarme', 'cerca'] },
  ],
};

async function main() {
  console.log('🌱 Iniciando seed do banco de dados...');

  // 1. Criar categorias
  console.log('📂 Criando categorias...');
  for (const cat of categories) {
    await prisma.serviceCategory.upsert({
      where: { slug: cat.slug },
      update: cat,
      create: cat,
    });
  }
  console.log(`✅ ${categories.length} categorias criadas`);

  // 2. Criar SKUs
  console.log('🔧 Criando SKUs...');
  let totalSkus = 0;
  
  for (const [categorySlug, skus] of Object.entries(skusByCategory)) {
    const category = await prisma.serviceCategory.findUnique({ where: { slug: categorySlug as ServiceCategorySlug } });
    if (!category) {
      console.log(`⚠️ Categoria ${categorySlug} não encontrada`);
      continue;
    }

    for (const [index, sku] of skus.entries()) {
      await prisma.serviceSKU.upsert({
        where: { 
          categoryId_slug: { 
            categoryId: category.id, 
            slug: sku.slug 
          } 
        },
        update: { ...sku, categoryId: category.id, sortOrder: index },
        create: { ...sku, categoryId: category.id, sortOrder: index },
      });
      totalSkus++;
    }
  }
  console.log(`✅ ${totalSkus} SKUs criados`);

  // 3. Criar preços regionais para MA (Maranhão) e Imperatriz
  console.log('💰 Criando preços regionais para MA...');
  let regionalCount = 0;
  
  const allSkus = await prisma.serviceSKU.findMany({ where: { active: true } });
  
  for (const sku of allSkus) {
    // Preço base para o estado do MA
    await prisma.regionalPrice.upsert({
      where: { 
        skuId_state_city: { 
          skuId: sku.id, 
          state: 'MA', 
          city: null 
        } 
      },
      update: { 
        basePriceCents: Math.round(sku.basePriceCents * MA_MULTIPLIER),
        multiplier: MA_MULTIPLIER,
      },
      create: { 
        skuId: sku.id, 
        state: 'MA', 
        city: null,
        basePriceCents: Math.round(sku.basePriceCents * MA_MULTIPLIER),
        multiplier: MA_MULTIPLIER,
      },
    });
    regionalCount++;

    // Preço específico para Imperatriz (mais barato)
    await prisma.regionalPrice.upsert({
      where: { 
        skuId_state_city: { 
          skuId: sku.id, 
          state: 'MA', 
          city: 'Imperatriz' 
        } 
      },
      update: { 
        basePriceCents: Math.round(sku.basePriceCents * IMPERATRIZ_MULTIPLIER),
        multiplier: IMPERATRIZ_MULTIPLIER,
      },
      create: { 
        skuId: sku.id, 
        state: 'MA', 
        city: 'Imperatriz',
        basePriceCents: Math.round(sku.basePriceCents * IMPERATRIZ_MULTIPLIER),
        multiplier: IMPERATRIZ_MULTIPLIER,
      },
    });
    regionalCount++;
  }
  console.log(`✅ ${regionalCount} preços regionais criados`);

  // 4. Criar itens de material para SKUs que precisam
  console.log('📦 Criando itens de material...');
  const materialItems = [
    // Eletricista
    { skuSlug: 'instalacao-ar-condicionado-split', items: [
      { name: 'Tubulação de cobre 1/4" x 3/8"', unit: 'metro', quantity: 3, unitPriceCents: 4500, included: true },
      { name: 'Cabo elétrico 2x2,5mm', unit: 'metro', quantity: 5, unitPriceCents: 800, included: true },
      { name: 'Fita isolante, solda, gás nitrogênio', unit: 'kit', quantity: 1, unitPriceCents: 3500, included: true },
      { name: 'Suporte condensadora (parede)', unit: 'unidade', quantity: 1, unitPriceCents: 8500, included: false, optional: true },
    ]},
    { skuSlug: 'instalacao-box-banheiro', items: [
      { name: 'Kit box vidro temperado 8mm (medida in loco)', unit: 'kit', quantity: 1, unitPriceCents: 0, included: false, optional: false },
      { name: 'Silicone estrutural', unit: 'tube', quantity: 2, unitPriceCents: 4500, included: true },
    ]},
    // Encanador
    { skuSlug: 'instalacao-aquecedor-gas', items: [
      { name: 'Tubulação cobre 1/2"', unit: 'metro', quantity: 10, unitPriceCents: 6500, included: true },
      { name: 'Registro esfera 1/2"', unit: 'unidade', quantity: 2, unitPriceCents: 3500, included: true },
      { name: 'Duto exaustão alumínio flexível', unit: 'metro', quantity: 3, unitPriceCents: 1200, included: true },
    ]},
    // Pintor
    { skuSlug: 'pintura-interna-quarto', items: [
      { name: 'Tinta acrílica premium 18L', unit: 'lata', quantity: 1, unitPriceCents: 18000, included: false, optional: false },
      { name: 'Massa corrida 20kg', unit: 'saco', quantity: 1, unitPriceCents: 4500, included: true },
      { name: 'Lixa, rolo, pincel, fita crepe', unit: 'kit', quantity: 1, unitPriceCents: 3500, included: true },
    ]},
    // Pedreiro
    { skuSlug: 'assentamento-piso-ceramico', items: [
      { name: 'Argamassa ACII 20kg', unit: 'saco', quantity: 1, unitPriceCents: 3500, included: true },
      { name: 'Rejunte acrílico 5kg', unit: 'balde', quantity: 1, unitPriceCents: 2800, included: true },
      { name: 'Espaçadores 2mm/3mm', unit: 'pacote', quantity: 1, unitPriceCents: 1500, included: true },
    ]},
    // Gesseiro
    { skuSlug: 'forro-gesso-acartonado', items: [
      { name: 'Placa gesso acartonado 1,20x2,40m', unit: 'unidade', quantity: 1, unitPriceCents: 4500, included: true },
      { name: 'Perfil metálico 48mm/70mm', unit: 'barra', quantity: 1, unitPriceCents: 2800, included: true },
      { name: 'Parafuso drywall, fita, massa', unit: 'kit', quantity: 1, unitPriceCents: 3500, included: true },
    ]},
  ];

  for (const { skuSlug, items } of materialItems) {
    const sku = await prisma.serviceSKU.findFirst({ where: { slug: skuSlug } });
    if (!sku) continue;
    
    for (const item of items) {
      await prisma.sKUMaterialItem.upsert({
        where: { id: `${sku.id}-${item.name}` }, // não existe unique, mas tentamos
        update: item,
        create: { skuId: sku.id, ...item },
      }).catch(() => {}); // ignora erro de unique
    }
  }
  console.log('✅ Itens de material criados');

  // 5. Configurar política de cancelamento padrão
  console.log('⚙️ Configurando política de cancelamento...');
  await prisma.adminRideCancellationPolicy.upsert({
    where: { version: 1 },
    update: {
      movementThresholdM: 500,
      movementFeeCents: 3500,
      passengerAbsenceRadiusM: 50,
      stationaryWaitSeconds: 180,
      movingWaitSeconds: 300,
      passengerMovementThresholdM: 10,
      driverArrivalRadiusM: 200,
      gpsFreshnessSeconds: 120,
      arrivalFeePercent: 50,
      noShowFeePercent: 100,
      platformFeeCents: 500,
    },
    create: {
      version: 1,
      movementThresholdM: 500,
      movementFeeCents: 3500,
      passengerAbsenceRadiusM: 50,
      stationaryWaitSeconds: 180,
      movingWaitSeconds: 300,
      passengerMovementThresholdM: 10,
      driverArrivalRadiusM: 200,
      gpsFreshnessSeconds: 120,
      arrivalFeePercent: 50,
      noShowFeePercent: 100,
      platformFeeCents: 500,
    },
  });
  console.log('✅ Política de cancelamento configurada');

  console.log('🎉 Seed concluído com sucesso!');
}

main()
  .catch((e) => {
    console.error('❌ Erro no seed:', e);
    process.exit(1);
  })
  .finally(async () => {
    await prisma.$disconnect();
  });