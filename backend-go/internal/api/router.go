package api

import (
	"database/sql"
	"net/http"

	"github.com/gin-gonic/gin"
)

// SetupRoutes configures all API routes
func SetupRoutes(r *gin.Engine, db *sql.DB) {
	// Health check
	r.GET("/health", func(c *gin.Context) {
		c.JSON(http.StatusOK, gin.H{"status": "ok", "service": "velodireto-backend"})
	})

	// API v1 group
	v1 := r.Group("/api/v1")
	{
		// GPS Routes
		SetupGPSRoutes(v1, db)

		// Auth routes
		v1.POST("/auth/login", func(c *gin.Context) {
			c.JSON(http.StatusOK, gin.H{"message": "Login endpoint - implement JWT"})
		})

		// Service requests
		v1.GET("/service-requests", func(c *gin.Context) {
			c.JSON(http.StatusOK, gin.H{"message": "List service requests"})
		})

		v1.POST("/service-requests", func(c *gin.Context) {
			c.JSON(http.StatusCreated, gin.H{"message": "Create service request"})
		})

		// Providers
		v1.GET("/providers", func(c *gin.Context) {
			c.JSON(http.StatusOK, gin.H{"message": "List providers"})
		})
	}
}