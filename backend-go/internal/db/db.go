package db

import (
	"database/sql"
	"fmt"
	"log"
	"os"
	"time"

	_ "github.com/lib/pq"
)

// Pool represents a PostgreSQL connection pool
var Pool *sql.DB

// Config holds database configuration
var Config = struct {
	Host     string
	Port     string
	User     string
	Password string
	DBName   string
	SSLMode  string
}{
	Host:     getEnv("DB_HOST", "localhost"),
	Port:     getEnv("DB_PORT", "5432"),
	User:     getEnv("DB_USER", "velodireto"),
	Password: getEnv("DB_PASSWORD", "velodireto123"),
	DBName:   getEnv("DB_NAME", "velodireto"),
	SSLMode:  getEnv("DB_SSLMODE", "disable"),
}

// NewPool creates a new PostgreSQL connection pool
func NewPool() (*sql.DB, error) {
	connStr := fmt.Sprintf(
		"host=%s port=%s user=%s password=%s dbname=%s sslmode=%s",
		Config.Host, Config.Port, Config.User, Config.Password, Config.DBName, Config.SSLMode,
	)

	db, err := sql.Open("postgres", connStr)
	if err != nil {
		return nil, fmt.Errorf("failed to open database: %w", err)
	}

	db.SetMaxOpenConns(25)
	db.SetMaxIdleConns(5)
	db.SetConnMaxLifetime(5 * time.Minute)

	if err := db.Ping(); err != nil {
		return nil, fmt.Errorf("failed to ping database: %w", err)
	}

	log.Printf("Connected to PostgreSQL at %s:%s/%s", Config.Host, Config.Port, Config.DBName)
	Pool = db
	return db, nil
}

func getEnv(key, fallback string) string {
	if value := os.Getenv(key); value != "" {
		return value
	}
	return fallback
}

// Close closes the database pool
func Close() {
	if Pool != nil {
		Pool.Close()
	}
}
EOF