#!/usr/bin/env node
// Seed ServiceMaterialItem table with standard materials per service offering

import { drizzle } from 'drizzle-orm/d1';

const MATERIALS: Record<string, Array<{
  name: string;
  unit: string;
  basePriceCents: number;
  defaultQuantity: number;
  category: string;
  sortOrder: number;
}>> = {
  // Pedreiro
  'pedreiro-construcao-parede': [
    { name: 'Tijolo 8 furos', unit: 'un', basePriceCents: 85, defaultQuantity: 55, category: 'masonry', sortOrder: 1 },
    { name: 'Cimento CP-II', unit: 'sc', basePriceCents: 3800, defaultQuantity: 2, category: 'masonry', sortOrder: 2 },
    { name: 'Areia média', unit: 'm3', basePriceCents: 12000, defaultQuantity: 0.3, category: 'masonry', sortOrder: 3 },
  ],
  'pedreiro-reboco-emboço': [
    { name: 'Cimento CP-II', unit: 'sc', basePriceCents: 3800, defaultQuantity: 3, category: 'masonry', sortOrder: 1 },
    { name: 'Areia média', unit: 'm3', basePriceCents: 12000, defaultQuantity: 0.4, category: 'masonry', sortOrder: 2 },
    { name: 'Cal hidratada', unit: 'sc', basePriceCents: 2200, defaultQuantity: 1, category: 'masonry', sortOrder: 3 },
  ],
  'pedreiro-contrapiso': [
    { name: 'Cimento CP-II', unit: 'sc', basePriceCents: 3800, defaultQuantity: 4, category: 'masonry', sortOrder: 1 },
    { name: 'Areia média', unit: 'm3', basePriceCents: 12000, defaultQuantity: 0.5, category: 'masonry', sortOrder: 2 },
    { name: 'Brita 1', unit: 'm3', basePriceCents: 15000, defaultQuantity: 0.4, category: 'masonry', sortOrder: 3 },
  ],
  'pedreiro-assentamento-ceramica': [
    { name: 'Argamassa AC-III', unit: 'sc', basePriceCents: 2800, defaultQuantity: 4, category: 'masonry', sortOrder: 1 },
    { name: 'Rejunte acrílico', unit: 'kg', basePriceCents: 1800, defaultQuantity: 2, category: 'masonry', sortOrder: 2 },
    { name: 'Espaçadores', unit: 'cx', basePriceCents: 1500, defaultQuantity: 1, category: 'masonry', sortOrder: 3 },
  ],
  'pedreiro-impermeabilizacao': [
    { name: 'Manta asfáltica', unit: 'm2', basePriceCents: 2800, defaultQuantity: 1.1, category: 'waterproofing', sortOrder: 1 },
    { name: 'Primer asfáltico', unit: 'l', basePriceCents: 3500, defaultQuantity: 0.3, category: 'waterproofing', sortOrder: 2 },
    { name: 'Tecido de reforço', unit: 'm', basePriceCents: 800, defaultQuantity: 1.5, category: 'waterproofing', sortOrder: 3 },
  ],
  
  // Eletricista
  'eletricista-instalacao-residencial': [
    { name: 'Cabo 2,5mm²', unit: 'm', basePriceCents: 280, defaultQuantity: 30, category: 'wire', sortOrder: 1 },
    { name: 'Cabo 1,5mm²', unit: 'm', basePriceCents: 180, defaultQuantity: 50, category: 'wire', sortOrder: 2 },
    { name: 'Eletroduto 3/4"', unit: 'm', basePriceCents: 450, defaultQuantity: 20, category: 'pipe', sortOrder: 3 },
    { name: 'Caixa 4x2', unit: 'un', basePriceCents: 350, defaultQuantity: 8, category: 'fixture', sortOrder: 4 },
    { name: 'Tomada 10A', unit: 'un', basePriceCents: 850, defaultQuantity: 6, category: 'fixture', sortOrder: 5 },
    { name: 'Interruptor simples', unit: 'un', basePriceCents: 650, defaultQuantity: 4, category: 'fixture', sortOrder: 6 },
  ],
  'eletricista-troca-fiacao': [
    { name: 'Cabo 2,5mm²', unit: 'm', basePriceCents: 280, defaultQuantity: 50, category: 'wire', sortOrder: 1 },
    { name: 'Cabo 4mm²', unit: 'm', basePriceCents: 420, defaultQuantity: 20, category: 'wire', sortOrder: 2 },
    { name: 'Eletroduto 3/4"', unit: 'm', basePriceCents: 450, defaultQuantity: 30, category: 'pipe', sortOrder: 3 },
    { name: 'Fita isolante', unit: 'un', basePriceCents: 250, defaultQuantity: 5, category: 'wire', sortOrder: 4 },
  ],
  'eletricista-quadro-disjuntores': [
    { name: 'Quadro 12 disjuntores', unit: 'un', basePriceCents: 18000, defaultQuantity: 1, category: 'fixture', sortOrder: 1 },
    { name: 'Disjuntor 10A', unit: 'un', basePriceCents: 1800, defaultQuantity: 4, category: 'fixture', sortOrder: 2 },
    { name: 'Disjuntor 20A', unit: 'un', basePriceCents: 1800, defaultQuantity: 4, category: 'fixture', sortOrder: 3 },
    { name: 'Disjuntor 32A', unit: 'un', basePriceCents: 2200, defaultQuantity: 2, category: 'fixture', sortOrder: 4 },
    { name: 'DR 40A 30mA', unit: 'un', basePriceCents: 8500, defaultQuantity: 1, category: 'fixture', sortOrder: 5 },
    { name: 'Barramento terra', unit: 'un', basePriceCents: 1200, defaultQuantity: 1, category: 'fixture', sortOrder: 6 },
  ],
  
  // Encanador
  'encanador-reparo-vazamento': [
    { name: 'Tubo PVC 25mm', unit: 'm', basePriceCents: 850, defaultQuantity: 2, category: 'pipe', sortOrder: 1 },
    { name: 'Joelho PVC 25mm', unit: 'un', basePriceCents: 180, defaultQuantity: 2, category: 'pipe', sortOrder: 2 },
    { name: 'Luva PVC 25mm', unit: 'un', basePriceCents: 120, defaultQuantity: 2, category: 'pipe', sortOrder: 3 },
    { name: 'Cola PVC', unit: 'un', basePriceCents: 1500, defaultQuantity: 1, category: 'pipe', sortOrder: 4 },
    { name: 'Fita veda rosca', unit: 'un', basePriceCents: 180, defaultQuantity: 1, category: 'pipe', sortOrder: 5 },
  ],
  'encanador-instalacao-vaso': [
    { name: 'Vaso sanitário', unit: 'un', basePriceCents: 35000, defaultQuantity: 1, category: 'fixture', sortOrder: 1 },
    { name: 'Anel de vedação', unit: 'un', basePriceCents: 1500, defaultQuantity: 1, category: 'fixture', sortOrder: 2 },
    { name: 'Parafusos fixação', unit: 'kit', basePriceCents: 800, defaultQuantity: 1, category: 'fixture', sortOrder: 3 },
    { name: 'Tubo PVC 100mm', unit: 'm', basePriceCents: 2800, defaultQuantity: 0.5, category: 'pipe', sortOrder: 4 },
  ],
  'encanador-caixa-agua': [
    { name: 'Caixa d\'água 500L', unit: 'un', basePriceCents: 45000, defaultQuantity: 1, category: 'fixture', sortOrder: 1 },
    { name: 'Boia de nível', unit: 'un', basePriceCents: 1800, defaultQuantity: 1, category: 'fixture', sortOrder: 2 },
    { name: 'Registro 1/2"', unit: 'un', basePriceCents: 2200, defaultQuantity: 2, category: 'fixture', sortOrder: 3 },
    { name: 'Tubo PVC 25mm', unit: 'm', basePriceCents: 850, defaultQuantity: 3, category: 'pipe', sortOrder: 4 },
  ],
  
  // Pintor
  'pintor-pintura-interna': [
    { name: 'Tinta acrílica premium', unit: 'l', basePriceCents: 4500, defaultQuantity: 8, category: 'paint', sortOrder: 1 },
    { name: 'Massa corrida', unit: 'kg', basePriceCents: 1200, defaultQuantity: 5, category: 'paint', sortOrder: 2 },
    { name: 'Lixa 180', unit: 'un', basePriceCents: 350, defaultQuantity: 4, category: 'paint', sortOrder: 3 },
    { name: 'Rolo de lã 23cm', unit: 'un', basePriceCents: 1200, defaultQuantity: 2, category: 'paint', sortOrder: 4 },
    { name: 'Pincel 3"', unit: 'un', basePriceCents: 850, defaultQuantity: 2, category: 'paint', sortOrder: 5 },
    { name: 'Fita crepe', unit: 'un', basePriceCents: 800, defaultQuantity: 2, category: 'paint', sortOrder: 6 },
  ],
  'pintor-pintura-externa': [
    { name: 'Tinta acrílica externa', unit: 'l', basePriceCents: 5500, defaultQuantity: 10, category: 'paint', sortOrder: 1 },
    { name: 'Selador acrílico', unit: 'l', basePriceCents: 3800, defaultQuantity: 4, category: 'paint', sortOrder: 2 },
    { name: 'Massa acrílica', unit: 'kg', basePriceCents: 1500, defaultQuantity: 3, category: 'paint', sortOrder: 3 },
    { name: 'Rolo de lã 23cm', unit: 'un', basePriceCents: 1200, defaultQuantity: 3, category: 'paint', sortOrder: 4 },
  ],
  'pintor-textura-parede': [
    { name: 'Textura projetada', unit: 'kg', basePriceCents: 800, defaultQuantity: 25, category: 'paint', sortOrder: 1 },
    { name: 'Tinta para textura', unit: 'l', basePriceCents: 3200, defaultQuantity: 6, category: 'paint', sortOrder: 2 },
    { name: 'Desempenadeira', unit: 'un', basePriceCents: 1800, defaultQuantity: 1, category: 'paint', sortOrder: 3 },
  ],
  
  // Portão Automático
  'portao-motor-automatico': [
    { name: 'Motor 1/2 HP', unit: 'un', basePriceCents: 45000, defaultQuantity: 1, category: 'fixture', sortOrder: 1 },
    { name: 'Central de comando', unit: 'un', basePriceCents: 18000, defaultQuantity: 1, category: 'fixture', sortOrder: 2 },
    { name: 'Controle remoto', unit: 'un', basePriceCents: 3500, defaultQuantity: 2, category: 'fixture', sortOrder: 3 },
    { name: 'Fotocélula', unit: 'un', basePriceCents: 2800, defaultQuantity: 1, category: 'fixture', sortOrder: 4 },
    { name: 'Cabo 2x1,5mm', unit: 'm', basePriceCents: 180, defaultQuantity: 10, category: 'wire', sortOrder: 5 },
  ],
  'portao-reparo-deslizante': [
    { name: 'Roldana superior', unit: 'un', basePriceCents: 2500, defaultQuantity: 2, category: 'fixture', sortOrder: 1 },
    { name: 'Roldana inferior', unit: 'un', basePriceCents: 3500, defaultQuantity: 2, category: 'fixture', sortOrder: 2 },
    { name: 'Trilho guia', unit: 'm', basePriceCents: 1800, defaultQuantity: 3, category: 'fixture', sortOrder: 3 },
    { name: 'Pino guia', unit: 'un', basePriceCents: 850, defaultQuantity: 4, category: 'fixture', sortOrder: 4 },
  ],
  
  // CFTV
  'camera-instalacao-cftv': [
    { name: 'Câmera IP 2MP', unit: 'un', basePriceCents: 18000, defaultQuantity: 1, category: 'fixture', sortOrder: 1 },
    { name: 'Cabo UTP Cat6', unit: 'm', basePriceCents: 180, defaultQuantity: 30, category: 'wire', sortOrder: 2 },
    { name: 'Conector RJ45', unit: 'un', basePriceCents: 80, defaultQuantity: 4, category: 'fixture', sortOrder: 3 },
    { name: 'Fonte 12V 2A', unit: 'un', basePriceCents: 2200, defaultQuantity: 1, category: 'fixture', sortOrder: 4 },
    { name: 'Suporte parede', unit: 'un', basePriceCents: 1200, defaultQuantity: 1, category: 'fixture', sortOrder: 5 },
  ],
  'camera-configuracao-dvr-nvr': [
    { name: 'DVR 8 canais', unit: 'un', basePriceCents: 45000, defaultQuantity: 1, category: 'fixture', sortOrder: 1 },
    { name: 'HD 2TB vigilância', unit: 'un', basePriceCents: 35000, defaultQuantity: 1, category: 'fixture', sortOrder: 2 },
    { name: 'Cabo UTP Cat6', unit: 'm', basePriceCents: 180, defaultQuantity: 20, category: 'wire', sortOrder: 3 },
  ],
  
  // Refrigeração
  'refrigeracao-instalacao-split': [
    { name: 'Tubo cobre 1/4"', unit: 'm', basePriceCents: 1800, defaultQuantity: 5, category: 'pipe', sortOrder: 1 },
    { name: 'Tubo cobre 3/8"', unit: 'm', basePriceCents: 2500, defaultQuantity: 5, category: 'pipe', sortOrder: 2 },
    { name: 'Isolamento 1/4"', unit: 'm', basePriceCents: 350, defaultQuantity: 5, category: 'pipe', sortOrder: 3 },
    { name: 'Isolamento 3/8"', unit: 'm', basePriceCents: 450, defaultQuantity: 5, category: 'pipe', sortOrder: 4 },
    { name: 'Flare 1/4"', unit: 'un', basePriceCents: 850, defaultQuantity: 2, category: 'fixture', sortOrder: 5 },
    { name: 'Flare 3/8"', unit: 'un', basePriceCents: 1200, defaultQuantity: 2, category: 'fixture', sortOrder: 6 },
    { name: 'Gás R410A', unit: 'kg', basePriceCents: 18000, defaultQuantity: 0.8, category: 'refrigerant', sortOrder: 7 },
    { name: 'Suporte condensadora', unit: 'un', basePriceCents: 1500, defaultQuantity: 1, category: 'fixture', sortOrder: 8 },
    { name: 'Dreno 5/8"', unit: 'm', basePriceCents: 180, defaultQuantity: 3, category: 'pipe', sortOrder: 9 },
  ],
  'refrigeracao-reparo-vazamento-gas': [
    { name: 'Gás R410A', unit: 'kg', basePriceCents: 18000, defaultQuantity: 1, category: 'refrigerant', sortOrder: 1 },
    { name: 'Óleo refrigerante', unit: 'ml', basePriceCents: 800, defaultQuantity: 100, category: 'refrigerant', sortOrder: 2 },
    { name: 'Solda prata', unit: 'cm', basePriceCents: 180, defaultQuantity: 10, category: 'pipe', sortOrder: 3 },
    { name: 'Fluxo solda', unit: 'un', basePriceCents: 1200, defaultQuantity: 1, category: 'pipe', sortOrder: 4 },
  ],
  
  // Carpintaria
  'carpinteiro-moveis-planejados': [
    { name: 'MDF 18mm', unit: 'm2', basePriceCents: 18000, defaultQuantity: 8, category: 'wood', sortOrder: 1 },
    { name: 'Borda PVC', unit: 'm', basePriceCents: 350, defaultQuantity: 30, category: 'wood', sortOrder: 2 },
    { name: 'Dobradiça 35mm', unit: 'un', basePriceCents: 850, defaultQuantity: 12, category: 'fixture', sortOrder: 3 },
    { name: 'Corrediça telescópica', unit: 'par', basePriceCents: 2500, defaultQuantity: 6, category: 'fixture', sortOrder: 4 },
    { name: 'Puxador', unit: 'un', basePriceCents: 1200, defaultQuantity: 8, category: 'fixture', sortOrder: 5 },
    { name: 'Parafuso 4x16', unit: 'cx', basePriceCents: 800, defaultQuantity: 2, category: 'fixture', sortOrder: 6 },
  ],
  'carpinteiro-porta-batente': [
    { name: 'Porta madeira maciça', unit: 'un', basePriceCents: 35000, defaultQuantity: 1, category: 'wood', sortOrder: 1 },
    { name: 'Batente madeira', unit: 'kit', basePriceCents: 12000, defaultQuantity: 1, category: 'wood', sortOrder: 2 },
    { name: 'Dobradiça 3"', unit: 'un', basePriceCents: 1200, defaultQuantity: 3, category: 'fixture', sortOrder: 3 },
    { name: 'Fechadura', unit: 'un', basePriceCents: 18000, defaultQuantity: 1, category: 'fixture', sortOrder: 4 },
    { name: 'Espuma expansiva', unit: 'un', basePriceCents: 2500, defaultQuantity: 2, category: 'fixture', sortOrder: 5 },
  ],
};

async function seedMaterialItems() {
  console.log('Seeding ServiceMaterialItem...');
  // This would run in the Cloudflare Worker context
  console.log('Run via wrangler d1 execute with the SQL statements below:');
  
  let sql = '';
  const now = new Date().toISOString();
  let order = 0;
  
  for (const [offeringId, materials] of Object.entries(MATERIALS)) {
    for (const material of materials) {
      order++;
      const id = crypto.randomUUID();
      sql += `INSERT OR IGNORE INTO "ServiceMaterialItem" ("id","serviceOfferingId","name","unit","basePriceCents","defaultQuantity","category","active","sortOrder","createdAt") VALUES ('${id}','${offeringId}','${material.name}','${material.unit}',${material.basePriceCents},${material.defaultQuantity},'${material.category}',1,${material.sortOrder},'${now}');\n`;
    }
  }
  
  console.log(sql);
}

seedMaterialItems();