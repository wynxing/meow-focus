package main

import (
	"bytes"
	"context"
	"crypto/tls"
	"encoding/base64"
	"encoding/json"
	"errors"
	"io"
	"mime"
	"net/http"
	"net/url"
	"regexp"
	"strings"
	"sync"
	"time"
	"unicode/utf8"
)

// Fixed non-secret errors. HTTP response bodies, request URL, account input,
// credentials, server identifiers and underlying transport errors never enter
// the UI/logs through these errors.
var (
	errSecureEndpoint       = errors.New("安全连接需要有效 HTTPS 地址")
	errCompanionUnsupported = errors.New("服务器尚不支持安全跨端同步")
	errDifferentServer      = errors.New("服务器身份变化，请重新确认")
	errCompanionNetwork     = errors.New("同步暂不可用")
	errCompanionResponse    = errors.New("同步信息无效")
	errCompanionLogin       = errors.New("安全会话失效，请重新登录")
	errCompanionHouse       = errors.New("当前没有可用的共养小屋")
	errCompanionRate        = errors.New("请求太频繁，请稍后重试")
)

const companionBodyLimit = 4096

var serverIDPattern = regexp.MustCompile(`^[a-zA-Z0-9_-]{16,128}$`)
var sessionIDPattern = regexp.MustCompile(`^[a-f0-9]{64}$`)
var loginPattern = regexp.MustCompile(`^[a-zA-Z0-9._-]{3,64}$`)

type companionEndpoint struct {
	origin   *url.URL
	serverID string
	client   *http.Client
}

func secureCompanionOrigin(raw string) (*url.URL, error) {
	u, err := url.Parse(strings.TrimSpace(raw))
	if err != nil || u.Scheme != "https" || u.Hostname() == "" || u.User != nil || u.RawQuery != "" || u.ForceQuery ||
		u.Fragment != "" || strings.Contains(raw, "#") || u.Opaque != "" || u.RawPath != "" ||
		(u.Path != "" && u.Path != "/" && u.Path != "/api/v1" && u.Path != "/api/v1/") {
		return nil, errSecureEndpoint
	}
	u.Path = ""
	return u, nil
}

func newCompanionHTTP() *http.Client {
	transport := http.DefaultTransport.(*http.Transport).Clone()
	// System roots, certificate/hostname checks always enabled. No fallback
	// protocol or custom insecure certificate bypass; no response cookie jar.
	transport.TLSClientConfig = &tls.Config{MinVersion: tls.VersionTLS12}
	transport.MaxIdleConnsPerHost = 1
	transport.MaxConnsPerHost = 2
	transport.ResponseHeaderTimeout = 5 * time.Second
	return companionHTTPWithTransport(transport)
}
func companionHTTPWithTransport(transport http.RoundTripper) *http.Client {
	return &http.Client{Transport: transport, Timeout: 8 * time.Second,
		CheckRedirect: func(_ *http.Request, _ []*http.Request) error { return http.ErrUseLastResponse }}
}

func probeCompanion(ctx context.Context, raw, expected string) (*companionEndpoint, error) {
	return probeCompanionWithHTTP(ctx, raw, expected, newCompanionHTTP())
}

// Test seam for a locally trusted fixture CA. Production callers have only
// probeCompanion, which uses the OS root store and ordinary TLS checks.
func probeCompanionWithHTTP(ctx context.Context, raw, expected string, client *http.Client) (*companionEndpoint, error) {
	origin, err := secureCompanionOrigin(raw)
	if err != nil {
		return nil, err
	}
	e := &companionEndpoint{origin: origin, serverID: expected, client: client}
	id, err := e.health(ctx)
	if err != nil {
		return nil, err
	}
	e.serverID = id
	return e, nil
}

func (e *companionEndpoint) health(ctx context.Context) (string, error) {
	raw, err := e.request(ctx, http.MethodGet, "/healthz", "", nil, http.StatusOK)
	if err != nil {
		return "", err
	}
	object, err := objectFields(raw)
	if err != nil {
		return "", err
	}
	var status, mode, capability, id string
	if !decodeField(object, "status", &status) || status != "ok" || !decodeField(object, "auth_mode", &mode) || mode != "account" ||
		!decodeField(object, "companion_snapshot", &capability) || capability != "v1" || !decodeField(object, "server_id", &id) || !serverIDPattern.MatchString(id) {
		return "", errCompanionUnsupported
	}
	if e.serverID != "" && id != e.serverID {
		return "", errDifferentServer
	}
	return id, nil
}

func (e *companionEndpoint) request(ctx context.Context, method, path, access string, body []byte, want int) ([]byte, error) {
	// All credentials confined to explicitly enumerated relative routes.
	switch path {
	case "/healthz", "/api/v1/companion/snapshot":
		if method != http.MethodGet || len(body) != 0 {
			return nil, errCompanionResponse
		}
	case "/api/v1/auth/account/login", "/api/v1/auth/account/refresh", "/api/v1/auth/account/logout":
		if method != http.MethodPost {
			return nil, errCompanionResponse
		}
	default:
		return nil, errCompanionResponse
	}
	u := *e.origin
	u.Path = path
	req, err := http.NewRequestWithContext(ctx, method, u.String(), bytes.NewReader(body))
	if err != nil {
		return nil, errCompanionNetwork
	}
	req.Header.Set("Accept", "application/json")
	req.Header.Set("Cache-Control", "no-store")
	if body != nil {
		req.Header.Set("Content-Type", "application/json")
	}
	if access != "" {
		req.Header.Set("Authorization", "Bearer "+access)
	}
	res, err := e.client.Do(req)
	if err != nil {
		return nil, errCompanionNetwork
	}
	defer res.Body.Close()
	if res.TLS == nil || len(res.TLS.VerifiedChains) == 0 || res.Request == nil || res.Request.URL.Scheme != "https" || res.Request.URL.Host != e.origin.Host {
		return nil, errSecureEndpoint
	}
	if e.serverID != "" && res.Header.Get("X-MeowFocus-Server-ID") != e.serverID {
		return nil, errDifferentServer
	}
	if res.StatusCode != want {
		switch res.StatusCode {
		case 401:
			return nil, errCompanionLogin
		case 403, 422:
			return nil, errCompanionHouse
		case 429:
			return nil, errCompanionRate
		case 404, 426:
			return nil, errCompanionUnsupported
		default:
			return nil, errCompanionNetwork
		}
	}
	if res.Header.Get("Cache-Control") != "no-store" {
		return nil, errCompanionResponse
	}
	if want == http.StatusNoContent {
		return nil, nil
	}
	media, _, err := mime.ParseMediaType(res.Header.Get("Content-Type"))
	if err != nil || media != "application/json" {
		return nil, errCompanionResponse
	}
	raw, err := io.ReadAll(io.LimitReader(res.Body, companionBodyLimit+1))
	if err != nil || len(raw) > companionBodyLimit || !utf8.Valid(raw) {
		return nil, errCompanionResponse
	}
	return raw, nil
}

// Reject duplicate keys and trailing JSON. Snapshot fields subsequently use
// an exact, non-null whitelist. Health allows unrelated future capabilities
// but does not interpret them. Auth secrets are not returned to a view layer.
func objectFields(raw []byte) (map[string]json.RawMessage, error) {
	dec := json.NewDecoder(bytes.NewReader(raw))
	first, err := dec.Token()
	if err != nil || first != json.Delim('{') {
		return nil, errCompanionResponse
	}
	out := make(map[string]json.RawMessage)
	for dec.More() {
		t, err := dec.Token()
		key, ok := t.(string)
		if err != nil || !ok {
			return nil, errCompanionResponse
		}
		if _, exists := out[key]; exists {
			return nil, errCompanionResponse
		}
		var value json.RawMessage
		if err := dec.Decode(&value); err != nil {
			return nil, errCompanionResponse
		}
		out[key] = value
	}
	last, err := dec.Token()
	if err != nil || last != json.Delim('}') {
		return nil, errCompanionResponse
	}
	if err = dec.Decode(new(any)); err != io.EOF {
		return nil, errCompanionResponse
	}
	return out, nil
}
func decodeField(m map[string]json.RawMessage, key string, dst any) bool {
	raw, ok := m[key]
	return ok && !bytes.Equal(bytes.TrimSpace(raw), []byte("null")) && json.Unmarshal(raw, dst) == nil
}
func validCompanionToken(s string) bool {
	b, err := base64.RawURLEncoding.DecodeString(s)
	return err == nil && len(b) == 32 && base64.RawURLEncoding.EncodeToString(b) == s
}

type companionSession struct {
	uid                          int64
	id, access, refresh          string
	accessExpiry, absoluteExpiry time.Time
}

func (companionSession) String() string   { return "companion session (redacted)" }
func (companionSession) GoString() string { return "companion session (redacted)" }
func parseCompanionSession(raw []byte, now time.Time) (companionSession, error) {
	m, err := objectFields(raw)
	if err != nil {
		return companionSession{}, err
	}
	var s companionSession
	if len(m) != 6 || !decodeField(m, "user_id", &s.uid) || s.uid <= 0 ||
		!decodeField(m, "session_id", &s.id) || !sessionIDPattern.MatchString(s.id) ||
		!decodeField(m, "access_token", &s.access) || !validCompanionToken(s.access) ||
		!decodeField(m, "refresh_token", &s.refresh) || !validCompanionToken(s.refresh) || s.access == s.refresh ||
		!decodeField(m, "access_expires_at", &s.accessExpiry) || !decodeField(m, "absolute_expires_at", &s.absoluteExpiry) ||
		!s.accessExpiry.After(now) || s.accessExpiry.After(s.absoluteExpiry) {
		return companionSession{}, errCompanionResponse
	}
	return s, nil
}

// Login must follow a separate explicit UI confirmation of the probed instance
// ID. Password bytes belong to the caller; the network body is wiped after
// the call. No password/session material is persisted anywhere in the program.
func (e *companionEndpoint) login(ctx context.Context, confirmedID, login string, password []byte) (*companionConnection, error) {
	if confirmedID == "" || confirmedID != e.serverID {
		return nil, errDifferentServer
	}
	if !loginPattern.MatchString(strings.TrimSpace(login)) || len(password) == 0 || len(password) > 512 || !utf8.Valid(password) {
		return nil, errCompanionLogin
	}
	if _, err := e.health(ctx); err != nil {
		return nil, err
	}
	// Only explicit login sends these credentials. Do not retry a lost reply
	// or follow a redirect. The String conversion is request-lifetime only.
	body, err := json.Marshal(map[string]string{"login": strings.TrimSpace(login), "password": string(password)})
	if err != nil {
		return nil, errCompanionResponse
	}
	defer clear(body)
	raw, err := e.request(ctx, http.MethodPost, "/api/v1/auth/account/login", "", body, http.StatusOK)
	if err != nil {
		return nil, err
	}
	defer clear(raw)
	s, err := parseCompanionSession(raw, time.Now())
	if err != nil {
		return nil, err
	}
	// Reconfirm the expected instance after the login response itself.
	if _, err = e.health(ctx); err != nil {
		return nil, err
	}
	return &companionConnection{endpoint: e, session: s}, nil
}

type companionConnection struct {
	mu       sync.Mutex
	endpoint *companionEndpoint
	session  companionSession
}

func (c *companionConnection) String() string   { return "companion connection (redacted)" }
func (c *companionConnection) GoString() string { return "companion connection (redacted)" }

// Poll uses only the capability, optional existing account refresh and
// read-only snapshot. Never calls focus start/finish/abort, feed or dashboard.
func (c *companionConnection) poll(ctx context.Context) (companionObservation, error) {
	c.mu.Lock()
	defer c.mu.Unlock()
	if c.session.id == "" || !time.Now().Before(c.session.absoluteExpiry) {
		c.session = companionSession{}
		return companionObservation{}, errCompanionLogin
	}
	if _, err := c.endpoint.health(ctx); err != nil {
		if errors.Is(err, errDifferentServer) || errors.Is(err, errCompanionUnsupported) {
			c.session = companionSession{}
			return companionObservation{}, errDifferentServer
		}
		return companionObservation{}, err
	}
	if time.Until(c.session.accessExpiry) <= time.Minute {
		old := c.session
		body, _ := json.Marshal(map[string]string{"refresh_token": old.refresh})
		raw, err := c.endpoint.request(ctx, http.MethodPost, "/api/v1/auth/account/refresh", "", body, http.StatusOK)
		clear(body)
		// A refresh may have rotated credentials even if its reply is lost.
		// Never retry the old refresh token or keep an uncertain session.
		c.session = companionSession{}
		if err != nil {
			return companionObservation{}, errCompanionLogin
		}
		next, err := parseCompanionSession(raw, time.Now())
		clear(raw)
		if err != nil || next.uid != old.uid || next.id != old.id || !next.absoluteExpiry.Equal(old.absoluteExpiry) ||
			next.access == old.access || next.refresh == old.refresh {
			return companionObservation{}, errCompanionLogin
		}
		c.session = next
	}
	start := time.Now()
	raw, err := c.endpoint.request(ctx, http.MethodGet, "/api/v1/companion/snapshot", c.session.access, nil, http.StatusOK)
	received := time.Now()
	if err != nil {
		if errors.Is(err, errCompanionLogin) || errors.Is(err, errCompanionUnsupported) || errors.Is(err, errDifferentServer) {
			c.session = companionSession{}
		}
		return companionObservation{}, err
	}
	return parseCompanionObservation(raw, start, received)
}

// Explicit sign-out clears the locally owned session regardless of whether a
// revocation can be verified. No refresh, no retry if expired/unreachable.
func (c *companionConnection) logout(ctx context.Context) error {
	c.mu.Lock()
	defer c.mu.Unlock()
	old := c.session
	c.session = companionSession{}
	if old.id == "" || !time.Now().Before(old.accessExpiry) {
		return errCompanionLogin
	}
	if _, err := c.endpoint.health(ctx); err != nil {
		return err
	}
	_, err := c.endpoint.request(ctx, http.MethodPost, "/api/v1/auth/account/logout", old.access, nil, http.StatusNoContent)
	return err
}
