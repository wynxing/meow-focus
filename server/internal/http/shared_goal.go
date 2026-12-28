package apphttp

import (
	"bytes"
	"encoding/json"
	"errors"
	"io"
	"mime"
	"net/http"
	"strconv"
	"time"

	"github.com/wynxing/meow-focus/server/internal/account"
	"github.com/wynxing/meow-focus/server/internal/httpx"
	"github.com/wynxing/meow-focus/server/internal/store"
)

const sharedGoalPath = "/api/v1/couples/shared-goal"
const sharedGoalBodyLimit = 4096

// Expose the viewer-relative proposer flag, never an additional personal ID,
// personal session history, balance, or an old cached household snapshot.
type sharedGoalResponse struct {
	CoupleID       int64                     `json:"couple_id"`
	Revision       int64                     `json:"revision"`
	State          string                    `json:"state"`
	TargetMinutes  int                       `json:"target_minutes,omitempty"`
	Timezone       string                    `json:"timezone,omitempty"`
	ProposedBySelf *bool                     `json:"proposed_by_self,omitempty"`
	ActiveFrom     *time.Time                `json:"active_from,omitempty"`
	Progress       *store.SharedGoalProgress `json:"progress,omitempty"`
}

func makeSharedGoalResponse(uid int64, g store.SharedGoalView) sharedGoalResponse {
	out := sharedGoalResponse{CoupleID: g.CoupleID, Revision: g.Revision, State: g.State, TargetMinutes: g.TargetMinutes, Timezone: g.Timezone}
	if g.State == "proposed" {
		mine := g.ProposedBy == uid
		out.ProposedBySelf = &mine
	}
	if g.State == "active" {
		out.ActiveFrom = g.ActiveFrom
		out.Progress = g.Progress
	}
	return out
}

func goalFailure(w http.ResponseWriter, status int, code string) {
	httpx.WriteJSON(w, status, map[string]string{"error": code})
}
func goalStoreFailure(w http.ResponseWriter, err error) {
	switch {
	case errors.Is(err, store.ErrInvalidInput):
		goalFailure(w, http.StatusBadRequest, "invalid_goal_request")
	case errors.Is(err, store.ErrUnauthorized):
		goalFailure(w, http.StatusUnauthorized, "unauthorized")
	case errors.Is(err, store.ErrNotPaired):
		goalFailure(w, http.StatusUnprocessableEntity, "household_unavailable")
	case errors.Is(err, store.ErrForbidden):
		goalFailure(w, http.StatusForbidden, "household_changed")
	case errors.Is(err, store.ErrNotFound):
		goalFailure(w, http.StatusNotFound, "receipt_not_found")
	default:
		// Do not serialize SQL/internal errors, which may include private values.
		goalFailure(w, http.StatusServiceUnavailable, "goal_temporarily_unavailable")
	}
}

// This route is registered exclusively by NewSecureRouter. Defense in depth:
// the middleware's verified user AND a currently valid access token must
// match. Re-evaluate after reading the request body and before returning
// newly shared data. No query-token or X-User-ID authentication.
func liveGoalUser(w http.ResponseWriter, r *http.Request, svc *account.Service) (int64, bool) {
	if r.TLS == nil {
		goalFailure(w, http.StatusUpgradeRequired, "https_required")
		return 0, false
	}
	uid, err := httpx.RequireUserID(r)
	if err != nil {
		goalFailure(w, http.StatusUnauthorized, "unauthorized")
		return 0, false
	}
	actual, _, err := svc.Authenticate(httpx.BearerToken(r))
	if err != nil || actual != uid {
		goalFailure(w, http.StatusUnauthorized, "unauthorized")
		return 0, false
	}
	if r.URL.RawQuery != "" {
		goalFailure(w, http.StatusBadRequest, "unexpected_query")
		return 0, false
	}
	return uid, true
}

func goalHouseholdStillCurrent(w http.ResponseWriter, st store.Store, uid, coupleID int64) bool {
	current, ok := st.GetCoupleIDForUser(uid)
	if !ok || current != coupleID {
		goalFailure(w, http.StatusForbidden, "household_changed")
		return false
	}
	return true
}

// Reject duplicate/unknown/case-variant keys, null values, trailing JSON,
// missing revision (including first proposal revision zero), and fields that
// aren't appropriate for this action. JSON decoder's default struct matching
// alone accepts ambiguous duplicate keys; consent commands must not.
func decodeSharedGoalCommand(w http.ResponseWriter, r *http.Request) (store.SharedGoalCommand, bool) {
	var cmd store.SharedGoalCommand
	media, _, err := mime.ParseMediaType(r.Header.Get("Content-Type"))
	if err != nil || media != "application/json" {
		goalFailure(w, http.StatusUnsupportedMediaType, "json_required")
		return cmd, false
	}
	r.Body = http.MaxBytesReader(w, r.Body, sharedGoalBodyLimit)
	defer r.Body.Close()
	raw, err := io.ReadAll(r.Body)
	if err != nil {
		var large *http.MaxBytesError
		if errors.As(err, &large) {
			goalFailure(w, http.StatusRequestEntityTooLarge, "goal_body_too_large")
		} else {
			goalFailure(w, http.StatusBadRequest, "invalid_goal_request")
		}
		return cmd, false
	}
	bad := func() (store.SharedGoalCommand, bool) {
		goalFailure(w, http.StatusBadRequest, "invalid_goal_request")
		return cmd, false
	}
	dec := json.NewDecoder(bytes.NewReader(raw))
	start, err := dec.Token()
	if err != nil || start != json.Delim('{') {
		return bad()
	}
	allowed := map[string]bool{"request_id": true, "couple_id": true, "expected_revision": true, "action": true, "target_minutes": true, "timezone": true}
	seen := map[string]bool{}
	for dec.More() {
		token, err := dec.Token()
		key, ok := token.(string)
		if err != nil || !ok || !allowed[key] || seen[key] {
			return bad()
		}
		var value json.RawMessage
		if err := dec.Decode(&value); err != nil || bytes.Equal(bytes.TrimSpace(value), []byte("null")) {
			return bad()
		}
		seen[key] = true
	}
	end, err := dec.Token()
	if err != nil || end != json.Delim('}') {
		return bad()
	}
	if err := dec.Decode(new(any)); err != io.EOF {
		return bad()
	}
	for _, key := range []string{"request_id", "couple_id", "expected_revision", "action"} {
		if !seen[key] {
			return bad()
		}
	}
	if err := json.Unmarshal(raw, &cmd); err != nil {
		return bad()
	}
	switch cmd.Action {
	case "propose":
		if !seen["target_minutes"] || !seen["timezone"] {
			return bad()
		}
	case "confirm", "pause":
		if seen["target_minutes"] || seen["timezone"] {
			return bad()
		}
	default:
		return bad()
	}
	return cmd, true
}

// No goal data or mutation route is installed for nickname/JWT auth. The
// current public version continues to work as before; old servers expose no
// capability and the client must not use legacy writes as a fallback.
func registerSharedGoals(mux *http.ServeMux, st store.Store, svc *account.Service, clock func() time.Time) {
	if svc == nil {
		panic("shared goals require secure accounts")
	}
	if clock == nil {
		clock = time.Now
	}
	mux.HandleFunc("GET "+sharedGoalPath, func(w http.ResponseWriter, r *http.Request) {
		uid, ok := liveGoalUser(w, r, svc)
		if !ok {
			return
		}
		g, err := st.GetSharedGoal(uid, clock().UTC())
		if err != nil {
			goalStoreFailure(w, err)
			return
		}
		if _, ok := liveGoalUser(w, r, svc); !ok {
			return
		}
		if !goalHouseholdStillCurrent(w, st, uid, g.CoupleID) {
			return
		}
		httpx.WriteJSON(w, http.StatusOK, makeSharedGoalResponse(uid, g))
	})
	mux.HandleFunc("POST "+sharedGoalPath+"/command", func(w http.ResponseWriter, r *http.Request) {
		uid, ok := liveGoalUser(w, r, svc)
		if !ok {
			return
		}
		cmd, ok := decodeSharedGoalCommand(w, r)
		if !ok {
			return
		}
		// An access token may have been revoked while the body was arriving.
		if _, ok := liveGoalUser(w, r, svc); !ok {
			return
		}
		receipt, err := st.ApplySharedGoal(uid, cmd, clock)
		if err != nil {
			goalStoreFailure(w, err)
			return
		}
		if _, ok := liveGoalUser(w, r, svc); !ok {
			return
		}
		if !goalHouseholdStillCurrent(w, st, uid, cmd.CoupleID) {
			return
		}
		// Applied, conflict, and not_allowed are stable *receipts*, not a
		// fresh state snapshot. No duplicate reward or event notification.
		httpx.WriteJSON(w, http.StatusOK, receipt)
	})
	mux.HandleFunc("GET "+sharedGoalPath+"/receipts/{coupleID}/{id}", func(w http.ResponseWriter, r *http.Request) {
		uid, ok := liveGoalUser(w, r, svc)
		if !ok {
			return
		}
		raw := r.PathValue("coupleID")
		id, err := strconv.ParseInt(raw, 10, 64)
		if err != nil || id <= 0 || strconv.FormatInt(id, 10) != raw {
			goalFailure(w, http.StatusBadRequest, "invalid_goal_request")
			return
		}
		receipt, err := st.GetSharedGoalReceipt(uid, id, r.PathValue("id"))
		if err != nil {
			goalStoreFailure(w, err)
			return
		}
		if _, ok := liveGoalUser(w, r, svc); !ok {
			return
		}
		if !goalHouseholdStillCurrent(w, st, uid, id) {
			return
		}
		httpx.WriteJSON(w, http.StatusOK, receipt)
	})
}
