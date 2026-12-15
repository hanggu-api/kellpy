# 🚀 Migration Plan: Go + PostgreSQL VPS for GPS Rides

## Overview
Migrating the VeloDireto backend from Cloudflare Workers (Node.js) to Go + PostgreSQL on a VPS for improved performance with GPS rides.

## Current Architecture
- **Language**: TypeScript/Node.js (Express)
- **Database**: Prisma → PostgreSQL (already configured) + D1 (SQLite for Cloudflare)
- **Real-time**: Cloudflare Durable Objects (RideRoom)
- **API Routes**: ~50+ routes in `/backend/src/routes/`
- **Quota Issue**: D1 free tier has daily row read limits causing 503 errors

## Target Architecture
- **Language**: Go 1.21+ with Gin web framework
- **Database**: PostgreSQL (managed or self-hosted)
- **Real-time**: Go + WebSocket/SSE for driver-location updates
- **GPS Tracking**: PostgreSQL with optimized indexes for geo queries

## Phase 1: VPS PostgreSQL Setup

### 1.1 Install PostgreSQL on VPS
```bash
# Ubuntu 22.04 example
sudo apt update
sudo apt install postgresql postgresql-contrib

# Create database and user
sudo -u postgres psql -c "CREATE DATABASE velodireto;"
sudo -u postgres psql -c "CREATE USER velodireto WITH PASSWORD 'strong-password';"
sudo -u postgres psql -c "GRANT ALL PRIVILEGES ON DATABASE velodireto TO velodireto;"
```

### 1.2 Configure PostgreSQL for Remote Access (optional)
```bash
# Allow local connections only (more secure)
pgsql.conf: listen_addresses = 'localhost'

# Or for remote access:
pgsql.conf: listen_addresses = '*'
# Add pg_hba.conf entry for velodireto user
```

### 1.3 Verify PostgreSQL is running
```bash
sudo systemctl enable postgresql
sudo systemctl start postgresql

# Test connection
psql -h localhost -U velodireto -d velodireto -c "SELECT 1;"
```

## Phase 2: Go Backend Initialization

### 2.1 Initialize Go Module
```bash
cd /home/irismar/uber/backend-go
go mod init github.com/velodireto/backend-go

# Install dependencies
go get github.com/gin-gonic/gin github.com/lib/pq golang.org/x/crypto
```

### 2.2 Directory Structure
```
backend-go/
├── cmd/
│   └── server/
│       └── main.go          # Entry point
├── internal/
│   ├── db/                  # Database connection
│   ├── api/                 # HTTP routes
│   ├── gps/                 # GPS tracking service
│   ├── auth/                # Authentication middleware
│   └── services/            # Business logic
├── pkg/
│   ├── models/              # Data models
│   └── utils/               # Utility functions
└── go.mod
```

## Phase 3: Core Database Migration

### 3.1 Key Prisma Models to Migrate
The following models from `prisma/schema.prisma` need PostgreSQL equivalents:

- `ServiceRequest` - Core ride tracking (lat/lng)
- `Provider` - Driver profiles
- `ServiceTracking` - Real-time location updates
- `ProviderLocation` - Current provider coordinates
- `User` - Client/provider users

### 3.2 GPS Location Schema
```go
// pkg/models/location.go
type Location struct {
ID        string `json:"id" db:"id"`
ProviderID string `json:"provider_id" db:"provider_id"`
Lat        float64 `json:"lat" db:"lat"`
Lng        float64 `json:"lng" db:"lng"`
Heading    float64 `json:"heading" db:"heading"`
SpeedKmh   float64 `json:"speed_kmh" db:"speed_kmh"`
UpdatedAt  time.Time `json:"updated_at" db:"updated_at"`
}

// Index for GPS queries
CREATE INDEX idx_provider_location_provider_id ON provider_locations (provider_id);
CREATE INDEX idx_provider_location_geo ON provider_locations USING GIST (point(lat, lng)); // PostGIS
```

## Phase 4: GPS Rides Implementation

### 4.1 Real-time Location Updates

**Flutter Driver → Go Server (POST /api/v1/gps-location)**
```go
// internal/api/gps.go
func SetupGPSRoutes(r *gin.RouterGroup, db *sql.DB) {
r.GET("/drivers/:id/location", func(c *gin.Context) {
location from PostgreSQL
ueryContext(
g, heading, speed_kmh, updated_at FROM provider_locations WHERE provider_id = $1 ORDER BY updated_at DESC LIMIT 1",
g float64
g float64
row.Scan(&loc.Lat, &loc.Lng, &loc.Heading, &loc.Speed, &loc.UpdatedAt); err != nil {
(404, gin.H{"error": "Location not found"})

(200, loc)
})

r.POST("/drivers/:id/location", func(c *gin.Context) {
put struct {
:"lat"`
g float64 `json:"lng"`
g float64 `json:"heading"`
:"speed"`
dJSON(&input); err != nil {
(400, gin.H{"error": "Invalid input"})

text(
SERT INTO provider_locations (provider_id, lat, lng, heading, speed_kmh, updated_at) VALUES ($1, $2, $3, $4, $5, NOW())",
put.Lat, input.Lng, input.Heading, input.Speed,
il {
(500, gin.H{"error": "Failed to update location"})

waiting clients
(200, gin.H{"status": "updated"})
})
}
```

### 4.2 Ride Tracking Query Optimization

**Query for nearby drivers (critical for GPS rides):**
```sql
-- Find drivers within 5km of a location
SELECT
pl.provider_id,
pl.lat,
pl.lng,
6371 * acos(
s(?)) * cos(radians(pl.lat)) * cos(radians(pl.lng) - radians(?)) +
(radians(?)) * sin(radians(pl.lat))
) AS distance
FROM provider_locations pl
WHERE pl.available = true
HAVING distance < 5
ORDER BY distance
LIMIT 10;
```

**With PostGIS extension:**
```sql
CREATE EXTENSION IF NOT EXISTS postgis;

SELECT
provider_id,
ST_Distance(
t(lng, lat)::geography,
t(?, ?)::geography
) AS distance
FROM provider_locations
WHERE available = true
AND ST_Distance(
t(lng, lat)::geography,
t(?, ?)::geography
) < 5000  -- 5km in meters
ORDER BY distance
LIMIT 10;
```

## Phase 5: API Routes Migration

### 5.1 Priority Routes for GPS Rides

1. `POST /api/v1/gps-location` - Driver location updates
2. `GET /api/v1/drivers/search` - Search nearby drivers
3. `GET /api/v1/service-requests/nearby` - Find rides near location
4. `POST /api/v1/service-requests` - Create new ride
5. `PATCH /api/v1/service-requests/:id/status` - Update ride status

### 5.2 Authentication Migration

The existing Express routes use `requireAuth` middleware. In Go:
```go
// internal/api/middleware/auth.go
func AuthMiddleware() gin.HandlerFunc {
return func(c *gin.Context) {
")
(401, gin.H{"error": "Missing authorization header"})


String := strings.TrimPrefix(authHeader, "Bearer ")
String, &jwtClaims{}, func(t *jwt.Token) (interface{}, error) {
 []byte(os.Getenv("JWT_SECRET")),
il || !claims.Valid {
(401, gin.H{"error": "Invalid token"})

ext()
}
}
```

## Phase 6: Deployment to VPS

### 6.1 Build Go Binary
```bash
cd /home/irismar/uber/backend-go
CGO_ENABLED=0 go build -o velodireto-backend ./cmd/server
```

### 6.2 Docker Deployment (recommended)
```Dockerfile
FROM golang:1.21-alpine AS builder

WORKDIR /app
COPY go.mod go.sum ./
RUN go mod download

COPY . .
RUN CGO_ENABLED=0 go build -o velodireto-backend ./cmd/server

FROM alpine:latest
RUN apk --no-add --update-cache ca-certificates

WORKDIR /root/
COPY --from=builder /app/velodireto-backend .

EXPOSE 8080
ENTRYPOINT ["/root/velodireto-backend"]
```

```bash
# Build and run
docker build -t velodireto/backend .
docker run -d \
  --name velodireto-backend \
  -p 8080:8080 \
  -e DB_HOST=localhost \
  -e DB_PORT=5432 \
  -e DB_USER=velodireto \
  -e DB_PASSWORD="strong-password" \
  -e DB_NAME=velodireto \
  velodireto/backend
```

### 6.3 Systemd Service (native)
```bash
# Create service file
cat > /etc/systemd/system/velodireto.service << 'EOF'
[Unit]
Description=VeloDireto Backend Service
After=postgresql.service

[Service]
Type=simple
ExecStart=/home/irismar/uber/backend-go/velodireto-backend
Restart=always
RestartSec=5
EnvironmentFile=/home/irismar/uber/backend-go/.env

[Install]
WantedBy=multi-user.target
