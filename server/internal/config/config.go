package config

import "os"

type Config struct {
	ServerAddr  string
	StoreDriver string
	DatabaseURL string
	RedisAddr   string
	JWTSecret   string
}

func Load() Config {
	return Config{
		ServerAddr:  getEnv("SERVER_ADDR", ":8080"),
		StoreDriver: getEnv("STORE_DRIVER", "auto"),
		DatabaseURL: getEnv("DATABASE_URL", "postgres://meow:meowpass@localhost:5432/meow_focus?sslmode=disable"),
		RedisAddr:   getEnv("REDIS_ADDR", "localhost:6379"),
		JWTSecret:   getEnv("JWT_SECRET", "dev-secret"),
	}
}

func HasExplicitDatabaseURL() bool {
	v, ok := os.LookupEnv("DATABASE_URL")
	return ok && v != ""
}

func getEnv(key, fallback string) string {
	if v := os.Getenv(key); v != "" {
		return v
	}
	return fallback
}
