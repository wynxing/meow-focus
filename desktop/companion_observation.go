package main

import (
	"context"
	"errors"
	"sync"
	"time"
)

const companionPollInterval = 30 * time.Second
const companionFreshness = 45 * time.Second

// Only this sanitized observation (no identities or raw data) reaches desktop
// presentation. Monotonic elapsed time bounds an estimate; never settle.
type companionObservation struct {
	breed, vibe string
	observedMS  int64
	deadlineMS  int64 // zero means the server provided no current own countdown
	received    time.Time
	transit     time.Duration
}

func parseCompanionObservation(raw []byte, start, received time.Time) (companionObservation, error) {
	m, err := objectFields(raw)
	if err != nil {
		return companionObservation{}, err
	}
	var v companionObservation
	var schema int
	if (len(m) != 4 && len(m) != 5) || !decodeField(m, "schema", &schema) || schema != 1 ||
		!decodeField(m, "breed", &v.breed) || !decodeField(m, "vibe", &v.vibe) ||
		!decodeField(m, "observed_at_ms", &v.observedMS) || v.observedMS <= 0 {
		return companionObservation{}, errCompanionResponse
	}
	known := false
	for _, b := range breeds {
		if b.key == v.breed {
			known = true
			break
		}
	}
	if !known || (v.vibe != "resting" && v.vibe != "needsCare" && v.vibe != "playful") {
		return companionObservation{}, errCompanionResponse
	}
	if len(m) == 5 {
		if !decodeField(m, "focus_deadline_ms", &v.deadlineMS) || v.deadlineMS <= 0 ||
			v.deadlineMS-v.observedMS > 7200000 {
			return companionObservation{}, errCompanionResponse
		}
	}
	// Reject a stale/future server observation (including a cached old
	// response). A short tolerance accommodates ordinary clock skew.
	serverAge := received.UnixMilli() - v.observedMS
	v.transit = received.Sub(start)
	if serverAge < -10000 || serverAge > 30000 || v.transit < 0 || v.transit > 8*time.Second {
		return companionObservation{}, errCompanionResponse
	}
	// A positive apparent server age is conservative additional latency.
	// Even a cached-looking observation within the tolerance cannot extend
	// the estimate or the lifetime of its data.
	if serverAge > v.transit.Milliseconds() {
		v.transit = time.Duration(serverAge) * time.Millisecond
	}
	v.received = received
	return v, nil
}

type companionDisplay struct {
	Breed, Vibe      string
	ObservedAt       time.Time
	HasCountdown     bool
	RemainingSeconds int
	AwaitingPhone    bool
}

func (v companionObservation) display(now time.Time) (companionDisplay, bool) {
	age := now.Sub(v.received)
	wallAge := now.UnixMilli() - v.received.UnixMilli()
	// Suspend on local clock rollback or clock jump; no old timer revive.
	if v.received.IsZero() || age < 0 || age+v.transit > companionFreshness || wallAge < 0 ||
		wallAge > companionFreshness.Milliseconds() ||
		wallAge-age.Milliseconds() > 5000 || age.Milliseconds()-wallAge > 5000 {
		return companionDisplay{}, false
	}
	out := companionDisplay{Breed: v.breed, Vibe: v.vibe, ObservedAt: time.UnixMilli(v.observedMS).UTC()}
	if v.deadlineMS > 0 {
		// Subtract full observed request latency conservatively; estimate
		// decreases only with elapsed time, not the mutable local wall clock.
		remaining := v.deadlineMS - v.observedMS - v.transit.Milliseconds() - age.Milliseconds()
		if remaining < 0 {
			remaining = 0
		}
		out.HasCountdown = true
		out.RemainingSeconds = int((remaining + 999) / 1000)
		out.AwaitingPhone = remaining == 0
	}
	return out, true
}

// An application-owned, strictly single-flight polling session. UI chooses
// visibility and account explicitly. No autonomous goroutine or timer: only
// the native visible shell calls PollIfDue on its worker when appropriate.
type companionPoller struct {
	mu           sync.Mutex
	connection   companionSource
	visible      bool
	epoch        uint64
	inFlight     bool
	cancel       context.CancelFunc
	lastAttempt  time.Time
	lastObserved int64
	observation  *companionObservation
}
type companionSource interface {
	poll(context.Context) (companionObservation, error)
}

func (p *companionPoller) invalidate() {
	p.epoch++
	if p.cancel != nil {
		p.cancel()
	}
	p.observation = nil
	p.lastAttempt = time.Time{}
}
func (p *companionPoller) attach(c companionSource) {
	p.mu.Lock()
	defer p.mu.Unlock()
	p.invalidate()
	p.connection = c
	p.lastObserved = 0
}
func (p *companionPoller) disconnect() {
	p.attach(nil)
}
func (p *companionPoller) setVisible(v bool) {
	p.mu.Lock()
	defer p.mu.Unlock()
	if p.visible == v {
		return
	}
	p.invalidate()
	p.visible = v
}
func (p *companionPoller) display(now time.Time) (companionDisplay, bool) {
	p.mu.Lock()
	defer p.mu.Unlock()
	if !p.visible || p.observation == nil {
		return companionDisplay{}, false
	}
	v, ok := p.observation.display(now)
	if !ok {
		p.observation = nil
	}
	return v, ok
}
func (p *companionPoller) due(now time.Time) bool {
	p.mu.Lock()
	defer p.mu.Unlock()
	return p.visible && p.connection != nil && !p.inFlight && (p.lastAttempt.IsZero() || now.Sub(p.lastAttempt) >= companionPollInterval)
}

// Call outside the UI thread. Duplicate/hide/old-generation work cannot
// republish stale data. Returns attempted=false when no poll was due.
func (p *companionPoller) pollIfDue(parent context.Context, now time.Time) (bool, error) {
	p.mu.Lock()
	if !p.visible || p.connection == nil || p.inFlight || (!p.lastAttempt.IsZero() && now.Sub(p.lastAttempt) < companionPollInterval) {
		p.mu.Unlock()
		return false, nil
	}
	p.inFlight = true
	p.lastAttempt = now
	c, epoch := p.connection, p.epoch
	ctx, cancel := context.WithTimeout(parent, 20*time.Second)
	p.cancel = cancel
	p.mu.Unlock()
	v, err := c.poll(ctx)
	if ctx.Err() != nil && err == nil {
		err = errCompanionNetwork
	}
	cancel()
	p.mu.Lock()
	defer p.mu.Unlock()
	p.inFlight = false
	p.cancel = nil
	if p.epoch != epoch || !p.visible {
		return true, nil
	}
	if err != nil {
		p.observation = nil
		if errors.Is(err, errCompanionLogin) || errors.Is(err, errDifferentServer) || errors.Is(err, errCompanionUnsupported) {
			p.connection = nil
		}
		return true, err
	}
	if v.observedMS < p.lastObserved {
		p.observation = nil
		return true, errCompanionResponse
	}
	p.lastObserved = v.observedMS
	p.observation = &v
	return true, nil
}
