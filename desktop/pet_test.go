package main

import (
	"image"
	"image/color"
	"path/filepath"
	"testing"
)

func TestEveryOriginalPoseHasTransparentPremultipliedContour(t *testing.T) {
	dir := filepath.Join("..", "mobile", "assets", "images", "v2", "cats")
	for b := range breeds {
		for _, p := range []pose{home, study} {
			a := appearance{b, p}
			name, _ := a.asset()
			t.Run(name, func(t *testing.T) {
				pixels, err := loadPet(dir, a)
				if err != nil {
					t.Fatal(err)
				}
				if len(pixels) != side*side*4 {
					t.Fatal("bad size")
				}
				var clear, solid, edge int
				for i := 0; i < len(pixels); i += 4 {
					alpha := pixels[i+3]
					if pixels[i] > alpha || pixels[i+1] > alpha || pixels[i+2] > alpha {
						t.Fatal("not premultiplied")
					}
					switch alpha {
					case 0:
						clear++
					case 255:
						solid++
					default:
						edge++
					}
				}
				if clear == 0 || solid == 0 || edge == 0 {
					t.Fatalf("missing contour: clear %d solid %d edge %d", clear, solid, edge)
				}
			})
		}
	}
}
func TestPremultiplyAveragesTransparentPixelWithoutMatte(t *testing.T) {
	im := image.NewNRGBA(image.Rect(0, 0, 2, 2))
	im.SetNRGBA(0, 0, color.NRGBA{R: 255, A: 255})
	im.SetNRGBA(1, 0, color.NRGBA{G: 255, A: 0})
	p, err := premultipliedBGRA(im, 1)
	if err != nil {
		t.Fatal(err)
	}
	if p[0] != 0 || p[1] != 0 || p[2] != 64 || p[3] != 64 {
		t.Fatalf("got %v", p)
	}
}
func TestOnlyKnownAssetNames(t *testing.T) {
	for _, a := range []appearance{{-1, home}, {len(breeds), home}, {0, 7}} {
		if _, err := a.asset(); err == nil {
			t.Fatal("accepted invalid selection")
		}
	}
}
func TestResetPosition(t *testing.T) {
	if got := resetPosition(rect{0, 0, 1920, 1040}, side); got != (point{1640, 760}) {
		t.Fatal(got)
	}
	if got := resetPosition(rect{-200, -100, -50, 0}, side); got != (point{-200, -100}) {
		t.Fatal(got)
	}
}
