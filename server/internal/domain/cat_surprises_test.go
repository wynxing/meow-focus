package domain

import "testing"

func TestCatSurprisePickerBoundedDeterministic(t *testing.T) {
	owned := []string{}
	if PickCatSurprise(10, 1, owned, false) == "" {
		t.Fatal("first qualifying focus must discover a keepsake")
	}
	misses, finds := 0, 0
	for i := int64(1); i < 1000; i++ {
		kind := PickCatSurprise(10, i, owned, false)
		if kind != PickCatSurprise(10, i, owned, false) {
			t.Fatal("picker is not stable")
		}
		if kind == "" {
			misses++
			continue
		}
		if kind == TogetherSurprise {
			t.Fatal("solo got together keepsake")
		}
		for _, old := range owned {
			if old == kind {
				t.Fatal("duplicate keepsake", kind)
			}
		}
		owned = append(owned, kind)
		finds++
	}
	if finds != 4 || misses == 0 {
		t.Fatalf("finds %d misses %d", finds, misses)
	}
	if PickCatSurprise(10, 1001, owned, true) != TogetherSurprise {
		t.Fatal("genuine together missing")
	}
	owned = append(owned, TogetherSurprise)
	if PickCatSurprise(10, 1001, owned, true) != "" {
		t.Fatal("full album generated duplicate")
	}
}
