package api

import (
	"database/sql"
	"net/http"

	"github.com/gin-gonic/gin"
)

// SetupGPSRoutes configures GPS tracking routes
func SetupGPSRoutes(r *gin.RouterGroup, db *sql.DB) {
	// Get driver's current location
	r.GET("/drivers/:id/location", func(c *gin.Context) {
		providerID := c.Param("id")

		row := db.QueryRowContext(c.Request.Context(),
			"SELECT lat, lng, heading, speed_kmh, updated_at FROM provider_locations WHERE provider_id = $1 ORDER BY updated_at DESC LIMIT 1",
			providerID,
		)

		var loc struct {
			Lat       float64 `json:"lat"`
			Lng       float64 `json:"lng"`
			Heading   float64 `json:"heading"`
			Speed     float64 `json:"speed"`
			UpdatedAt string  `json:"updated_at"`
		}

		if err := row.Scan(&loc.Lat, &loc.Lng, &loc.Heading, &loc.Speed, &loc.UpdatedAt); err != nil {
			if err == sql.ErrNoRows {
				c.JSON(http.StatusNotFound, gin.H{"error": "Location not found"})
			} else {
				c.JSON(http.StatusInternalServerError, gin.H{"error": "Database error"})
			}
			return
		}

		c.JSON(http.StatusOK, loc)
	})

	// Update driver's location
	r.POST("/drivers/:id/location", func(c *gin.Context) {
		providerID := c.Param("id")

		var input struct {
			Lat     float64 `json:"lat" binding:"required"`
			Lng     float64 `json:"lng" binding:"required"`
			Heading float64 `json:"heading"`
			Speed   float64 `json:"speed"`
		}

		if err := c.ShouldBindJSON(&input); err != nil {
			c.JSON(http.StatusBadRequest, gin.H{"error": "Invalid input"})
			return
		}

		_, err := db.ExecContext(c.Request.Context(),
			`INSERT INTO provider_locations (provider_id, lat, lng, heading, speed_kmh, updated_at)
			 VALUES ($1, $2, $3, $4, $5, NOW())
			 ON CONFLICT (provider_id) DO UPDATE SET
			 lat = EXCLUDED.lat,
			 lng = EXCLUDED.lng,
			 heading = EXCLUDED.heading,
			 speed_kmh = EXCLUDED.speed_kmh,
			 updated_at = NOW()`,
			providerID, input.Lat, input.Lng, input.Heading, input.Speed,
		)

		if err != nil {
			c.JSON(http.StatusInternalServerError, gin.H{"error": "Failed to update location"})
			return
		}

		c.JSON(http.StatusOK, gin.H{"status": "updated"})
	})

	// Find nearby drivers (critical for GPS rides)
	r.GET("/drivers/nearby", func(c *gin.Context) {
		lat := c.Query("lat")
		lng := c.Query("lng")
		radius := c.DefaultQuery("radius", "5000") // meters

		if lat == "" || lng == "" {
			c.JSON(http.StatusBadRequest, gin.H{"error": "lat and lng query params required"})
			return
		}

		rows, err := db.QueryContext(c.Request.Context(),
			`SELECT provider_id, lat, lng,
				(6371000 * acos(
					cos(radians($1)) * cos(radians(lat)) * cos(radians(lng) - radians($2)) +
					sin(radians($1)) * sin(radians(lat))
				)) AS distance_m
			FROM provider_locations
			WHERE available = true
			HAVING distance_m < $3
			ORDER BY distance_m
			LIMIT 20`,
			lat, lng, radius,
		)

		if err != nil {
			c.JSON(http.StatusInternalServerError, gin.H{"error": "Query failed"})
			return
		}
		defer rows.Close()

		type NearbyDriver struct {
			ProviderID string  `json:"provider_id"`
			Lat        float64 `json:"lat"`
			Lng        float64 `json:"lng"`
			DistanceM  float64 `json:"distance_m"`
		}

		var drivers []NearbyDriver
		for rows.Next() {
			var d NearbyDriver
			if err := rows.Scan(&d.ProviderID, &d.Lat, &d.Lng, &d.DistanceM); err == nil {
				drivers = append(drivers, d)
			}
		}

		c.JSON(http.StatusOK, gin.H{"drivers": drivers})
	})
}