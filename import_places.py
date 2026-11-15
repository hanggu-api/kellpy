#!/usr/bin/env python3
import json
import re
import psycopg2

def slugify(text):
    # Remove non-ASCII characters
    text = re.sub(r'[^\x00-\x7F]+', '', text)
    text = text.lower()
    text = re.sub(r'\s+', '-', text)
    text = re.sub(r'-+', '-', text)
    text = text.strip('-')
    return text

# Category to group mapping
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

# Connect to local database
conn = psycopg2.connect(
    host='localhost',
    dbname='postgres',
    user='postgres',
    password='')
cur = conn.cursor()

# Load data
with open('/home/irismar/uber/places_scraper/backup_importedplace_20261001_160053.json') as f:
    data = json.load(f)

print(f"Total records in file: {len(data)}")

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
    
    # Escape for SQL
    name_esc = name.replace("'", "''")
    address_esc = address.replace("'", "''")
    category_esc = category.replace("'", "''")
    place_id_esc = place_id.replace("'", "''")
    
    # SQL insert with conflict handling
    sql = f'INSERT INTO public."PublicPlaceLink" (slug, placeId, name, address, "group", category, lat, lng) VALUES (\'{slug}\', \'{place_id_esc}\', \'{name_esc}\', \'{address_esc}\', \'{group}\', \'{category_esc}\', {lat}, {lng}) ON CONFLICT("placeId") DO UPDATE SET slug = EXCLUDED.slug, name = EXCLUDED.name, "group" = EXCLUDED."group", updated_at = now();'
    
    try:
        cur.execute(sql)
        inserted += 1
        if inserted % 500 == 0:
            conn.commit()
            print(f"Progress: {i}/{len(data)} - Inserted: {inserted}, Skipped: {skipped}")
            print(f"  Groups: {group_counts}")
    except Exception as e:
        skipped += 1
        print(f"Error on record {i}: {name} - {e}")

conn.commit()
cur.close()
conn.close()

print(f"\n=== FINISHED ===")
print(f"Total inserted/updated: {inserted}")
print(f"Total skipped: {skipped}")
print(f"Group counts: {group_counts}")