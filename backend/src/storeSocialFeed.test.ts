import { describe, expect, it } from "vitest";
import type { D1Database } from "@cloudflare/workers-types";

import { handleStorefrontRequest } from "./storefrontWorker";

const feedRow = {
  id: "product-1",
  name: "Smash da casa",
  description: "Hambúrguer artesanal",
  priceCents: 2890,
  compareAtPriceCents: null,
  promotionId: null,
  promotionName: null,
  promotionEndsAt: null,
  imageUrl: null,
  featured: 1,
  categoryId: "category-1",
  category: "Lanches",
  ratingAvg: 4.9,
  ratingCount: 12,
  storeId: "store-1",
  storeSlug: "smille-foods",
  storeType: "fast_food",
  storeName: "Smille Foods",
  storeDescription: "Lanches artesanais",
  storeWhatsapp: null,
  storeDeliveryEnabled: 1,
  storeLat: -5.52,
  storeLng: -47.48,
  storeAddress: "Centro",
  storeNeighborhood: null,
  storeCity: "Imperatriz",
  storeState: "MA",
  storePhone: null,
  likeCount: 7,
  commentCount: 2,
  likedByMe: 1,
};

function createEnvironment(options: {
  feedRows?: Array<Record<string, unknown>>;
  mediaRows?: Array<Record<string, unknown>>;
  comments?: Array<Record<string, unknown>>;
  productExists?: boolean;
  commentExists?: boolean;
  parentExists?: boolean;
  prohibitedTerms?: string[];
} = {}) {
  const statements: Array<{ sql: string; values: unknown[] }> = [];
  const queries: string[] = [];
  const feedBindings: unknown[][] = [];
  const database = {
    prepare(sql: string) {
      queries.push(sql);
      const statement = {
        values: [] as unknown[],
        bind(...values: unknown[]) {
          statement.values = values;
          return statement;
        },
        async first() {
          if (sql.includes('FROM "StoreProduct" product')) {
            return options.productExists === false ? null : { id: "product-1" };
          }
          if (sql.includes('FROM "StoreProductComment" comment')) {
            return options.commentExists === false ? null : { id: "comment-1" };
          }
          if (sql.includes('FROM "StoreProductComment"')) {
            return options.parentExists === false ? null : { id: "comment-1" };
          }
          return null;
        },
        async all() {
          if (sql.includes('FROM "ProhibitedChatTerm"')) {
            return {
              results: (options.prohibitedTerms ?? []).map((normalizedTerm) => ({
                normalizedTerm,
              })),
            };
          }
          if (sql === 'PRAGMA table_info("ImportedPlace")') {
            return {
              results: [
                "description",
                "neighborhood",
                "phone",
                "active",
                "lat",
                "lng",
                "address",
                "city",
                "state",
              ].map((name) => ({ name })),
            };
          }
          if (sql === 'PRAGMA table_info("Store")') {
            return {
              results: ["description", "whatsapp", "logoImage"].map((name) => ({
                name,
              })),
            };
          }
          if (sql.includes('FROM "StoreProduct" product')) {
            feedBindings.push(statement.values);
            return { results: options.feedRows ?? [feedRow] };
          }
          if (sql.includes('FROM "StoreProductMedia"')) {
            return { results: options.mediaRows ?? [] };
          }
          if (sql.includes('FROM "StoreProductComment"')) {
            return {
              results:
                options.comments ??
                [
                  {
                    id: "comment-1",
                    productId: "product-1",
                    comment: "Quero experimentar!",
                    createdAt: "2026-11-25T10:00:00.000Z",
                    authorName: "Marina",
                    authorAvatarUrl: null,
                  },
                ],
            };
          }
          return { results: [] };
        },
        async run() {
          statements.push({ sql, values: statement.values });
          return { meta: { changes: 1 } };
        },
      };
      return statement;
    },
  };
  return {
    env: { DB: database as unknown as D1Database },
    queries,
    statements,
    feedBindings,
  };
}

function respond(body: unknown, status = 200): Response {
  return Response.json(body, { status });
}

describe("Client food social feed", () => {
  it("returns nearby food posts with media, interaction counts, and client like state", async () => {
    const environment = createEnvironment({
      mediaRows: [
        {
          id: "media-video",
          productId: "product-1",
          mediaType: "VIDEO",
          url: "https://api.example/api/v1/store-media/media-video",
          contentType: "video/mp4",
          sizeBytes: 1200,
          durationMs: 15000,
          position: 0,
        },
      ],
    });

    const response = await handleStorefrontRequest(
      new Request(
        "https://api.example/api/v1/client/food-feed?lat=-5.52&lng=-47.48&limit=1&offset=0",
      ),
      environment.env,
      "/client/food-feed",
      { id: "client-1", role: "CLIENT" },
      respond,
    );

    expect(response?.status).toBe(200);
    await expect(response!.json()).resolves.toMatchObject({
      items: [
        {
          product: {
            id: "product-1",
            name: "Smash da casa",
            ratingAvg: 4.9,
            ratingCount: 12,
            media: [{ id: "media-video", mediaType: "VIDEO" }],
          },
          store: { id: "store-1", name: "Smille Foods" },
          likeCount: 7,
          commentCount: 2,
          likedByMe: true,
        },
      ],
      hasMore: false,
      nextOffset: 1,
    });
    const feedQuery = environment.queries.find((query) =>
      query.includes('FROM "StoreProduct" product'),
    );
    expect(feedQuery).toContain(`store."type" IN ('food','restaurant')`);
    expect(feedQuery).toContain("'fast_food'");
    expect(feedQuery).toContain('"businessCategoryId"');
    expect(feedQuery).toContain('store."hasPreparedFoodMenu"=1');
    expect(feedQuery).toContain('product."active"=1');
    expect(feedQuery).toContain('"StoreProductLike"');
    expect(feedQuery).toContain('"StoreProductComment"');
  });

  it("filters feed posts to the requested restaurant", async () => {
    const environment = createEnvironment();
    const response = await handleStorefrontRequest(
      new Request(
        "https://api.example/api/v1/client/food-feed?lat=-5.52&lng=-47.48&placeId=place-1",
      ),
      environment.env,
      "/client/food-feed",
      { id: "client-1", role: "CLIENT" },
      respond,
    );

    expect(response?.status).toBe(200);
    const feedQuery = environment.queries.find((query) =>
      query.includes('FROM "StoreProduct" product'),
    );
    expect(feedQuery).toContain('AND (? IS NULL OR store."placeId"=?)');
    expect(environment.feedBindings[0]).toContain("place-1");
  });

  it("rejects malformed feed coordinates and non-client callers", async () => {
    const invalid = createEnvironment();
    const invalidResponse = await handleStorefrontRequest(
      new Request(
        "https://api.example/api/v1/client/food-feed?lat=91&lng=-47.48",
      ),
      invalid.env,
      "/client/food-feed",
      { id: "client-1", role: "CLIENT" },
      respond,
    );
    expect(invalidResponse?.status).toBe(400);

    const invalidStoreFilter = createEnvironment();
    const invalidStoreFilterResponse = await handleStorefrontRequest(
      new Request(
        "https://api.example/api/v1/client/food-feed?lat=-5.52&lng=-47.48&placeId=",
      ),
      invalidStoreFilter.env,
      "/client/food-feed",
      { id: "client-1", role: "CLIENT" },
      respond,
    );
    expect(invalidStoreFilterResponse?.status).toBe(400);

    const provider = createEnvironment();
    const forbiddenResponse = await handleStorefrontRequest(
      new Request(
        "https://api.example/api/v1/client/food-feed?lat=-5.52&lng=-47.48",
      ),
      provider.env,
      "/client/food-feed",
      { id: "provider-1", role: "PROVIDER" },
      respond,
    );
    expect(forbiddenResponse?.status).toBe(403);
  });

  it("lets a client like an active food product idempotently", async () => {
    const environment = createEnvironment();
    const response = await handleStorefrontRequest(
      new Request(
        "https://api.example/api/v1/client/food-products/product-1/like",
        { method: "PUT" },
      ),
      environment.env,
      "/client/food-products/product-1/like",
      { id: "client-1", role: "CLIENT" },
      respond,
    );

    expect(response?.status).toBe(200);
    await expect(response!.json()).resolves.toEqual({
      productId: "product-1",
      liked: true,
    });
    expect(environment.statements[0]?.sql).toContain(
      'INSERT OR IGNORE INTO "StoreProductLike"',
    );
    expect(environment.statements[0]?.values).toEqual([
      "client-1",
      "product-1",
      expect.any(String),
    ]);
  });

  it("rejects likes and comments from non-clients or for missing products", async () => {
    const nonClient = createEnvironment();
    const forbiddenLike = await handleStorefrontRequest(
      new Request(
        "https://api.example/api/v1/client/food-products/product-1/like",
        { method: "PUT" },
      ),
      nonClient.env,
      "/client/food-products/product-1/like",
      { id: "provider-1", role: "PROVIDER" },
      respond,
    );
    expect(forbiddenLike?.status).toBe(403);

    const missingProduct = createEnvironment({ productExists: false });
    const missingComment = await handleStorefrontRequest(
      new Request(
        "https://api.example/api/v1/client/food-products/missing/comments",
        {
          method: "POST",
          headers: { "Content-Type": "application/json" },
          body: JSON.stringify({ comment: "Bom!" }),
        },
      ),
      missingProduct.env,
      "/client/food-products/missing/comments",
      { id: "client-1", role: "CLIENT" },
      respond,
    );
    expect(missingComment?.status).toBe(404);
  });

  it("lets visitors read comments and validates newly submitted comment text", async () => {
    const environment = createEnvironment();
    const listResponse = await handleStorefrontRequest(
      new Request(
        "https://api.example/api/v1/client/food-products/product-1/comments",
      ),
      environment.env,
      "/client/food-products/product-1/comments",
      { id: "", role: "PUBLIC" },
      respond,
    );
    expect(listResponse?.status).toBe(200);
    await expect(listResponse!.json()).resolves.toMatchObject({
      comments: [
        {
          id: "comment-1",
          authorName: "Marina",
          likedByMe: false,
          attachmentUrl: null,
        },
      ],
    });

    const invalidComment = await handleStorefrontRequest(
      new Request(
        "https://api.example/api/v1/client/food-products/product-1/comments",
        {
          method: "POST",
          headers: { "Content-Type": "application/json" },
          body: JSON.stringify({ comment: "   " }),
        },
      ),
      environment.env,
      "/client/food-products/product-1/comments",
      { id: "client-1", role: "CLIENT" },
      respond,
    );
    expect(invalidComment?.status).toBe(400);
    expect(environment.statements).toHaveLength(0);
  });

  it("blocks prohibited comment text and rejects unauthenticated interactions", async () => {
    const moderated = createEnvironment({ prohibitedTerms: ["palavra ruim"] });
    const rejected = await handleStorefrontRequest(
      new Request(
        "https://api.example/api/v1/client/food-products/product-1/comments",
        {
          method: "POST",
          headers: { "Content-Type": "application/json" },
          body: JSON.stringify({ comment: "Uma palavra ruim aqui" }),
        },
      ),
      moderated.env,
      "/client/food-products/product-1/comments",
      { id: "client-1", role: "CLIENT" },
      respond,
    );
    expect(rejected?.status).toBe(422);
    expect(moderated.statements).toHaveLength(0);

    const publicPost = await handleStorefrontRequest(
      new Request(
        "https://api.example/api/v1/client/food-products/product-1/comments",
        {
          method: "POST",
          headers: { "Content-Type": "application/json" },
          body: JSON.stringify({ comment: "Bom prato" }),
        },
      ),
      createEnvironment().env,
      "/client/food-products/product-1/comments",
      { id: "", role: "PUBLIC" },
      respond,
    );
    expect(publicPost?.status).toBe(403);
  });

  it("allows a client to reply to a top-level comment and toggle support", async () => {
    const environment = createEnvironment();
    const reply = await handleStorefrontRequest(
      new Request(
        "https://api.example/api/v1/client/food-products/product-1/comments",
        {
          method: "POST",
          headers: { "Content-Type": "application/json" },
          body: JSON.stringify({
            comment: "Também gostei!",
            parentId: "comment-1",
          }),
        },
      ),
      environment.env,
      "/client/food-products/product-1/comments",
      { id: "client-1", role: "CLIENT" },
      respond,
    );
    expect(reply?.status).toBe(201);
    expect(environment.statements[0]?.values).toContain("comment-1");

    const liked = await handleStorefrontRequest(
      new Request(
        "https://api.example/api/v1/client/food-comments/comment-1/like",
        { method: "PUT" },
      ),
      environment.env,
      "/client/food-comments/comment-1/like",
      { id: "client-1", role: "CLIENT" },
      respond,
    );
    expect(liked?.status).toBe(200);
    expect(environment.statements[1]?.sql).toContain(
      'INSERT OR IGNORE INTO "StoreProductCommentLike"',
    );
  });
});
