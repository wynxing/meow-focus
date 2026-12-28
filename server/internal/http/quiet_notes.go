package apphttp

import (
	"bytes"
	"encoding/json"
	"errors"
	"io"
	"mime"
	"net/http"
	"strconv"
	"strings"
	"time"
	"unicode/utf8"

	"github.com/wynxing/meow-focus/server/internal/account"
	"github.com/wynxing/meow-focus/server/internal/httpx"
	"github.com/wynxing/meow-focus/server/internal/store"
)

const quietNotesPath = "/api/v1/couples/quiet-notes"
const quietNoteBodyLimit = 2048

func quietNoteFailure(w http.ResponseWriter, status int, code string) {
	httpx.WriteJSON(w, status, map[string]string{"error": code})
}
func quietNoteStoreFailure(w http.ResponseWriter, err error) {
	switch {
	case errors.Is(err, store.ErrInvalidInput):
		quietNoteFailure(w, http.StatusBadRequest, "invalid_note_request")
	case errors.Is(err, store.ErrUnauthorized):
		quietNoteFailure(w, http.StatusUnauthorized, "unauthorized")
	case errors.Is(err, store.ErrNotPaired):
		quietNoteFailure(w, http.StatusUnprocessableEntity, "household_unavailable")
	case errors.Is(err, store.ErrForbidden):
		quietNoteFailure(w, http.StatusForbidden, "household_changed")
	case errors.Is(err, store.ErrQuietNoteChanged):
		quietNoteFailure(w, http.StatusConflict, "board_changed")
	case errors.Is(err, store.ErrNotFound):
		quietNoteFailure(w, http.StatusNotFound, "receipt_not_found")
	default:
		quietNoteFailure(w, http.StatusServiceUnavailable, "notes_temporarily_unavailable")
	}
}
func liveNoteUser(w http.ResponseWriter, r *http.Request, svc *account.Service) (int64, bool) {
	if r.TLS == nil {
		quietNoteFailure(w, http.StatusUpgradeRequired, "https_required")
		return 0, false
	}
	uid, err := httpx.RequireUserID(r)
	if err != nil {
		quietNoteFailure(w, http.StatusUnauthorized, "unauthorized")
		return 0, false
	}
	actual, _, err := svc.Authenticate(httpx.BearerToken(r))
	if err != nil || actual != uid {
		quietNoteFailure(w, http.StatusUnauthorized, "unauthorized")
		return 0, false
	}
	if r.URL.RawQuery != "" {
		quietNoteFailure(w, http.StatusBadRequest, "unexpected_query")
		return 0, false
	}
	return uid, true
}

// Go JSON decoding replaces invalid UTF-8 and unpaired UTF-16 surrogates
// with U+FFFD. For user text, silent transformation would accept a different
// payload from what the author submitted. Check syntax and Unicode scalar
// values first. An explicitly submitted U+FFFD is still a legitimate scalar.
func validNoteJSON(raw []byte) bool {
	if !utf8.Valid(raw) || !json.Valid(raw) {
		return false
	}
	inString := false
	for i := 0; i < len(raw); i++ {
		ch := raw[i]
		if ch == '"' {
			inString = !inString
			continue
		}
		if !inString || ch != '\\' {
			continue
		}
		i++
		if raw[i] != 'u' {
			continue
		} // json.Valid assures full escapes.
		code, _ := strconv.ParseUint(string(raw[i+1:i+5]), 16, 16)
		i += 4
		if code >= 0xDC00 && code <= 0xDFFF {
			return false
		}
		if code >= 0xD800 && code <= 0xDBFF {
			if i+6 >= len(raw) || raw[i+1] != '\\' || raw[i+2] != 'u' {
				return false
			}
			low, err := strconv.ParseUint(string(raw[i+3:i+7]), 16, 16)
			if err != nil || low < 0xDC00 || low > 0xDFFF {
				return false
			}
			i += 6
		}
	}
	return true
}

func decodeQuietNoteCommand(w http.ResponseWriter, r *http.Request) (store.QuietNoteCommand, bool) {
	var cmd store.QuietNoteCommand
	media, params, err := mime.ParseMediaType(r.Header.Get("Content-Type"))
	if err != nil || media != "application/json" || (params["charset"] != "" && !strings.EqualFold(params["charset"], "utf-8")) {
		quietNoteFailure(w, http.StatusUnsupportedMediaType, "json_required")
		return cmd, false
	}
	r.Body = http.MaxBytesReader(w, r.Body, quietNoteBodyLimit)
	defer r.Body.Close()
	raw, err := io.ReadAll(r.Body)
	if err != nil {
		var large *http.MaxBytesError
		if errors.As(err, &large) {
			quietNoteFailure(w, http.StatusRequestEntityTooLarge, "note_body_too_large")
		} else {
			quietNoteFailure(w, http.StatusBadRequest, "invalid_note_request")
		}
		return cmd, false
	}
	bad := func() (store.QuietNoteCommand, bool) {
		quietNoteFailure(w, http.StatusBadRequest, "invalid_note_request")
		return store.QuietNoteCommand{}, false
	}
	if !validNoteJSON(raw) {
		return bad()
	}
	dec := json.NewDecoder(bytes.NewReader(raw))
	start, err := dec.Token()
	if err != nil || start != json.Delim('{') {
		return bad()
	}
	allowed := map[string]bool{"request_id": true, "couple_id": true, "expected_revision": true, "action": true, "body": true}
	seen := map[string]bool{}
	for dec.More() {
		token, err := dec.Token()
		key, ok := token.(string)
		if err != nil || !ok || !allowed[key] || seen[key] {
			return bad()
		}
		var field json.RawMessage
		if err = dec.Decode(&field); err != nil || bytes.Equal(bytes.TrimSpace(field), []byte("null")) {
			return bad()
		}
		seen[key] = true
	}
	end, err := dec.Token()
	if err != nil || end != json.Delim('}') {
		return bad()
	}
	if err = dec.Decode(new(any)); err != io.EOF {
		return bad()
	}
	for _, key := range []string{"request_id", "couple_id", "expected_revision", "action"} {
		if !seen[key] {
			return bad()
		}
	}
	if err = json.Unmarshal(raw, &cmd); err != nil {
		return bad()
	}
	switch cmd.Action {
	case "write":
		if !seen["body"] {
			return bad()
		}
	case "enable", "disable", "retract":
		if seen["body"] {
			return bad()
		}
	default:
		return bad()
	}
	return cmd, true
}

// Recheck the exact revision for content responses, and current active
// membership for receipts. No note content is loaded by this second check.
// The final authentication check also catches a session revoked during it.
func noteScopeBeforeResponse(w http.ResponseWriter, r *http.Request, st store.Store, svc *account.Service, uid, coupleID int64, revision *int64) bool {
	if _, ok := liveNoteUser(w, r, svc); !ok {
		return false
	}
	if err := st.CheckQuietNoteScope(uid, coupleID, revision); err != nil {
		quietNoteStoreFailure(w, err)
		return false
	}
	if _, ok := liveNoteUser(w, r, svc); !ok {
		return false
	}
	return true
}

func registerQuietNotes(mux *http.ServeMux, st store.Store, svc *account.Service, clock func() time.Time) {
	if svc == nil {
		panic("quiet notes require secure accounts")
	}
	if clock == nil {
		clock = time.Now
	}
	mux.HandleFunc("GET "+quietNotesPath, func(w http.ResponseWriter, r *http.Request) {
		uid, ok := liveNoteUser(w, r, svc)
		if !ok {
			return
		}
		v, err := st.GetQuietNotes(uid)
		if err != nil {
			quietNoteStoreFailure(w, err)
			return
		}
		if !noteScopeBeforeResponse(w, r, st, svc, uid, v.CoupleID, &v.Revision) {
			return
		}
		httpx.WriteJSON(w, http.StatusOK, v)
	})
	mux.HandleFunc("POST "+quietNotesPath+"/command", func(w http.ResponseWriter, r *http.Request) {
		uid, ok := liveNoteUser(w, r, svc)
		if !ok {
			return
		}
		cmd, ok := decodeQuietNoteCommand(w, r)
		if !ok {
			return
		}
		if _, ok = liveNoteUser(w, r, svc); !ok {
			return
		}
		receipt, err := st.ApplyQuietNote(uid, cmd, clock)
		if err != nil {
			quietNoteStoreFailure(w, err)
			return
		}
		if !noteScopeBeforeResponse(w, r, st, svc, uid, cmd.CoupleID, nil) {
			return
		}
		// No text, notification, reward, or current snapshot in the receipt.
		httpx.WriteJSON(w, http.StatusOK, receipt)
	})
	mux.HandleFunc("GET "+quietNotesPath+"/receipts/{coupleID}/{id}", func(w http.ResponseWriter, r *http.Request) {
		uid, ok := liveNoteUser(w, r, svc)
		if !ok {
			return
		}
		raw := r.PathValue("coupleID")
		coupleID, err := strconv.ParseInt(raw, 10, 64)
		if err != nil || coupleID <= 0 || strconv.FormatInt(coupleID, 10) != raw {
			quietNoteFailure(w, http.StatusBadRequest, "invalid_note_request")
			return
		}
		receipt, err := st.GetQuietNoteReceipt(uid, coupleID, r.PathValue("id"))
		if err != nil && !errors.Is(err, store.ErrNotFound) {
			quietNoteStoreFailure(w, err)
			return
		}
		// A missing receipt must not mean "safe to retry" after membership or
		// authentication was revoked during lookup.
		if !noteScopeBeforeResponse(w, r, st, svc, uid, coupleID, nil) {
			return
		}
		if err != nil {
			quietNoteStoreFailure(w, err)
			return
		}
		httpx.WriteJSON(w, http.StatusOK, receipt)
	})
}
