package jobs

import (
	"context"
	"log/slog"
	"time"

	"github.com/wynxing/meow-focus/server/internal/store"
)

func RunHungerTicker(ctx context.Context, logger *slog.Logger, st store.Store) {
	ticker := time.NewTicker(1 * time.Minute)
	defer ticker.Stop()

	for {
		select {
		case <-ctx.Done():
			return
		case now := <-ticker.C:
			updated := st.TickAllCats(now.UTC())
			if updated > 0 {
				logger.Info("hunger ticker updated cats", "count", updated)
			}
		}
	}
}
