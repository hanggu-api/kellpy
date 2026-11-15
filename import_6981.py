#!/usr/bin/env python3
import json
import re
import subprocess

def slugify(text):
    text = re.sub(r'[^\x00-\x7F]+', '', text)
    text = text.lower()
    text = re.sub(r'\s+', '-', text)
    text = re.sub(r'-+', '-', text)
    text = text.strip('-')
    return text

type_to_group = {
    'restaurant': 'food', 'cafe': 'food', 'bakery': 'food', 'bar': 'food',
    'meal_takeaway': 'food', 'meal_delivery': 'food', 'ice_cream_shop': 'food',
    'food_court': 'food', 'deli': 'food', 'pizza': 'food', 'fast_food': 'food',
    'pharmacy': 'pharmacy', 'farmacia': 'pharmacy', 'dentista': 'pharmacy',
    'clinic': 'pharmacy', 'clinica': 'pharmacy',
    'gas_station': 'fuel', 'posto_de_combustivel': 'fuel', 'posto': 'fuel',
    'hotel': 'hotel', 'motel': 'hotel', 'hostel': 'hotel',
}

food_keywords = ['food', 'aliment', 'meal', 'drink', 'bev', 'snack']

def classify_group(category_name):
    cat = category_name.lower().strip()
    if cat in type_to_group:
        return type_to_group[cat]
    for kw in food_keywords:
        if kw in cat:
            return 'food'
    return 'generic'

with open('/home/irismar/uber/places_scraper/backup_importedplace_20261001_160053.json') as f:
    data = json.load(f)

print(f"Total records: {len(data)}")

sql_commands = []
inserted = 0
skipped = 0
group_counts = {'food': 0, 'pharmacy': 0, 'fuel': 0, 'hotel': 0, 'generic': 0}

for i, record in enumerate(data, 1):
    name = record.get('name', 'Desconhecido')
    category = record.get('category', '') or record.get('categoryName', '') or ''
    address = record.get('address', '')
    lat = record.get('lat', -5.5266)
    lng = record.get('lng', -47.4777)
    place_id = record.get('googlePlaceId', 'cp:unknown')
    group = classify_group(category)
    group_counts[group] += 1
    slug = slugify(name)
    
    # Escape single quotes for SQL
    name_esc = name.replace("'", "''")
    address_esc = address.replace("'", "''")
    category_esc = category.replace("'", "''")
    place_id_esc = place_id.replace("'", "''")
    
    # Note: column is placeid (lowercase) based on table structure
    sql = f"INSERT INTO public.\"PublicPlaceLink\" (slug, placeid, name, address, \"group\", category, lat, lng) VALUES ('{slug}', '{place_id_esc}', '{name_esc}', '{address_esc}', '{group}', '{category_esc}', {lat}, {lng}) ON CONFLICT (\"placeid\") DO UPDATE SET slug = EXCLUDED.slug, name = EXCLUDED.name, \"group\" = EXCLUDED.\"group\";"
    
    sql_commands.append(sql)
    
    if i % 500 == 0:
        print(f"Progress: {i}/{len(data)} - Groups: {group_counts}")
        print(f"  Generated {len(sql_commands)} SQL commands")
    
    # Execute in batches of 10
    if len(sql_commands) >= 10:
        batch = sql_commands[:]
        sql_commands = []
        for cmd in batch:
            try:
                result = subprocess.run(
                    ['supabase', 'db', 'query', cmd],
                    capture_output=True, text=True, timeout=30
                )
                if result.returncode == 0 and ('INSERT' in result.stdout or 'UPDATE' in result.stdout):
                    inserted += 1
                else:
                    skipped += 1
                    print(f"Error cmd: {cmd[:60]}...")
                    print(f"  stdout: {result.stdout[:100]}")
                    print(f"  stderr: {result.stderr[:100]}")
            except Exception as e:
                skipped += 1
                print(f"Exception: {e}")
        print(f"  Batch done: inserted={inserted}, skipped={skipped}")
        inserted = 0
        skipped = 0

# Process remaining commands
if sql_commands:
    for cmd in sql_commands:
        try:
            result = subprocess.run(
                ['supabase', 'db', 'query', cmd],
                capture_output=True, text=True, timeout=30
            )
            if result.returncode == 0 and ('INSERT' in result.stdout or 'UPDATE' in result.stdout):
                inserted += 1
            else:
                skipped += 1
                print(f"Error: {cmd[:60]}...")
        except Exception as e:
            skipped += 1
            print(f"Exception: {e}")

print(f"\n=== FINISHED ===")
print(f"Total: {len(data)}")
print(f"Inserted/Updated: {inserted}")
print(f"Skipped: {skipped}")
print(f"Group counts: {group_counts}")