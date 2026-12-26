#!/usr/bin/env node
// Seed translations from ARB files to PostgreSQL
// Run: node prisma/seed-translations.js

const fs = require('fs');
const path = require('path');
const { PrismaClient } = require('@prisma/client');

const prisma = new PrismaClient();

const ARB_DIR = path.join(__dirname, '../app_flutter/lib/l10n');
const LOCALES = ['en', 'pt_BR', 'pt_PT', 'es', 'fr'];

function parseArbFile(filePath) {
  const content = fs.readFileSync(filePath, 'utf-8');
  const data = JSON.parse(content);
  const translations = {};
  
  for (const [key, value] of Object.entries(data)) {
    if (key.startsWith('@') || key.startsWith('@@')) continue;
    if (typeof value === 'string') {
      translations[key] = value;
    }
  }
  
  return translations;
}

async function seedTranslations() {
  console.log('🌱 Starting translation seed...\n');
  
  for (const locale of LOCALES) {
    const fileName = locale === 'en' ? 'app_en.arb' : `app_${locale}.arb`;
    const filePath = path.join(ARB_DIR, fileName);
    
    if (!fs.existsSync(filePath)) {
      console.log(`⚠️  File not found: ${filePath}`);
      continue;
    }
    
    console.log(`📖 Reading ${fileName}...`);
    const translations = parseArbFile(filePath);
    console.log(`   Found ${Object.keys(translations).length} keys`);
    
    let inserted = 0;
    let updated = 0;
    
    for (const [key, value] of Object.entries(translations)) {
      try {
        const result = await prisma.translation.upsert({
          where: {
            locale_key: {
              locale,
              key,
            },
          },
          update: {
            value,
            updatedAt: new Date(),
          },
          create: {
            locale,
            key,
            value,
            context: inferContext(key),
          },
        });
        
        if (result.createdAt.getTime() === result.updatedAt.getTime()) {
          inserted++;
        } else {
          updated++;
        }
      } catch (error) {
        console.error(`   ❌ Error upserting ${key}:`, error.message);
      }
    }
    
    console.log(`   ✅ ${locale}: ${inserted} inserted, ${updated} updated\n`);
  }
  
  console.log('🎉 Translation seed completed!');
}

function inferContext(key) {
  if (key.startsWith('login') || key.startsWith('register') || key.startsWith('password') || key.startsWith('auth')) {
    return 'auth';
  }
  if (key.startsWith('ride') || key.startsWith('driver') || key.startsWith('trip') || key.startsWith('fare')) {
    return 'rides';
  }
  if (key.startsWith('store') || key.startsWith('product') || key.startsWith('order') || key.startsWith('appointment')) {
    return 'store';
  }
  if (key.startsWith('payment') || key.startsWith('card') || key.startsWith('wallet') || key.startsWith('earnings') || key.startsWith('withdraw')) {
    return 'payment';
  }
  if (key.startsWith('notification') || key.startsWith('push') || key.startsWith('sms') || key.startsWith('email')) {
    return 'notifications';
  }
  if (key.startsWith('settings') || key.startsWith('language') || key.startsWith('theme') || key.startsWith('privacy') || key.startsWith('security')) {
    return 'settings';
  }
  if (key.startsWith('safety') || key.startsWith('emergency') || key.startsWith('sos') || key.startsWith('trusted')) {
    return 'safety';
  }
  if (key.startsWith('chat') || key.startsWith('message') || key.startsWith('call')) {
    return 'chat';
  }
  if (key.startsWith('profile') || key.startsWith('account') || key.startsWith('document') || key.startsWith('verify')) {
    return 'profile';
  }
  return 'general';
}

seedTranslations()
  .catch((e) => {
    console.error('❌ Seed failed:', e);
    process.exit(1);
  })
  .finally(async () => {
    await prisma.$disconnect();
  });