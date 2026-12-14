package realtime

import (
	"encoding/json"
	"log/slog"
	"sync"
	"time"
)

type Event struct {
	Type      string         `json:"type"`
	CoupleID  int64          `json:"couple_id"`
	Data      map[string]any `json:"data,omitempty"`
	Timestamp time.Time      `json:"timestamp"`
}

type Hub struct {
	logger *slog.Logger
	mu     sync.RWMutex
	subs   map[int64]map[chan Event]struct{}
}

func NewHub(logger *slog.Logger) *Hub {
	return &Hub{
		logger: logger,
		subs:   make(map[int64]map[chan Event]struct{}),
	}
}

func (h *Hub) Subscribe(coupleID int64) chan Event {
	ch := make(chan Event, 16)
	h.mu.Lock()
	defer h.mu.Unlock()
	if h.subs[coupleID] == nil {
		h.subs[coupleID] = make(map[chan Event]struct{})
	}
	h.subs[coupleID][ch] = struct{}{}
	return ch
}

func (h *Hub) Unsubscribe(coupleID int64, ch chan Event) {
	h.mu.Lock()
	defer h.mu.Unlock()
	if group := h.subs[coupleID]; group != nil {
		delete(group, ch)
		if len(group) == 0 {
			delete(h.subs, coupleID)
		}
	}
	close(ch)
}

func (h *Hub) NotifyCouple(coupleID int64, eventType string, data map[string]any) {
	evt := Event{
		Type:      eventType,
		CoupleID:  coupleID,
		Data:      data,
		Timestamp: time.Now().UTC(),
	}
	h.mu.RLock()
	defer h.mu.RUnlock()
	for ch := range h.subs[coupleID] {
		select {
		case ch <- evt:
		default:
			h.logger.Warn("dropped realtime event due to slow subscriber", "couple_id", coupleID, "type", eventType)
		}
	}
}

func (e Event) MarshalJSONLine() ([]byte, error) {
	return json.Marshal(e)
}
