#!/usr/bin/env node
// Seed RegionalPrice table with MA (Maranhão) and Imperatriz pricing multipliers
// Based on Houser.com public SKU structure adapted for MA market

import { drizzle } from 'drizzle-orm/d1';
import { createClient } from '@libsql/client';

const MA_STATE_MULTIPLIER = 0.85;
const IMPERATRIZ_CITY_MULTIPLIER = 0.82;

const BASE_PRICES_CENTS: Record<string, number> = {
  // Pedreiro (715210)
  'pedreiro-construcao-parede': 45000,      // R$ 450/m²
  'pedreiro-reparo-alvenaria': 18000,       // R$ 180/m²
  'pedreiro-reboco-emboço': 35000,          // R$ 350/m²
  'pedreiro-contrapiso': 28000,             // R$ 280/m²
  'pedreiro-assentamento-ceramica': 42000,  // R$ 420/m²
  'pedreiro-reforma-banheiro': 350000,      // R$ 3.500 (banheiro pequeno)
  'pedreiro-demolicao-parede': 8000,        // R$ 80/m²
  'pedreiro-concretagem': 12000,            // R$ 120/m²
  'pedreiro-reparo-trinca': 15000,          // R$ 150/m
  'pedreiro-impermeabilizacao': 55000,      // R$ 550/m²
  
  // Eletricista (715615)
  'eletricista-instalacao-residencial': 28000,   // R$ 280/ponto
  'eletricista-troca-fiacao': 45000,             // R$ 450/m
  'eletricista-diagnostico-curto': 18000,        // R$ 180/visita
  'eletricista-tomadas-interruptores': 6500,     // R$ 65/ponto
  'eletricista-luminarias': 8500,                // R$ 85/un
  'eletricista-quadro-disjuntores': 35000,       // R$ 350
  'eletricista-chuveiro': 12000,                 // R$ 120
  'eletricista-ventilador-teto': 15000,          // R$ 150
  'eletricista-aterramento': 25000,              // R$ 250
  'eletricista-padrao-entrada': 45000,           // R$ 450
  
  // Encanador (724110)
  'encanador-reparo-vazamento': 15000,      // R$ 150
  'encanador-desentupimento': 12000,        // R$ 120
  'encanador-instalacao-torneira': 8000,    // R$ 80
  'encanador-instalacao-pia': 15000,        // R$ 150
  'encanador-instalacao-vaso': 18000,       // R$ 180
  'encanador-chuveiro': 12000,              // R$ 120
  'encanador-caixa-agua': 35000,            // R$ 350
  'encanador-valvulas-registros': 6500,     // R$ 65
  'encanador-localizar-vazamento': 25000,   // R$ 250
  'encanador-filtro-agua': 12000,           // R$ 120
  
  // Pintor (716610)
  'pintor-pintura-interna': 22000,      // R$ 220/m²
  'pintor-pintura-externa': 28000,      // R$ 280/m²
  'pintor-preparacao-paredes': 15000,   // R$ 150/m²
  'pintor-pintura-portas-janelas': 8500, // R$ 85/un
  'pintor-pintura-teto': 20000,         // R$ 200/m²
  'pintor-textura-parede': 35000,       // R$ 350/m²
  'pintor-reparo-trincas': 12000,       // R$ 120/m
  'pintor-pintura-grade': 4500,         // R$ 45/m
  'pintor-pintura-comodo': 45000,       // R$ 450 (cômodo padrão)
  'pintor-retoque': 15000,              // R$ 150
  
  // Portão Automático (724440)
  'portao-motor-automatico': 85000,     // R$ 850
  'portao-automatizar-manual': 65000,   // R$ 650
  'portao-reparo-deslizante': 35000,    // R$ 350
  'portao-reparo-basculante': 35000,    // R$ 350
  'portao-controle-remoto': 4500,       // R$ 45
  'portao-placa-eletronica': 18000,     // R$ 180
  'portao-fim-curso': 8000,             // R$ 80
  'portao-fotocelula': 6500,            // R$ 65
  'portao-alinhamento': 12000,          // R$ 120
  'portao-manutencao-motor': 15000,     // R$ 150
  
  // CFTV/Segurança (951305)
  'camera-instalacao-cftv': 25000,      // R$ 250/câmera
  'camera-configuracao-dvr-nvr': 15000, // R$ 150
  'camera-acesso-remoto': 8000,         // R$ 80
  'camera-cabeamento': 12000,           // R$ 120/m
  'camera-reparo-sistema': 18000,       // R$ 180
  'camera-ajuste-imagem': 5000,         // R$ 50
  'camera-instalacao-alarme': 35000,    // R$ 350
  'camera-deteccao-movimento': 8000,    // R$ 80
  'camera-videoporteiro': 28000,        // R$ 280
  'camera-manutencao-cftv': 12000,      // R$ 120/visita
  
  // Refrigeração/Ar Condicionado (911205)
  'refrigeracao-instalacao-split': 45000,      // R$ 450
  'refrigeracao-limpeza-split': 12000,         // R$ 120
  'refrigeracao-manutencao-preventiva': 15000, // R$ 150
  'refrigeracao-diagnostico-sem-gelar': 12000, // R$ 120
  'refrigeracao-reparo-vazamento-gas': 28000,  // R$ 280
  'refrigeracao-desobstrucao-dreno': 8000,     // R$ 80
  'refrigeracao-reparo-refrigerador': 18000,   // R$ 180
  'refrigeracao-reparo-freezer': 18000,        // R$ 180
  'refrigeracao-remocao-reinstalacao': 35000,  // R$ 350
  'refrigeracao-reparo-termostato': 12000,     // R$ 120
  
  // Carpintaria (715505)
  'carpinteiro-moveis-planejados': 85000,  // R$ 850/m²
  'carpinteiro-porta-batente': 18000,      // R$ 180
  'carpinteiro-reparo-porta': 12000,       // R$ 120
  'carpinteiro-prateleiras': 4500,         // R$ 45/m
  'carpinteiro-montagem-moveis': 8500,     // R$ 85
  'carpinteiro-dobradicas-corredicas': 3500, // R$ 35
  'carpinteiro-deck-madeira': 28000,       // R$ 280/m²
  'carpinteiro-estrutura-telhado': 45000,  // R$ 450/m²
  'carpinteiro-janela-madeira': 22000,     // R$ 220
  'carpinteiro-armario-cozinha': 65000,    // R$ 650/m²
  
  // Moto (914415) - keeping for reference
  'moto-revisao-preventiva': 8000,
  'moto-troca-oleo-filtro': 4500,
  'moto-revisao-freios': 12000,
  'moto-troca-pneus-camaras': 18000,
  'moto-ajuste-corrente-relacao': 6000,
  'moto-sistema-eletrico': 15000,
  'moto-partida-eletrica': 25000,
  'moto-injecao-carburador': 12000,
  'moto-reparo-suspensao': 22000,
  'moto-diagnostico-motor': 18000,
  
  // Auto (914405) - keeping for reference
  'auto-revisao-preventiva': 15000,
  'auto-troca-oleo-filtro': 12000,
  'auto-revisao-freios': 25000,
  'auto-reparo-suspensao': 35000,
  'auto-diagnostico-motor': 18000,
  'auto-bateria-alternador': 22000,
  'auto-sistema-arrefecimento': 28000,
  'auto-reparo-embreagem': 45000,
  'auto-injecao-eletronica': 25000,
  'auto-inspecao-compra': 20000,
};

async function seedRegionalPrices() {
  // Use the Cloudflare D1 database
  const { DB } = require('./src/db') || { DB: null };
  
  if (!DB) {
    console.log('This script needs to run in the Cloudflare Worker context.');
    console.log('Run via: npx wrangler d1 execute uber-db --remote --command="..."');
    return;
  }
  
  const db = drizzle(DB);
  
  // Get all active service offerings
  const offerings = await DB.prepare(`
    SELECT "id" FROM "ServiceOffering" WHERE "active" = 1
  `).all<{ id: string }>();
  
  console.log(`Found ${offerings.results?.length || 0} active service offerings`);
  
  const now = new Date().toISOString();
  let inserted = 0;
  
  for (const offering of offerings.results || []) {
    const basePrice = BASE_PRICES_CENTS[offering.id];
    if (!basePrice) {
      console.log(`No base price defined for ${offering.id}, skipping`);
      continue;
    }
    
    // State-wide price (MA)
    await DB.prepare(`
      INSERT OR REPLACE INTO "RegionalPrice"
        ("id","serviceOfferingId","state","city","multiplier","basePriceCents","active","createdAt","updatedAt")
      VALUES (?,?,?,'MA',NULL,?,1,?,?)
    `).bind(
      crypto.randomUUID(),
      offering.id,
      MA_STATE_MULTIPLIER,
      basePrice,
      now,
      now,
    ).run();
    
    // City-specific price (Imperatriz)
    await DB.prepare(`
      INSERT OR REPLACE INTO "RegionalPrice"
        ("id","serviceOfferingId","state","city","multiplier","basePriceCents","active","createdAt","updatedAt")
      VALUES (?,?,?,'MA','IMPERATRIZ',?,1,?,?)
    `).bind(
      crypto.randomUUID(),
      offering.id,
      IMPERATRIZ_CITY_MULTIPLIER,
      basePrice,
      now,
      now,
    ).run();
    
    inserted += 2;
  }
  
  console.log(`Inserted ${inserted} regional prices`);
}

seedRegionalPrices().catch(console.error);