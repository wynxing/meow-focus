package main

import (
	"bytes"
	"image"
	"image/png"
	"math"
	"os"
	"path/filepath"
	"testing"
)

func catsDir() string { return filepath.Join("..", "mobile", "assets", "images", "v2", "cats") }
func requireRig(t testing.TB, a appearance) *aliveRig {
	t.Helper()
	r, err := loadAliveRig(catsDir(), a)
	if err != nil {
		t.Fatal(err)
	}
	return r
}

func TestAllBreedsAnimatedMasterAndEyeBoundaries(t *testing.T) {
	for b := range breeds {
		for _, p := range []pose{home, study} {
			a := appearance{b, p}
			name, _ := a.asset()
			t.Run(name, func(t *testing.T) {
				r := requireRig(t, a)
				if !bytes.Equal(r.render(motionFrame{}), r.base) {
					t.Fatal("rest differs from original master")
				}
				for _, m := range []motionFrame{{gaze: vec{1, -.7}}, {gaze: vec{-1, .7}}, {blink: 1}, {blink: .5}, {gaze: vec{1, 1}, blink: .5}} {
					f := r.render(m)
					var changed [2]int
					for y := 0; y < side; y++ {
						for x := 0; x < side; x++ {
							i := (y*side + x) * 4
							if bytes.Equal(f[i:i+4], r.base[i:i+4]) {
								continue
							}
							valid := false
							for j, e := range r.cfg.Eyes {
								b := e.Box
								if x >= b[0]/4 && x < (b[2]+3)/4 && y >= b[1]/4 && y < (b[3]+3)/4 {
									valid = true
									changed[j]++
								}
							}
							if !valid {
								t.Fatalf("eye-only motion changed body %d %d", x, y)
							}
							if f[i] > f[i+3] || f[i+1] > f[i+3] || f[i+2] > f[i+3] {
								t.Fatal("invalid alpha")
							}
						}
					}
					if changed[0] < 8 || changed[1] < 8 {
						t.Fatalf("both eyes must respond: %v", changed)
					}
				}
				if dir := os.Getenv("MEOW_RIG_PREVIEW_DIR"); dir != "" {
					if err := os.MkdirAll(dir, 0755); err != nil {
						t.Fatal(err)
					}
					for label, m := range map[string]motionFrame{"rest": {}, "left": {gaze: vec{-1, 0}}, "right": {gaze: vec{1, 0}}, "blink": {blink: 1}, "idle": {gaze: vec{.7, -.4}, leftEar: -.75, rightEar: .75, tail: .9, breath: 1}} {
						out := r.render(m)
						im := image.NewRGBA(image.Rect(0, 0, side, side))
						for i := 0; i < len(out); i += 4 {
							im.Pix[i], im.Pix[i+1], im.Pix[i+2], im.Pix[i+3] = out[i+2], out[i+1], out[i], out[i+3]
						}
						file, err := os.Create(filepath.Join(dir, name[:len(name)-4]+"_"+label+".png"))
						if err != nil {
							t.Fatal(err)
						}
						err = png.Encode(file, im)
						file.Close()
						if err != nil {
							t.Fatal(err)
						}
					}
				}
			})
		}
	}
}

func TestContinuousWarpPinsAndFoldMargin(t *testing.T) {
	for b := range breeds {
		for _, p := range []pose{home, study} {
			a := appearance{b, p}
			name, _ := a.asset()
			t.Run(name, func(t *testing.T) {
				r := requireRig(t, a)
				for _, paw := range r.cfg.Paws {
					f := r.makeField(paw.Center)
					if norm(f.displacement(motionFrame{leftEar: 1, rightEar: -1, tail: 1, breath: 1})) > 1e-6 {
						t.Fatal("paw moved")
					}
				}
				for _, e := range r.cfg.Eyes {
					f := r.makeField(vec{e.Center[0] / 1024, e.Center[1] / 1024})
					if norm(f.displacement(motionFrame{leftEar: 1, rightEar: -1, tail: 1, breath: 1})) > 1e-6 {
						t.Fatal("eye anchor moved")
					}
				}
				for _, sign := range []float64{-1, 1} {
					m := motionFrame{leftEar: sign, rightEar: -sign, tail: sign, breath: 1}
					for y := 0; y < side-1; y++ {
						for x := 0; x < side-1; x++ {
							q := r.fields[y*side+x].displacement(m)
							v := r.fields[y*side+x+1].displacement(m)
							w := r.fields[(y+1)*side+x].displacement(m)
							// Inverse mapping must preserve orientation, even at combined extreme.
							dx := vec{1 - (v[0] - q[0]), -(v[1] - q[1])}
							dy := vec{-(w[0] - q[0]), 1 - (w[1] - q[1])}
							if dx[0]*dy[1]-dx[1]*dy[0] < .35 {
								t.Fatalf("fold at %d %d", x, y)
							}
							if norm(q) > 4 {
								t.Fatalf("unsafe displacement %v", q)
							}
						}
					}
					f := r.render(m)
					baseCount, outCount := 0, 0
					for i := 3; i < len(f); i += 4 {
						if r.base[i] > 20 {
							baseCount++
						}
						if f[i] > 20 {
							outCount++
						}
					}
					if math.Abs(float64(outCount-baseCount))/float64(baseCount) > .025 {
						t.Fatal("contour area changed excessively")
					}
					if bytes.Equal(f, r.base) {
						t.Fatal("idle surface did not move")
					}
				}
			})
		}
	}
}

func TestMotionFollowsAndThenSettlesWithAutonomousBlinks(t *testing.T) {
	m := newMotion(home, 7)
	var f motionFrame
	for i := 0; i < 20; i++ {
		f = m.step(.04, point{500 + int32(i), 100}, point{}, vec{.3, .33}, true)
	}
	if f.gaze[0] < .85 {
		t.Fatal("not looking right", f)
	}
	for i := 0; i < 20; i++ {
		f = m.step(.04, point{-500 - int32(i), 100}, point{}, vec{.3, .33}, true)
	}
	if f.gaze[0] > -.85 {
		t.Fatal("not looking left", f)
	}
	blinks, ears, tails := 0, 0, 0
	for i := 0; i < 800; i++ {
		f = m.step(.04, point{-519, 100}, point{}, vec{.3, .33}, true)
		if f.blink > .5 {
			blinks++
		}
		if math.Abs(f.leftEar)+math.Abs(f.rightEar) > .2 {
			ears++
		}
		if math.Abs(f.tail) > .2 {
			tails++
		}
		if math.Abs(f.gaze[0]) > 1 || math.Abs(f.gaze[1]) > 1 || f.blink < 0 || f.blink > 1 {
			t.Fatal("motion escaped bounds")
		}
	}
	if blinks == 0 || ears == 0 || tails == 0 {
		t.Fatal("missing autonomous movement")
	}
	if f.gaze[0] < -.8 {
		t.Fatal("gaze never released")
	}
}

func TestExplicitPetReactionIsVisualAndDecays(t *testing.T) {
	m := newMotion(home, 1)
	m.pet()
	var peak float64
	for i := 0; i < 20; i++ {
		f := m.step(.04, point{}, point{}, vec{.3, .3}, false)
		peak = math.Max(peak, f.blink)
	}
	if peak < .7 {
		t.Fatal("pet click did not make a gentle squint")
	}
	for i := 0; i < 20; i++ {
		f := m.step(.04, point{}, point{}, vec{.3, .3}, false)
		if m.elapsed > 1.1 && m.elapsed < 2.3 && f.blink > .1 {
			t.Fatal("pet expression lingered")
		}
	}
}

func BenchmarkAliveFrame(b *testing.B) {
	r := requireRig(b, appearance{0, home})
	m := motionFrame{gaze: vec{.7, -.4}, blink: .5, leftEar: .5, rightEar: -.4, tail: .5, breath: .6}
	b.ResetTimer()
	for i := 0; i < b.N; i++ {
		r.render(m)
	}
}
