package main

import (
	_ "embed"
	"encoding/json"
	"fmt"
	"image"
	"image/draw"
	"image/png"
	"math"
	"os"
	"path/filepath"
	"strings"
)

//go:embed rig_data.json
var calibration []byte

type vec [2]float64
type region struct {
	Center vec
	Rx, Ry float64
}
type earGeometry struct {
	Base, Tip vec
	Radius    float64
}
type tailGeometry struct {
	Root, Mid, Tip vec
	Radius, Swing  float64
}
type eyeConfig struct {
	Stem        string
	Box         [4]int
	Center      vec
	MinY        float64 `json:"min_y"`
	MaxY        float64 `json:"max_y"`
	Left, Right vec
	Ink         [3]uint8
	Lash        float64
	GazeX       float64 `json:"gaze_x"`
	GazeY       float64 `json:"gaze_y"`
	Mask, Cover []vec
}
type rigConfig struct {
	Ears              [2]earGeometry
	Tail              tailGeometry
	Paws              []region
	Face, Belly, Back region
	Anchor            vec
	EarScale          float64 `json:"ear_scale"`
	Eyes              [2]eyeConfig
}
type eyeRig struct {
	cfg              eyeConfig
	iris, pupil, lid *image.RGBA
	mask, cover      []bool
	upper, lower     []float64
}
type field struct{ left, right, tail, breath vec }
type aliveRig struct {
	cfg                rigConfig
	a                  appearance
	master             *image.RGBA
	base, work, output []byte
	eyes               [2]eyeRig
	fields             []field
}

func loadRGBA(path string, w, h int) (*image.RGBA, error) {
	f, err := os.Open(path)
	if err != nil {
		return nil, err
	}
	defer f.Close()
	// Packaged, local, fixed-size sources only; verify before decode.
	cfg, err := png.DecodeConfig(f)
	if err != nil || cfg.Width != w || cfg.Height != h {
		return nil, fmt.Errorf("unexpected texture dimensions")
	}
	if _, err = f.Seek(0, 0); err != nil {
		return nil, err
	}
	im, err := png.Decode(f)
	if err != nil {
		return nil, err
	}
	out := image.NewRGBA(image.Rect(0, 0, w, h))
	draw.Draw(out, out.Bounds(), im, im.Bounds().Min, draw.Src)
	return out, nil
}

func loadAliveRig(dir string, a appearance) (*aliveRig, error) {
	name, err := a.asset()
	if err != nil {
		return nil, err
	}
	var configs map[string]rigConfig
	if err = json.Unmarshal(calibration, &configs); err != nil {
		return nil, err
	}
	key := strings.TrimSuffix(strings.TrimPrefix(name, "cat_"), ".png")
	cfg, ok := configs[key]
	if !ok {
		return nil, fmt.Errorf("missing calibration")
	}
	master, err := loadRGBA(filepath.Join(dir, name), 1024, 1024)
	if err != nil {
		return nil, err
	}
	base, err := premultipliedBGRA(master, side)
	if err != nil {
		return nil, err
	}
	r := &aliveRig{cfg: cfg, a: a, master: master, base: base, work: make([]byte, len(base)), output: make([]byte, len(base)), fields: make([]field, side*side)}
	for i, c := range cfg.Eyes {
		w, h := c.Box[2]-c.Box[0], c.Box[3]-c.Box[1]
		if w <= 0 || h <= 0 || w > 256 || h > 256 || c.Box[0] < 0 || c.Box[1] < 0 || c.Box[2] > 1024 || c.Box[3] > 1024 ||
			len(c.Mask) < 3 || len(c.Cover) < 3 {
			return nil, fmt.Errorf("invalid eye calibration")
		}
		e := eyeRig{cfg: c, mask: make([]bool, w*h), cover: make([]bool, w*h), upper: make([]float64, w), lower: make([]float64, w)}
		for _, x := range []struct {
			part string
			dst  **image.RGBA
		}{{"iris", &e.iris}, {"pupil", &e.pupil}, {"lid", &e.lid}} {
			im, err := loadRGBA(filepath.Join(dir, filepath.FromSlash(c.Stem)+"_"+x.part+".png"), w, h)
			if err != nil {
				return nil, err
			}
			*x.dst = im
		}
		for y := 0; y < h; y++ {
			for x := 0; x < w; x++ {
				uv := vec{(float64(x) + .5) / float64(w), (float64(y) + .5) / float64(h)}
				e.mask[y*w+x] = insidePoly(uv, c.Mask)
				e.cover[y*w+x] = insidePoly(uv, c.Cover)
			}
		}
		r.eyes[i] = e
	}
	for y := 0; y < side; y++ {
		for x := 0; x < side; x++ {
			r.fields[y*side+x] = r.makeField(vec{(float64(x) + .5) / side, (float64(y) + .5) / side})
		}
	}
	return r, nil
}

func clamp(x, lo, hi float64) float64 { return math.Max(lo, math.Min(hi, x)) }
func smooth(a, b, x float64) float64 {
	t := clamp((x-a)/(b-a), 0, 1)
	return t * t * (3 - 2*t)
}
func sub(a, b vec) vec     { return vec{a[0] - b[0], a[1] - b[1]} }
func norm(a vec) float64   { return math.Hypot(a[0], a[1]) }
func dot(a, b vec) float64 { return a[0]*b[0] + a[1]*b[1] }
func (r region) distance(p vec) float64 {
	return math.Hypot((p[0]-r.Center[0])/r.Rx, (p[1]-r.Center[1])/r.Ry)
}
func segment(p, a, b vec) (float64, float64) {
	axis := sub(b, a)
	l := dot(axis, axis)
	if l < 1e-8 {
		return norm(sub(p, a)), 0
	}
	t := clamp(dot(sub(p, a), axis)/l, 0, 1)
	return norm(sub(p, vec{a[0] + t*axis[0], a[1] + t*axis[1]})), t
}
func (r *aliveRig) protectedWeight(uv vec) float64 {
	paw := 0.0
	for _, p := range r.cfg.Paws {
		paw = math.Max(paw, smooth(1.42, .72, p.distance(uv)))
	}
	cut := .905
	bottomX := smooth(.62, .48, uv[0])
	if r.a.pose == study {
		cut = .735
		bottomX = 1
		if uv[0] >= .34 {
			bottomX = smooth(.76, .68, uv[0]) * smooth(.56, .62, uv[0])
		}
	}
	paw = math.Max(paw, smooth(cut-.035, cut+.025, uv[1])*bottomX)
	// Preserve registered eyes/face, planted paws and contact strip.
	protect := (1 - paw) * (1 - smooth(1.22, .78, r.cfg.Face.distance(uv)))
	for _, e := range r.cfg.Eyes {
		x, y := uv[0]*1024, uv[1]*1024
		dist := math.Hypot(x-clamp(x, float64(e.Box[0]), float64(e.Box[2])), y-clamp(y, float64(e.Box[1]), float64(e.Box[3])))
		protect *= smooth(10, 50, dist)
	}
	dist := norm(sub(uv, r.cfg.Anchor))
	return protect * smooth(.015, .055, dist)
}

// Continuous inverse-warp vectors from the mobile's calibrated ear axes,
// tail chain, paw anchors and face protection. No silhouette part is cut out.
// Amplitudes below are deliberately restrained for the smaller desktop size.
func (r *aliveRig) makeField(uv vec) field {
	p := r.protectedWeight(uv)
	ear := func(e earGeometry) vec {
		axis := sub(e.Tip, e.Base)
		rel := sub(uv, e.Base)
		t := clamp(dot(rel, axis)/dot(axis, axis), -.15, 1.35)
		if t <= 0 {
			return vec{}
		}
		n := clamp(t, 0, 1)
		closest := vec{e.Base[0] + axis[0]*n, e.Base[1] + axis[1]*n}
		w := smooth(e.Radius*1.45, e.Radius*.35, norm(sub(uv, closest))) * smooth(0, .95, t) * p
		angle := .065 * r.cfg.EarScale
		if r.a.pose == study {
			angle *= .68
		}
		return vec{-rel[1] * w * angle * side, rel[0] * w * angle * side}
	}
	t := r.cfg.Tail
	d1, t1 := segment(uv, t.Root, t.Mid)
	d2, t2 := segment(uv, t.Mid, t.Tip)
	// The max of the two smoothly tapered segment fields stays continuous
	// across their bisector. A nearest-segment hard switch can tear the tip
	// when its projection jumps between segments.
	weight := func(dist, along float64) float64 {
		return smooth(t.Radius*1.45, t.Radius*.4, dist) * smooth(.02, .85, along)
	}
	w := math.Max(weight(d1, t1*.5), weight(d2, .5+t2*.5)) * p
	amp := t.Swing * .28 * side
	direction := vec{.25, -.85}
	if r.a.pose == study {
		amp = t.Swing * .28 * side
		direction = vec{.9, -.24}
	}
	// A localized subtle rise/fall instead of scaling the plant/contact line.
	body := math.Max(smooth(2, 0, r.cfg.Belly.distance(uv)), smooth(2, 0, r.cfg.Back.distance(uv)))
	// Extend adjacent transparent margin with the same continuous displacement.
	breath := vec{(uv[0] - r.cfg.Belly.Center[0]) * body * p * .009 * side, -body * p * .006 * side}
	return field{left: ear(r.cfg.Ears[0]), right: ear(r.cfg.Ears[1]), tail: vec{direction[0] * w * amp, direction[1] * w * amp}, breath: breath}
}

func (f field) displacement(m motionFrame) vec {
	return vec{f.left[0]*m.leftEar + f.right[0]*m.rightEar + f.tail[0]*m.tail + f.breath[0]*m.breath,
		f.left[1]*m.leftEar + f.right[1]*m.rightEar + f.tail[1]*m.tail + f.breath[1]*m.breath}
}
func insidePoly(p vec, poly []vec) bool {
	inside := false
	j := len(poly) - 1
	for i, a := range poly {
		b := poly[j]
		if (a[1] > p[1]) != (b[1] > p[1]) && p[0] < (b[0]-a[0])*(p[1]-a[1])/(b[1]-a[1])+a[0] {
			inside = !inside
		}
		j = i
	}
	return inside
}

// Pixel math uses premultiplied RGBA at high-resolution, then averages each
// affected 4x4 block into the same master surface. Exact baseline at rest.
type rgba [4]float64

func pixel(im *image.RGBA, x, y int) rgba {
	if x < 0 || y < 0 || x >= im.Rect.Dx() || y >= im.Rect.Dy() {
		return rgba{}
	}
	i := im.PixOffset(x, y)
	return rgba{float64(im.Pix[i]), float64(im.Pix[i+1]), float64(im.Pix[i+2]), float64(im.Pix[i+3])}
}
func interp(a, b rgba, t float64) rgba {
	var r rgba
	for k := range r {
		r[k] = a[k] + (b[k]-a[k])*t
	}
	return r
}
func sample(im *image.RGBA, x, y float64) rgba {
	ix, iy := int(math.Floor(x)), int(math.Floor(y))
	dx, dy := x-float64(ix), y-float64(iy)
	return interp(interp(pixel(im, ix, iy), pixel(im, ix+1, iy), dx), interp(pixel(im, ix, iy+1), pixel(im, ix+1, iy+1), dx), dy)
}
func over(bottom, top rgba) rgba {
	k := 1 - top[3]/255
	for i := range top {
		top[i] += bottom[i] * k
	}
	return top
}
func cubic(a, b, c, d, t float64) float64 {
	u := 1 - t
	return u*u*u*a + 3*u*u*t*b + 3*u*t*t*c + t*t*t*d
}
func lerp(a, b, t float64) float64 { return a + (b-a)*t }

// Mobile upper/lower cubic blink arcs, evaluated in the original eye crop.
func curve(x float64, a, b, c, d vec) float64 {
	if x <= a[0] {
		return a[1]
	}
	if x >= d[0] {
		return d[1]
	}
	lo, hi := 0.0, 1.0
	for i := 0; i < 12; i++ {
		t := (lo + hi) * .5
		if cubic(a[0], b[0], c[0], d[0], t) < x {
			lo = t
		} else {
			hi = t
		}
	}
	return cubic(a[1], b[1], c[1], d[1], (lo+hi)*.5)
}

func (r *aliveRig) paintEye(e *eyeRig, m motionFrame) {
	c := e.cfg
	w, h := c.Box[2]-c.Box[0], c.Box[3]-c.Box[1]
	blink := clamp(m.blink, 0, 1)
	shiftX, shiftY := m.gaze[0]*c.GazeX, m.gaze[1]*c.GazeY
	if math.Abs(shiftX) < .05 && math.Abs(shiftY) < .05 && blink <= .008 {
		return
	}
	upper, lower := e.upper, e.lower
	lc, rc := c.Left, c.Right
	eh := c.MaxY - c.MinY
	ew := rc[0] - lc[0]
	closed := .5*(lc[1]+rc[1]) + eh*.20
	ctrl := lerp(c.MinY-eh*.28, closed, blink) - eh*.26*math.Sin(blink*math.Pi)
	u0, u3 := vec{lc[0] - 2.5, lc[1] - .5}, vec{rc[0] + 2.5, rc[1] - .5}
	u1, u2 := vec{lc[0] + ew*.26, lerp(lc[1], ctrl, .88)}, vec{rc[0] - ew*.26, lerp(rc[1], ctrl, .88)}
	lctrl := c.MaxY + eh*.20 - eh*1.06*(clamp((blink-.52)/.48, 0, 1)*.96)
	l0, l3 := vec{lc[0] - 2.5, lc[1] + 1}, vec{rc[0] + 2.5, rc[1] + 1}
	l1, l2 := vec{lc[0] + ew*.28, lerp(c.MaxY, lctrl, .82)}, vec{rc[0] - ew*.28, lerp(c.MaxY, lctrl, .82)}
	for x := 0; x < w; x++ {
		sx := float64(c.Box[0]+x) + .5
		upper[x] = curve(sx, u0, u1, u2, u3)
		lower[x] = curve(sx, l0, l1, l2, l3)
	}
	for oy := c.Box[1] / 4; oy < (c.Box[3]+3)/4; oy++ {
		for ox := c.Box[0] / 4; ox < (c.Box[2]+3)/4; ox++ {
			var sum rgba
			for sy := oy * 4; sy < oy*4+4; sy++ {
				for sx := ox * 4; sx < ox*4+4; sx++ {
					v := pixel(r.master, sx, sy)
					x, y := sx-c.Box[0], sy-c.Box[1]
					if x >= 0 && x < w && y >= 0 && y < h {
						i := y*w + x
						if e.mask[i] {
							v = over(v, pixel(e.iris, x, y))
							v = over(v, sample(e.pupil, float64(x)-shiftX, float64(y)-shiftY))
						}
						if blink > .008 {
							yy := float64(sy) + .5
							if e.cover[i] && (blink >= .90 || yy <= upper[x] || (blink > .52 && yy >= lower[x])) {
								v = over(v, pixel(e.lid, x, y))
							}
							if e.cover[i] && float64(sx)+.5 >= u0[0] && float64(sx)+.5 <= u3[0] {
								a := clamp(c.Lash*.5+.7-math.Abs(yy-upper[x]), 0, 1)
								// Smooth eyelid stroke, bound to the calibrated region.
								v = over(v, rgba{a * float64(c.Ink[0]), a * float64(c.Ink[1]), a * float64(c.Ink[2]), a * 255})
							}
						}
					}
					for k := range sum {
						sum[k] += v[k]
					}
				}
			}
			i := (oy*side + ox) * 4
			r.work[i] = byte(math.Round(sum[2] / 16))
			r.work[i+1] = byte(math.Round(sum[1] / 16))
			r.work[i+2] = byte(math.Round(sum[0] / 16))
			r.work[i+3] = byte(math.Round(sum[3] / 16))
		}
	}
}

func bgraAt(b []byte, x, y int) rgba {
	if x < 0 || y < 0 || x >= side || y >= side {
		return rgba{}
	}
	i := (y*side + x) * 4
	return rgba{float64(b[i]), float64(b[i+1]), float64(b[i+2]), float64(b[i+3])}
}
func (r *aliveRig) render(m motionFrame) []byte {
	copy(r.work, r.base)
	for i := range r.eyes {
		r.paintEye(&r.eyes[i], m)
	}
	for y := 0; y < side; y++ {
		for x := 0; x < side; x++ {
			i := (y*side + x) * 4
			d := r.fields[y*side+x].displacement(m)
			if math.Abs(d[0]) < .001 && math.Abs(d[1]) < .001 {
				copy(r.output[i:i+4], r.work[i:i+4])
				continue
			}
			sx, sy := float64(x)-d[0], float64(y)-d[1]
			ix, iy := int(math.Floor(sx)), int(math.Floor(sy))
			dx, dy := sx-float64(ix), sy-float64(iy)
			v := interp(interp(bgraAt(r.work, ix, iy), bgraAt(r.work, ix+1, iy), dx), interp(bgraAt(r.work, ix, iy+1), bgraAt(r.work, ix+1, iy+1), dx), dy)
			for k := range v {
				r.output[i+k] = byte(math.Round(v[k]))
			}
		}
	}
	return r.output
}
