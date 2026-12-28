package auth

import (
	"net/http/httptest"
	"testing"
	"time"
)

func TestAccountLimiterBoundedAndRecovers(t *testing.T) {
	now := time.Now()
	l := accountLimiter{buckets: make(map[string]bucket), clock: func() time.Time { return now }}
	a := httptest.NewRequest("POST", "https://example.invalid", nil)
	a.RemoteAddr = "192.0.2.1:12345"
	b := httptest.NewRequest("POST", "https://example.invalid", nil)
	b.RemoteAddr = "192.0.2.2:12345"
	for i := 0; i < 10; i++ {
		if !l.allow(a, "Test") {
			t.Fatalf("unexpected limit at %d", i)
		}
	}
	if l.allow(b, "test") {
		t.Fatal("principal bypass via IP/case")
	}
	if !l.allow(b, "another") {
		t.Fatal("other account was blocked")
	}
	now = now.Add(5 * time.Minute)
	if !l.allow(a, "test") {
		t.Fatal("temporary limit did not recover")
	}
	for i := 0; i < 29; i++ {
		if !l.allow(a, "") {
			t.Fatal("unexpected source limit")
		}
	}
	a.Header.Set("X-Forwarded-For", "198.51.100.5")
	if l.allow(a, "") {
		t.Fatal("forwarded header bypass")
	}
}
