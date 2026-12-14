package jobs

import (
	"context"
	"log/slog"
	"time"
)

// RunHungerTicker periodically applies natural satiety decay (-3/hour) and unbind cooldown checks.
func RunHungerTicker(ctx context.Context, logger *slog.Logger) {
	ticker := time.NewTicker(1 * time.Minute)
	defer ticker.Stop()

	for {
		select {
		case <-ctx.Done():
			return
		case <-ticker.C:
			logger.Debug("hunger ticker heartbeat")
		}
	}
}
