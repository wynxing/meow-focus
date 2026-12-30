package main

import (
	"context"
	"crypto/rand"
	"crypto/tls"
	"encoding/hex"
	"errors"
	"log/slog"
	"net/http"
	"os"
	"os/signal"
	"regexp"
	"syscall"
	"time"

	"github.com/wynxing/meow-focus/server/internal/account"
	"github.com/wynxing/meow-focus/server/internal/config"
	apphttp "github.com/wynxing/meow-focus/server/internal/http"
	"github.com/wynxing/meow-focus/server/internal/jobs"
	"github.com/wynxing/meow-focus/server/internal/realtime"
	"github.com/wynxing/meow-focus/server/internal/store"
)

func main() {
	cfg := config.Load()
	logger := slog.New(slog.NewTextHandler(os.Stdout, nil))

	ctx, stop := signal.NotifyContext(context.Background(), syscall.SIGINT, syscall.SIGTERM)
	defer stop()

	if err := validateAccountConfig(cfg); err != nil {
		logger.Error("invalid account authentication configuration", "error", err)
		os.Exit(1)
	}
	st, cleanup := initStore(ctx, logger, cfg)
	defer cleanup()

	hub := realtime.NewHub(logger)
	var router http.Handler
	secure := cfg.AuthMode == "secure"
	if secure {
		a, ok := st.(store.AccountStore)
		if !ok {
			logger.Error("account store unavailable")
			os.Exit(1)
		}
		blocklist, err := os.Open(cfg.PasswordBlocklistFile)
		if err != nil {
			logger.Error("could not read password blocklist")
			os.Exit(1)
		}
		svc, err := account.NewWithBlocklist(a, nil, blocklist)
		blocklist.Close()
		if err != nil {
			logger.Error("invalid password blocklist")
			os.Exit(1)
		}
		// Validate certificate/key before recording the irreversible mode switch.
		if _, err := tls.LoadX509KeyPair(cfg.TLSCertFile, cfg.TLSKeyFile); err != nil {
			logger.Error("invalid server TLS configuration")
			os.Exit(1)
		}
		pg, ok := st.(*store.PostgresStore)
		if !ok || pg.ActivateAccountMode(cfg.ServerID) != nil {
			logger.Error("could not activate account mode for this server identity")
			os.Exit(1)
		}
		router = apphttp.NewSecureRouter(logger, st, hub, svc, cfg.ServerID, nil)
		router = apphttp.WithUpdateMirror(router, cfg.UpdateMirrorDir)
	} else {
		if pg, ok := st.(*store.PostgresStore); ok && pg.EnsureLegacyAccountMode() != nil {
			logger.Error("database has activated secure account mode or cannot be verified; refusing legacy startup")
			os.Exit(1)
		}
		router = apphttp.NewRouter(logger, st, hub, resolveJWTSecret(logger, cfg))
	}

	srv := &http.Server{
		Addr:              cfg.ServerAddr,
		Handler:           router,
		ReadTimeout:       10 * time.Second,
		ReadHeaderTimeout: 5 * time.Second,
		TLSConfig:         &tls.Config{MinVersion: tls.VersionTLS12},
		WriteTimeout:      0,
	}

	go jobs.RunHungerTicker(ctx, logger, st)

	go func() {
		logger.Info("meow-focus server starting", "addr", cfg.ServerAddr)
		var err error
		if secure {
			err = srv.ListenAndServeTLS(cfg.TLSCertFile, cfg.TLSKeyFile)
		} else {
			err = srv.ListenAndServe()
		}
		if err != nil && !errors.Is(err, http.ErrServerClosed) {
			logger.Error("server stopped unexpectedly", "error", err)
			os.Exit(1)
		}
	}()

	<-ctx.Done()
	shutdownCtx, cancel := context.WithTimeout(context.Background(), 5*time.Second)
	defer cancel()
	_ = srv.Shutdown(shutdownCtx)
	logger.Info("meow-focus server exited cleanly")
}

func initStore(ctx context.Context, logger *slog.Logger, cfg config.Config) (store.Store, func()) {
	usePostgres := cfg.StoreDriver == "postgres" || (cfg.StoreDriver == "auto" && config.HasExplicitDatabaseURL())
	if !usePostgres {
		logger.Info("using in-memory store", "store_driver", cfg.StoreDriver)
		return store.NewMemoryStore(), func() {}
	}

	ps, err := store.NewPostgresStore(ctx, cfg.DatabaseURL)
	if err != nil {
		logger.Error("failed to initialize postgres store", "error", err)
		os.Exit(1)
	}
	logger.Info("using postgres store with migrations applied")
	return ps, func() { _ = ps.Close() }
}

func resolveJWTSecret(logger *slog.Logger, cfg config.Config) string {
	if cfg.JWTSecret != "" && cfg.JWTSecret != "dev-secret" {
		return cfg.JWTSecret
	}
	if cfg.StoreDriver == "postgres" || (cfg.StoreDriver == "auto" && config.HasExplicitDatabaseURL()) {
		logger.Error("JWT_SECRET must be set to a strong non-default secret when using postgres")
		os.Exit(1)
	}
	buf := make([]byte, 32)
	if _, err := rand.Read(buf); err != nil {
		logger.Error("failed to generate ephemeral JWT secret", "error", err)
		os.Exit(1)
	}
	logger.Warn("JWT_SECRET not set; using ephemeral random secret for this in-memory run")
	return hex.EncodeToString(buf)
}

var instanceIDPattern = regexp.MustCompile(`^[a-zA-Z0-9_-]{16,128}$`)

func validateAccountConfig(cfg config.Config) error {
	if cfg.AuthMode == "legacy" {
		return nil
	}
	if cfg.AuthMode != "secure" {
		return errors.New("unknown ACCOUNT_AUTH_MODE")
	}
	if !instanceIDPattern.MatchString(cfg.ServerID) || cfg.TLSCertFile == "" || cfg.TLSKeyFile == "" || cfg.PasswordBlocklistFile == "" {
		return errors.New("secure account mode requires instance ID, TLS certificate and key, and maintained password blocklist")
	}
	// No in-memory fallback in this mode: an accidental restart must not lose identities.
	if cfg.StoreDriver != "postgres" || !config.HasExplicitDatabaseURL() {
		return errors.New("secure account mode requires explicit PostgreSQL configuration")
	}
	return nil
}
