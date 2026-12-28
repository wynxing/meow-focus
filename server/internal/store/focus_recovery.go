package store

import "github.com/wynxing/meow-focus/server/internal/domain"

type focusRequestKey struct {
	userID int64
	id     string
}

func validFocusRequestID(id string) bool {
	if len(id) < 16 || len(id) > 64 {
		return false
	}
	for _, ch := range id {
		if !(ch >= 'a' && ch <= 'z' || ch >= 'A' && ch <= 'Z' || ch >= '0' && ch <= '9' || ch == '-' || ch == '_') {
			return false
		}
	}
	return true
}

func sameFocusRequest(sess domain.FocusSession, tag, mode string, targetMinutes int) bool {
	return sess.Tag == tag && sess.Mode == mode && sess.TargetMinutes == targetMinutes
}
