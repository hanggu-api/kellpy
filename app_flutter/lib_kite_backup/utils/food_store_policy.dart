import '../models/store.dart';

const _foodMenuTypeIds = <String>{
  'food',
  'restaurant',
  'fast_food',
  'bakery',
  'cafe',
  'pizzeria',
  'ice_cream',
  'bar',
  'burger',
  'pizza',
  'pub_bar',
  'food_court',
  'acai',
  'espetinho',
  'meal_takeaway',
  'meal_delivery',
  'sandwich_shop',
  'coffee_shop',
  'dessert_shop',
  'donut_shop',
  'juice_shop',
  'sushi_restaurant',
  'seafood_restaurant',
  'brunch_restaurant',
  'breakfast_restaurant',
  'pizza_restaurant',
  'hamburger_restaurant',
  'italian_restaurant',
  'mexican_restaurant',
  'chinese_restaurant',
  'japanese_restaurant',
  'indian_restaurant',
  'thai_restaurant',
  'greek_restaurant',
  'mediterranean_restaurant',
  'korean_restaurant',
  'vietnamese_restaurant',
  'french_restaurant',
  'steak_house',
  'fast_food_restaurant',
  'ice_cream_shop',
  'tea_house',
  'juice_bar',
  'snack_bar',
  'food_truck',
};

const _foodMenuCategoryWords = <String>{
  'food',
  'restaurant',
  'restaurante',
  'lanchonete',
  'bakery',
  'padaria',
  'cafe',
  'cafeteria',
  'pizzeria',
  'pizzaria',
  'pizza',
  'sorveteria',
  'bar',
  'burger',
  'hamburgueria',
  'food_court',
  'acai',
  'acaiteria',
  'espetinho',
  'meal',
  'sandwich',
  'sanduicheria',
  'coffee',
  'dessert',
  'donut',
  'juice',
  'sushi',
  'seafood',
  'peixaria',
  'churrascaria',
  'barbecue',
  'pastelaria',
  'confeitaria',
  'doceria',
  'marmita',
  'marmitaria',
  'rotisseria',
  'buffet',
  'food_truck',
  'creperia',
  'tapiocaria',
};

const _foodMenuCapabilityKeys = <String>{'food_menu', 'prepared_food_menu'};

String _normalizeFoodMenuCategory(String value) => value
    .trim()
    .toLowerCase()
    .replaceAll(RegExp(r'[àáâãä]'), 'a')
    .replaceAll(RegExp(r'[èéêë]'), 'e')
    .replaceAll(RegExp(r'[ìíîï]'), 'i')
    .replaceAll(RegExp(r'[òóôõö]'), 'o')
    .replaceAll(RegExp(r'[ùúûü]'), 'u')
    .replaceAll('ç', 'c')
    .replaceAll(RegExp(r'[^a-z0-9]+'), '_')
    .replaceAll(RegExp(r'^_+|_+$'), '');

bool isFoodMenuType(String value) {
  final normalized = _normalizeFoodMenuCategory(value);
  if (_foodMenuTypeIds.contains(normalized)) return true;
  return normalized.split('_').any(_foodMenuCategoryWords.contains);
}

bool isFoodMenuStore(StoreData store) =>
    store.hasPreparedFoodMenu ||
    isFoodMenuType(store.type) ||
    isFoodMenuType(store.businessCategoryId ?? '') ||
    isFoodMenuType(store.businessCategoryName ?? '') ||
    isFoodMenuType(store.categoryName ?? '') ||
    store.capabilities.any(_foodMenuCapabilityKeys.contains);
