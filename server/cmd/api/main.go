package main

import (
	"context"
	"crypto/rand"
	"encoding/hex"
	"errors"
	"log/slog"
	"net/http"
	"os"
	"os/signal"
	"syscall"
	"time"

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

	st, cleanup := initStore(ctx, logger, cfg)
	defer cleanup()

	jwtSecret := resolveJWTSecret(logger, cfg)
	hub := realtime.NewHub(logger)
	router := apphttp.NewRouter(logger, st, hub, jwtSecret)

	srv := &http.Server{
		Addr:         cfg.ServerAddr,
		Handler:      router,
		ReadTimeout:  10 * time.Second,
		WriteTimeout: 0,
	}

	go jobs.RunHungerTicker(ctx, logger, st)

	go func() {
		logger.Info("meow-focus server starting", "addr", cfg.ServerAddr)
		if err := srv.ListenAndServe(); err != nil && !errors.Is(err, http.ErrServerClosed) {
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
