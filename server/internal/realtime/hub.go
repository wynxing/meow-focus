package realtime

import "log/slog"

// Hub coordinates real-time events (partner focus status, feeding alerts) per couple.
type Hub struct {
	logger *slog.Logger
}

func NewHub(logger *slog.Logger) *Hub {
	return &Hub{logger: logger}
}

func (h *Hub) NotifyCouple(coupleID int64, event string) {
	h.logger.Debug("realtime notify queued", "couple_id", coupleID, "event", event)
}
