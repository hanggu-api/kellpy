ALTER TABLE "Store"
  ADD COLUMN "hasPreparedFoodMenu" INTEGER NOT NULL DEFAULT 0;

UPDATE "Store"
SET "hasPreparedFoodMenu" = 1
WHERE lower("type") IN (
  'food','restaurant','fast_food','bakery','cafe','pizzeria','ice_cream',
  'bar','burger','pizza','pub_bar','pub_&_bar','food_court','acai',
  'espetinho','meal_takeaway','meal_delivery','sandwich_shop','coffee_shop',
  'dessert_shop','donut_shop','juice_shop','sushi_restaurant',
  'seafood_restaurant','brunch_restaurant','breakfast_restaurant',
  'pizza_restaurant','hamburger_restaurant','italian_restaurant',
  'mexican_restaurant','chinese_restaurant','japanese_restaurant',
  'indian_restaurant','thai_restaurant','greek_restaurant',
  'mediterranean_restaurant','korean_restaurant','vietnamese_restaurant',
  'french_restaurant','steak_house','fast_food_restaurant','ice_cream_shop',
  'tea_house','juice_bar','snack_bar','food_truck'
)
OR lower(COALESCE("businessCategoryId",'')) IN (
  'restaurant','fast_food','bakery','cafe','pizzeria','ice_cream','bar'
);
