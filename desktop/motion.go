package main

import (
	"math"
	"math/rand"
)

type motionFrame struct {
	gaze                                   vec
	blink, leftEar, rightEar, tail, breath float64
}
type motion struct {
	rng                                              *rand.Rand
	pose                                             pose
	elapsed, quiet, blinkAt, earAt, tailAt, glanceAt float64
	blinkStart, earStart, tailStart, glanceStart     float64
	earSide, tailDirection                           float64
	idleTarget, look, current                        vec
	cursor                                           point
	cursorKnown                                      bool
	petAt                                            float64
}

func newMotion(p pose, seed int64) *motion {
	r := rand.New(rand.NewSource(seed))
	m := &motion{rng: r, pose: p, blinkAt: 2.6 + r.Float64()*2.2, earAt: 3 + r.Float64()*2, tailAt: 2 + r.Float64()*2, glanceAt: 5 + r.Float64()*3,
		blinkStart: -10, earStart: -10, tailStart: -10, glanceStart: -10, petAt: -10}
	return m
}
func (m *motion) interval(a, b float64) float64 {
	v := a + m.rng.Float64()*(b-a)
	if m.pose == study {
		v *= 1.35
	}
	return v
}

// An explicit click (not drag) is a small visual-only petting response.
func (m *motion) pet() { m.petAt = m.elapsed }

// Local screen coordinates only. No hooks, capture or persistent history.
// A moving cursor attracts gaze; after a pause the eyes ease back to rest,
// then occasional autonomous glances. This remains true in click-through.
func (m *motion) step(dt float64, cursor, origin point, head vec, valid bool) motionFrame {
	dt = clamp(dt, 0, .1)
	m.elapsed += dt
	m.quiet += dt
	if valid {
		if !m.cursorKnown || cursor != m.cursor {
			m.quiet = 0
			m.cursor = cursor
			m.cursorKnown = true
		}
		m.look = vec{clamp((float64(cursor.x-origin.x)-head[0]*side)/(side*.8), -1, 1),
			clamp((float64(cursor.y-origin.y)-head[1]*side)/(side*.8), -1, 1)}
	}
	if m.elapsed >= m.glanceAt {
		m.glanceStart = m.elapsed
		m.idleTarget = vec{-.4 + .8*m.rng.Float64(), -.18 + .36*m.rng.Float64()}
		if m.pose == study {
			m.idleTarget[0] *= .68
			m.idleTarget[1] *= .68
		}
		m.glanceAt = m.elapsed + m.interval(4.8, 8.2)
	}
	target := vec{}
	if valid && m.quiet < 2.0 {
		target = m.look
	} else if m.elapsed-m.glanceStart < 1.2 {
		target = m.idleTarget
	}
	blend := 1 - math.Exp(-9*dt)
	for i := range target {
		m.current[i] += (target[i] - m.current[i]) * blend
	}
	if m.elapsed >= m.blinkAt {
		m.blinkStart = m.elapsed
		m.blinkAt = m.elapsed + m.interval(2.6, 4.8)
	}
	// 100ms close, 130ms open; independent of frame rate.
	b := m.elapsed - m.blinkStart
	blink := 0.0
	if b >= 0 && b < .1 {
		blink = smooth(0, .1, b)
	} else if b >= .1 && b < .23 {
		blink = 1 - smooth(.1, .23, b)
	}
	if m.elapsed >= m.earAt {
		m.earStart = m.elapsed
		m.earAt = m.elapsed + m.interval(2.6, 5.0)
		m.earSide = 1
		if m.rng.Intn(2) == 0 {
			m.earSide = -1
		}
	}
	e := m.elapsed - m.earStart
	ear := 0.0
	if e >= 0 && e < .6 {
		ear = math.Sin(e/.6*math.Pi) * .75
	}
	if m.elapsed >= m.tailAt {
		m.tailStart = m.elapsed
		m.tailAt = m.elapsed + m.interval(4.1, 6.8)
		m.tailDirection = 1
		if m.rng.Intn(2) == 0 {
			m.tailDirection = -1
		}
	}
	t := m.elapsed - m.tailStart
	tail := 0.0
	if t >= 0 && t < 2.4 {
		tail = m.tailDirection * math.Sin(t/2.4*math.Pi) * math.Sin(t*math.Pi*.9) * .92
	}
	// A breathing cycle around 4.2s, calm in study pose.
	breath := .5 - .5*math.Cos(m.elapsed*2*math.Pi/4.2)
	if m.pose == study {
		breath *= .68
	}
	pet := m.elapsed - m.petAt
	if pet >= 0 && pet < 1.05 {
		cozy := math.Sin(pet / 1.05 * math.Pi)
		blink = math.Max(blink, cozy*.85)
		tail = clamp(tail+cozy*.48*math.Sin(pet*math.Pi*2), -1, 1)
	}
	f := motionFrame{gaze: m.current, blink: blink, tail: tail, breath: breath}
	if m.earSide < 0 {
		f.leftEar = -ear
	} else {
		f.rightEar = ear
	}
	if pet >= 0 && pet < .65 {
		twitch := math.Sin(pet/.65*math.Pi) * .48
		f.leftEar = clamp(f.leftEar-twitch, -1, 1)
		f.rightEar = clamp(f.rightEar+twitch, -1, 1)
	}
	return f
}
