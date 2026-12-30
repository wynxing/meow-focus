package config

import "os"

type Config struct {
	ServerAddr            string
	StoreDriver           string
	DatabaseURL           string
	RedisAddr             string
	JWTSecret             string
	AuthMode              string
	ServerID              string
	TLSCertFile           string
	TLSKeyFile            string
	PasswordBlocklistFile string
	UpdateMirrorDir       string
}

func Load() Config {
	return Config{
		ServerAddr:            getEnv("SERVER_ADDR", ":8080"),
		StoreDriver:           getEnv("STORE_DRIVER", "auto"),
		DatabaseURL:           getEnv("DATABASE_URL", "postgres://meow:meowpass@localhost:5432/meow_focus?sslmode=disable"),
		RedisAddr:             getEnv("REDIS_ADDR", "localhost:6379"),
		JWTSecret:             getEnv("JWT_SECRET", ""),
		AuthMode:              getEnv("ACCOUNT_AUTH_MODE", "legacy"),
		ServerID:              getEnv("ACCOUNT_SERVER_ID", ""),
		TLSCertFile:           getEnv("ACCOUNT_TLS_CERT_FILE", ""),
		TLSKeyFile:            getEnv("ACCOUNT_TLS_KEY_FILE", ""),
		PasswordBlocklistFile: getEnv("ACCOUNT_PASSWORD_BLOCKLIST_FILE", ""),
		UpdateMirrorDir:       getEnv("MEOWFOCUS_UPDATE_DIR", ""),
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
