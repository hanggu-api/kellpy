# Food social feed

Every client-facing route for a business with a prepared-food menu opens this
feed instead of the traditional storefront, including discovery, search,
favorites, public store links, and address autocomplete. This applies to
prepared-food business categories such as restaurants, fast food, bakeries,
cafes, pizzerias, ice-cream shops, and food courts. A mixed business with a
prepared-food menu uses the feed for its entire customer storefront; the
merchant storefront remains available for catalog and menu management.
For other business categories, the merchant can enable the prepared-food menu
in store settings; this choice is stored on the store and included in customer
feed, search, and route classification. Apply
`cloudflare_migrations/1074_prepared_food_menu.sql` before deploying this
setting.

Restaurant categories stay in the profile header and filter feed posts in
place. They do not navigate to the traditional catalog page.

The client food home screen is a nearby feed of active restaurant dishes.
Existing store search and category filters remain available from the search
action. Each post uses the existing product as its source of truth for price,
availability, options, and ordering.

All endpoints below are under `/api/v1`. The feed requires an authenticated
`CLIENT`; comment reading is public, while creating, replying, and supporting
comments requires an authenticated `CLIENT`.

## Feed

`GET /client/food-feed?lat=-5.52&lng=-47.48&limit=20&offset=0`

Add `placeId={placeId}` to return posts from one restaurant, as used when
opening a restaurant from discovery.

Coordinates are required; `limit` defaults to 20 and is capped at 30.
`offset` defaults to 0. The Worker returns active food/restaurant products with
an image or uploaded media, within its current 20 km-per-axis geographic
window, newest first.

Each item contains the product, its store profile and location, distance,
verified review summary, like/comment counts, and whether the client liked it.
`hasMore` and `nextOffset` support pagination. Product media preserves its
stored order; the Flutter client advances image carousels only by user
interaction and plays a video only while it is visible, muted by default.

## Likes

- `PUT /client/food-products/{productId}/like` — like a product.
- `DELETE /client/food-products/{productId}/like` — remove the like.

Both operations are idempotent and return `{ "productId": "...", "liked": true
}` with the resulting state.

## Comments

- `GET /client/food-products/{productId}/comments` — list the latest 50
  top-level comments and their replies for anyone, capped at 250 records.
- `POST /client/food-products/{productId}/comments` — create a comment with
  JSON body `{ "comment": "...", "parentId": "...", "uploadSessionId": "..." }`.
- `PUT|DELETE /client/food-comments/{commentId}/like` — add or remove one
  support from the signed-in client.
- `POST /client/food-products/{productId}/comments/uploads` — start an
  authenticated multipart attachment upload; upload parts to
  `/comments/uploads/{sessionId}/parts/{partNumber}`, then POST to
  `/comments/uploads/{sessionId}/complete`.

Comment text is trimmed, must contain 1–500 characters, and is checked against
the active prohibited-word list both while composing and on the server. Replies
are limited to one level. A comment may have one JPG/PNG/WEBP image up to 5 MB
or one MP4/QuickTime video up to 50 MB and 60 seconds; the Worker checks the
file signature and video duration before accepting it. Social comments are
separate from verified product reviews; a review rating remains tied to the
existing completed-order eligibility rules.

The Cloudflare D1 schema is additive: likes/comments are in
`cloudflare_migrations/1065_food_social_interactions.sql`; replies, support,
and upload sessions are in
`cloudflare_migrations/1066_food_comment_interactions.sql`. Apply migrations
through the project's reviewed migration process before deploying a Worker
that uses the new routes.

## Fumaça matrix and branch

The Beira Rio store is the menu matrix and Vila Lobão is its branch. Both are
managed by the same merchant account, while store selection keeps orders,
delivery settings, and store operations scoped to the selected location.
Category definitions, product names, descriptions, featured status, and main
images are maintained at the matrix and synchronized to the branch. Product
and variant prices, product availability, and inventory remain specific to
each location. Apply
`cloudflare_migrations/1075_fumaca_branch_network.sql` before deploying the
Worker's shared-catalog behavior.
