package main

import (
	"context"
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

	st := store.NewMemoryStore()
	hub := realtime.NewHub(logger)
	router := apphttp.NewRouter(logger, st, hub)

	srv := &http.Server{
		Addr:         cfg.ServerAddr,
		Handler:      router,
		ReadTimeout:  10 * time.Second,
		WriteTimeout: 0,
	}

	ctx, stop := signal.NotifyContext(context.Background(), syscall.SIGINT, syscall.SIGTERM)
	defer stop()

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
