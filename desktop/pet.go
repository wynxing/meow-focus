// Package main is a deliberately offline Windows shell experiment. It never
// starts or settles a focus session and never accesses an account or backend.
package main

import (
	"fmt"
	"image"
	"image/png"
	"io"
	"os"
	"path/filepath"
)

const side = 256

type breed struct {
	key, label string
}

var breeds = [...]breed{
	{"orange", "橘猫"}, {"calico", "三花"}, {"ragdoll", "布偶"},
	{"siamese", "暹罗"}, {"british_shorthair", "英短"},
}

type pose int

const (
	home pose = iota
	study
)

type appearance struct {
	breed int
	pose  pose
}

func (a appearance) asset() (string, error) {
	if a.breed < 0 || a.breed >= len(breeds) || (a.pose != home && a.pose != study) {
		return "", fmt.Errorf("invalid demonstration appearance")
	}
	p := "home"
	if a.pose == study {
		p = "study"
	}
	return "cat_" + breeds[a.breed].key + "_" + p + ".png", nil
}

// Load only an allowlisted complete source illustration. The package is
// deliberately portable: no registry, no account cache, no asset download.
func loadPet(dir string, a appearance) ([]byte, error) {
	name, err := a.asset()
	if err != nil {
		return nil, err
	}
	f, err := os.Open(filepath.Join(dir, name))
	if err != nil {
		return nil, err
	}
	defer f.Close()
	st, err := f.Stat()
	if err != nil || !st.Mode().IsRegular() || st.Size() > 8<<20 {
		return nil, fmt.Errorf("invalid PNG asset")
	}
	c, err := png.DecodeConfig(io.LimitReader(f, 8<<20))
	if err != nil || c.Width != 1024 || c.Height != 1024 {
		return nil, fmt.Errorf("expected 1024x1024 original illustration")
	}
	if _, err = f.Seek(0, io.SeekStart); err != nil {
		return nil, err
	}
	im, err := png.Decode(io.LimitReader(f, 8<<20))
	if err != nil {
		return nil, err
	}
	return premultipliedBGRA(im, side)
}

// Win32 layered windows use premultiplied BGRA, top-down. Average the entire
// intact master in alpha-premultiplied space: no resliced head/ears/tail and
// no artificial matte at the transparent edge.
func premultipliedBGRA(im image.Image, n int) ([]byte, error) {
	b := im.Bounds()
	if n <= 0 || n > 1024 || b.Dx() != b.Dy() || b.Dx() < n || b.Dx() > 1024 || b.Dx()%n != 0 {
		return nil, fmt.Errorf("unsupported image dimensions")
	}
	step := b.Dx() / n
	div := uint64(step*step) * 257
	out := make([]byte, n*n*4)
	for y := 0; y < n; y++ {
		for x := 0; x < n; x++ {
			var r, g, bl, a uint64
			for sy := 0; sy < step; sy++ {
				for sx := 0; sx < step; sx++ {
					pr, pg, pb, pa := im.At(b.Min.X+x*step+sx, b.Min.Y+y*step+sy).RGBA()
					r += uint64(pr)
					g += uint64(pg)
					bl += uint64(pb)
					a += uint64(pa)
				}
			}
			i := (y*n + x) * 4
			out[i] = byte((bl + div/2) / div)
			out[i+1] = byte((g + div/2) / div)
			out[i+2] = byte((r + div/2) / div)
			out[i+3] = byte((a + div/2) / div)
		}
	}
	return out, nil
}

type rect struct{ left, top, right, bottom int32 }
type point struct{ x, y int32 }

// Reset near the bottom right of the primary work area, not on the taskbar.
// The tray offers reset even with complete click-through enabled.
func resetPosition(work rect, size int32) point {
	x, y := work.right-size-24, work.bottom-size-24
	if x < work.left {
		x = work.left
	}
	if y < work.top {
		y = work.top
	}
	return point{x, y}
}
