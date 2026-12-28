package apphttp

import (
	"context"
	"net/http"
	"time"

	"github.com/wynxing/meow-focus/server/internal/account"
	"github.com/wynxing/meow-focus/server/internal/httpx"
	"github.com/wynxing/meow-focus/server/internal/store"
)

const companionSnapshotPath = "/api/v1/companion/snapshot"

func companionFailure(w http.ResponseWriter, status int, code string) {
	httpx.WriteJSON(w, status, map[string]string{"error": code})
}
func companionStoreFailure(w http.ResponseWriter, err error) {
	if store.IsCompanionUnavailable(err) {
		companionFailure(w, http.StatusUnprocessableEntity, "household_unavailable")
		return
	}
	companionFailure(w, http.StatusServiceUnavailable, "snapshot_unavailable")
}

// Only installed on the TLS/account router. The supplied token must remain
// valid for the same account/session across both observations, including if
// logout/refresh/recovery or household withdrawal occurred while a read waits.
func registerCompanionSnapshot(mux *http.ServeMux, st store.Store, svc *account.Service, clock func() time.Time) {
	if svc == nil {
		panic("companion snapshot requires secure accounts")
	}
	if clock == nil {
		clock = time.Now
	}
	mux.HandleFunc("GET "+companionSnapshotPath, func(w http.ResponseWriter, r *http.Request) {
		w.Header().Set("Cache-Control", "no-store")
		if r.Method != http.MethodGet {
			w.Header().Set("Allow", "GET")
			companionFailure(w, http.StatusMethodNotAllowed, "method_not_allowed")
			return
		}
		if r.TLS == nil {
			companionFailure(w, http.StatusUpgradeRequired, "https_required")
			return
		}
		uid, err := httpx.RequireUserID(r)
		if err != nil {
			companionFailure(w, http.StatusUnauthorized, "unauthorized")
			return
		}
		token := httpx.BearerToken(r)
		actual, session, err := svc.Authenticate(token)
		if err != nil || actual != uid || session == "" {
			companionFailure(w, http.StatusUnauthorized, "unauthorized")
			return
		}
		live := func() bool {
			a, sid, e := svc.Authenticate(token)
			if e != nil || a != uid || sid != session {
				companionFailure(w, http.StatusUnauthorized, "unauthorized")
				return false
			}
			return true
		}
		if r.URL.RawQuery != "" || r.ContentLength != 0 || len(r.TransferEncoding) != 0 {
			companionFailure(w, http.StatusBadRequest, "unexpected_input")
			return
		}
		ctx, cancel := context.WithTimeout(r.Context(), 3*time.Second)
		defer cancel()
		initial, err := st.ObserveCompanion(ctx, uid, clock().UTC())
		if !live() {
			return
		}
		if err != nil {
			companionStoreFailure(w, err)
			return
		}
		// Re-read the minimal observation immediately before writing, not a
		// full dashboard or persisted timer. If focus finished or was aborted
		// in the meantime, send only the fresh cat state; if the household
		// changed, never return either old or newly discovered household data.
		current, err := st.ObserveCompanion(ctx, uid, clock().UTC())
		if !live() {
			return
		}
		if err != nil {
			if store.IsCompanionUnavailable(err) {
				companionFailure(w, http.StatusForbidden, "household_changed")
			} else {
				companionStoreFailure(w, err)
			}
			return
		}
		if initial.CoupleID != current.CoupleID {
			companionFailure(w, http.StatusForbidden, "household_changed")
			return
		}
		if ctx.Err() != nil || current.Display.ObservedAtMS < initial.Display.ObservedAtMS {
			companionFailure(w, http.StatusServiceUnavailable, "snapshot_unavailable")
			return
		}
		// The scope never crosses this boundary. As with any API, a response
		// already delivered to the client cannot be recalled.
		httpx.WriteJSON(w, http.StatusOK, current.Display)
	})
}
