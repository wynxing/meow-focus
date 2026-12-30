package domain

import (
	"crypto/sha256"
	"encoding/binary"
)

const TogetherSurprise = "together"

// A finite, free virtual collection; never tied to extra coins, purchases,
// notification, pressure, or streaks. The first eligible settlement always
// brings a keepsake; subsequent settlements occasionally unlock another.
// Hashing server-owned IDs makes the choice stable and pseudo-random, not
// something a client's retry or random seed can reroll.
func PickCatSurprise(coupleID, focusID int64, owned []string, completedTogether bool) string {
	contains := func(kind string) bool {
		for _, item := range owned {
			if item == kind {
				return true
			}
		}
		return false
	}
	if completedTogether && !contains(TogetherSurprise) {
		return TogetherSurprise
	}
	missing := make([]string, 0, 4)
	for _, kind := range []string{"leaf", "feather", "pebble", "blossom"} {
		if !contains(kind) {
			missing = append(missing, kind)
		}
	}
	if len(missing) == 0 {
		return ""
	}
	var seed [16]byte
	binary.BigEndian.PutUint64(seed[:8], uint64(coupleID))
	binary.BigEndian.PutUint64(seed[8:], uint64(focusID))
	hash := sha256.Sum256(seed[:])
	if len(owned) != 0 && hash[0]%3 != 0 {
		return ""
	}
	return missing[int(hash[1])%len(missing)]
}
