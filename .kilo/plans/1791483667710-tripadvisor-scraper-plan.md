# TripAdvisor Scraper Implementation Plan

## Project Overview
Create a comprehensive web scraper to extract ALL data from TripAdvisor for:
- **Restaurants**: https://www.tripadvisor.com.br/Restaurants-g303334-Imperatriz_State_of_Maranhao.html
- **Hotels**: https://www.tripadvisor.com.br/Hotels-g303334-Imperatriz_State_of_Maranhao-Hotels.html

Target: Cloudflare D1 database (remote backend) via existing `ImportedPlace` table + new tables for reviews, photos, menus.

---

## Architecture Decisions

### 1. Scraping Technology
**Decision**: Use **Selenium WebDriver** (already installed: v4.50.0) with Chrome/Chromium in headless mode.
- Rationale: TripAdvisor is heavily JavaScript-rendered; requests+BeautifulSoup won't work
- Already available in project dependencies
- Handles dynamic content, lazy-loaded images, infinite scroll, pagination

### 2. Database Schema Extensions
**Decision**: Add new tables to D1 for rich TripAdvisor data while keeping `ImportedPlace` as the main entity.

#### New Tables (to be added via migration):

```sql
-- TripAdvisor Place Details (extends ImportedPlace)
CREATE TABLE "TripAdvisorPlace" (
    "id" TEXT NOT NULL PRIMARY KEY,
    "importedPlaceId" TEXT NOT NULL REFERENCES "ImportedPlace"("id") ON DELETE CASCADE,
    "tripadvisorId" TEXT NOT NULL UNIQUE,  -- e.g., "d303334-r123456"
    "url" TEXT NOT NULL,
    "priceRange" TEXT,
    "cuisines" TEXT,  -- JSON array for restaurants
    "meals" TEXT,     -- JSON array: ["Breakfast", "Lunch", "Dinner"]
    "features" TEXT,  -- JSON array: ["Reservations", "Takeout", "Delivery"]
    "dietaryRestrictions" TEXT,  -- JSON array
    "awards" TEXT,    -- JSON array of awards/badges
    "ranking" TEXT,   -- e.g., "#5 of 120 Restaurants in Imperatriz"
    "rawData" TEXT,   -- Full raw JSON for future parsing
    "scrapedAt" TEXT NOT NULL DEFAULT CURRENT_TIMESTAMP,
    "updatedAt" TEXT NOT NULL
);

CREATE INDEX "TripAdvisorPlace_importedPlaceId_idx" ON "TripAdvisorPlace"("importedPlaceId");

-- Reviews
CREATE TABLE "TripAdvisorReview" (
    "id" TEXT NOT NULL PRIMARY KEY,
    "tripadvisorPlaceId" TEXT NOT NULL REFERENCES "TripAdvisorPlace"("id") ON DELETE CASCADE,
    "reviewId" TEXT NOT NULL,  -- TripAdvisor's internal review ID
    "authorName" TEXT,
    "authorLocation" TEXT,
    "authorContributionCount" INTEGER,
    "authorHelpfulVotes" INTEGER,
    "rating" INTEGER NOT NULL,  -- 1-5
    "title" TEXT,
    "text" TEXT,
    "date" TEXT,  -- ISO date string
    "visitDate" TEXT,  -- When they visited (e.g., "October 2024")
    "photos" TEXT,  -- JSON array of photo URLs
    "isVerified" INTEGER DEFAULT 0,
    "language" TEXT DEFAULT 'pt',
    "rawData" TEXT,
    "scrapedAt" TEXT NOT NULL DEFAULT CURRENT_TIMESTAMP
);

CREATE INDEX "TripAdvisorReview_tripadvisorPlaceId_idx" ON "TripAdvisorReview"("tripadvisorPlaceId");
CREATE INDEX "TripAdvisorReview_rating_idx" ON "TripAdvisorReview"("rating");
CREATE INDEX "TripAdvisorReview_date_idx" ON "TripAdvisorReview"("date");

-- Photos
CREATE TABLE "TripAdvisorPhoto" (
    "id" TEXT NOT NULL PRIMARY KEY,
    "tripadvisorPlaceId" TEXT NOT NULL REFERENCES "TripAdvisorPlace"("id") ON DELETE CASCADE,
    "photoId" TEXT NOT NULL,  -- TripAdvisor's photo ID
    "url" TEXT NOT NULL,
    "thumbnailUrl" TEXT,
    "caption" TEXT,
    "authorName" TEXT,
    "authorLocation" TEXT,
    "date" TEXT,
    "type" TEXT,  -- "management", "traveler", "menu", "interior", "exterior", "food", "room", etc.
    "width" INTEGER,
    "height" INTEGER,
    "rawData" TEXT,
    "scrapedAt" TEXT NOT NULL DEFAULT CURRENT_TIMESTAMP
);

CREATE INDEX "TripAdvisorPhoto_tripadvisorPlaceId_idx" ON "TripAdvisorPhoto"("tripadvisorPlaceId");
CREATE INDEX "TripAdvisorPhoto_type_idx" ON "TripAdvisorPhoto"("type");

-- Restaurant Menus (only for restaurants)
CREATE TABLE "TripAdvisorMenu" (
    "id" TEXT NOT NULL PRIMARY KEY,
    "tripadvisorPlaceId" TEXT NOT NULL REFERENCES "TripAdvisorPlace"("id") ON DELETE CASCADE,
    "sectionName" TEXT,  -- e.g., "Appetizers", "Main Courses", "Desserts"
    "itemName" TEXT NOT NULL,
    "description" TEXT,
    "price" TEXT,  -- Keep as string to handle "R$ 45,00" etc.
    "currency" TEXT DEFAULT 'BRL',
    "isVegetarian" INTEGER DEFAULT 0,
    "isVegan" INTEGER DEFAULT 0,
    "isGlutenFree" INTEGER DEFAULT 0,
    "isSpicy" INTEGER DEFAULT 0,
    "photoUrl" TEXT,
    "sortOrder" INTEGER DEFAULT 0,
    "rawData" TEXT,
    "scrapedAt" TEXT NOT NULL DEFAULT CURRENT_TIMESTAMP
);

CREATE INDEX "TripAdvisorMenu_tripadvisorPlaceId_idx" ON "TripAdvisorMenu"("tripadvisorPlaceId");

-- Hotel Amenities (only for hotels)
CREATE TABLE "TripAdvisorHotelAmenity" (
    "id" TEXT NOT NULL PRIMARY KEY,
    "tripadvisorPlaceId" TEXT NOT NULL REFERENCES "TripAdvisorPlace"("id") ON DELETE CASCADE,
    "category" TEXT,  -- e.g., "Internet", "Pool", "Fitness", "Parking"
    "amenity" TEXT NOT NULL,
    "details" TEXT,
    "isIncluded" INTEGER DEFAULT 1,
    "rawData" TEXT,
    "scrapedAt" TEXT NOT NULL DEFAULT CURRENT_TIMESTAMP
);

CREATE INDEX "TripAdvisorHotelAmenity_tripadvisorPlaceId_idx" ON "TripAdvisorHotelAmenity"("tripadvisorPlaceId");
```

### 3. Data Flow
```
TripAdvisor URLs
    │
    ▼
Selenium Scraper (scrape_tripadvisor.py)
    │
    ├──▶ Restaurant Listing Pages (pagination)
    │       │
    │       ▼
    │   Individual Restaurant Pages
    │       │
    │       ├──▶ Basic Info + Location
    │       ├──▶ Photos (all pages)
    │       ├──▶ Reviews (all pages, with "More" expansion)
    │       └──▶ Menu (if available)
    │
    └──▶ Hotel Listing Pages (pagination)
            │
            ▼
        Individual Hotel Pages
            │
            ├──▶ Basic Info + Location
            ├──▶ Photos (all pages)
            ├──▶ Reviews (all pages)
            └──▶ Amenities
    │
    ▼
Data Transformers (normalize to DB schema)
    │
    ▼
Cloudflare D1 Writer (reuse existing CloudflareD1Store pattern)
    │
    ├──▶ ImportedPlace (main entity)
    ├──▶ TripAdvisorPlace (extended details)
    ├──▶ TripAdvisorReview
    ├──▶ TripAdvisorPhoto
    ├──▶ TripAdvisorMenu (restaurants only)
    └──▶ TripAdvisorHotelAmenity (hotels only)
```

---

## Implementation Tasks

### Phase 1: Core Scraper Infrastructure
- [ ] Create `scraper_tripadvisor.py` module
- [ ] Implement `TripAdvisorClient` class with Selenium WebDriver management
- [ ] Add anti-detection measures (random delays, user agent rotation, stealth mode)
- [ ] Implement pagination handler for listing pages
- [ ] Implement "Load More" / infinite scroll handler for reviews/photos

### Phase 2: Restaurant Scraping
- [ ] Scrape restaurant listing pages (all pages)
- [ ] Extract restaurant URLs from listing
- [ ] Scrape individual restaurant detail page:
  - [ ] Name, address, phone, website, coordinates
  - [ ] Rating, review count, price range, cuisines
  - [ ] Opening hours
  - [ ] Meals served, features, dietary restrictions
  - [ ] Awards/rankings
- [ ] Scrape ALL photos (pagination + lazy load)
- [ ] Scrape ALL reviews (pagination + "More" buttons for full text)
- [ ] Scrape menu (if "Menu" tab exists)

### Phase 3: Hotel Scraping
- [ ] Scrape hotel listing pages (all pages)
- [ ] Extract hotel URLs from listing
- [ ] Scrape individual hotel detail page:
  - [ ] Name, address, phone, website, coordinates
  - [ ] Rating, review count, price range, hotel class
  - [ ] Check-in/out times
  - [ ] Hotel style/themes, languages spoken
- [ ] Scrape ALL photos (pagination + categories)
- [ ] Scrape ALL reviews
- [ ] Scrape amenities (organized by category)

### Phase 4: Database Integration
- [ ] Create migration file for new tables (0014_tripadvisor_tables.sql)
- [ ] Create `TripAdvisorD1Writer` class extending `CloudflareD1Store` pattern
- [ ] Implement upsert logic for all tables with proper deduplication
- [ ] Handle foreign key relationships
- [ ] Batch inserts for performance

### Phase 5: CLI & Orchestration
- [ ] Create `scrape_tripadvisor.py` CLI entry point
- [ ] Add arguments: `--type restaurant|hotel|both`, `--max-pages`, `--max-reviews`, `--max-photos`, `--dry-run`
- [ ] Add resume capability (checkpoint progress)
- [ ] Add progress logging and stats
- [ ] Integrate with existing budget/economy system

### Phase 6: Testing & Validation
- [ ] Test with 1-2 listing pages first
- [ ] Verify data quality in D1
- [ ] Test autocomplete endpoint with new data
- [ ] Handle edge cases (closed places, missing data, layout changes)

---

## Key Technical Challenges & Solutions

| Challenge | Solution |
|-----------|----------|
| **JavaScript rendering** | Selenium with explicit waits |
| **Anti-bot measures** | Random delays (2-5s), stealth mode, rotating user agents |
| **Infinite scroll / "Load More"** | JavaScript scroll + wait for new elements |
| **Review "More" expansion** | Click "More" buttons before extracting text |
| **Photo lazy loading** | Scroll to trigger load, wait for images |
| **Pagination detection** | Check for "Next" button disabled state |
| **Coordinate extraction** | Parse from meta tags or map embed |
| **Rate limiting** | Configurable delays, respect robots.txt |
| **Schema changes** | Versioned migrations, backward compatible |

---

## Selectors & Page Structure (TripAdvisor BR)

### Restaurant Listing Page
- Container: `[data-testid="property-card"]` or `.property-card`
- Link: `a[data-testid="title-link"]` or `.property-title a`
- Pagination: `a[data-testid="pagination-next"]` or `.pagination .next`

### Restaurant Detail Page
- Name: `h1[data-testid="restaurant-name"]` or `h1#HEADING`
- Rating: `[data-testid="rating-bubble"]` or `.rating`
- Address: `[data-testid="address"]` or `.address`
- Phone: `[data-testid="phone"]` or `.phone`
- Website: `[data-testid="website"]` or `.website`
- Price range: `[data-testid="price-range"]`
- Cuisines: `[data-testid="cuisines"]`
- Opening hours: `[data-testid="hours"]` or `.hours`
- Coordinates: Meta tags `og:latitude`, `og:longitude` or map iframe
- Photos tab: `[data-tab="photos"]`
- Reviews tab: `[data-tab="reviews"]`
- Menu tab: `[data-tab="menu"]`

### Review Elements
- Container: `[data-testid="review-card"]` or `.review-container`
- Rating: `[data-testid="bubble-rating"]`
- Title: `[data-testid="review-title"]`
- Text: `[data-testid="review-text"]` (may have "More" button)
- Date: `[data-testid="review-date"]`
- Author: `[data-testid="author-name"]`
- Photos in review: `[data-testid="review-photo"]`

### Photo Elements
- Grid: `[data-testid="photo-grid"]` or `.photo-grid`
- Image: `img[data-testid="photo-image"]`
- Pagination: `[data-testid="photo-pagination-next"]`

---

## Configuration (.env additions)
```bash
# TripAdvisor Scraper
TRIPADVISOR_DELAY_MIN=3
TRIPADVISOR_DELAY_MAX=8
TRIPADVISOR_MAX_RETRIES=3
TRIPADVISOR_HEADLESS=true
TRIPADVISOR_USER_AGENTS="Mozilla/5.0 (Windows NT 10.0; Win64; x64) AppleWebKit/537.36..."
```

---

## Validation Criteria

1. **Completeness**: All listing pages scraped (verify count matches TripAdvisor)
2. **Data Quality**:
   - >95% places have coordinates
   - >90% places have phone/website
   - All reviews have rating + text
   - Photos have valid URLs
3. **Database Integrity**:
   - No duplicate `tripadvisorId` in TripAdvisorPlace
   - All FK references valid
   - Batch insert success rate >99%
4. **Autocomplete Integration**: New places appear in `/api/places/autocomplete`
5. **Performance**: < 30 min for full Imperatriz scrape

---

## Open Questions

1. **Maximum pages to scrape**: Scrape ALL pages or limit? (Recommend: ALL with `--max-pages` override)
2. **Review depth**: Scrape ALL reviews per place or limit? (Recommend: ALL with `--max-reviews-per-place` override)
3. **Photo depth**: All photos or limit? (Recommend: ALL with `--max-photos-per-place`)
4. **Menu scraping priority**: Only if Menu tab visible, or also try hidden menu API?
5. **Hotel class/star rating**: TripAdvisor shows "Traveler Rating" not official stars - how to store?
6. **Language**: Scrape Portuguese reviews only or all languages? (Recommend: All, store `language` field)
7. **Closed/permanent closed detection**: How to identify? (Check for "Permanently Closed" badge)

---

## Dependencies & Prerequisites

- [ ] Chrome/Chromium installed on target machine
- [ ] ChromeDriver compatible version (Selenium 4 manages this automatically)
- [ ] Cloudflare D1 credentials configured (already in .env)
- [ ] Run migration 0014 before first scrape

---

## Rollout Plan

1. **Dev**: Test with 1 restaurant page + 1 hotel page
2. **Staging**: Full scrape with `--max-pages 5` for validation
3. **Production**: Full scrape with resume capability
4. **Monitor**: Check D1 for data quality, fix any schema issues
5. **Autocomplete**: Verify new data appears in frontend search