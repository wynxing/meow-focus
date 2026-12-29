// Package companionfixture implements the explicitly isolated loopback test
// transport shared only by the launcher and fixture-tagged desktop build.
package companionfixture

import (
	"bufio"
	"bytes"
	"context"
	"crypto/tls"
	"crypto/x509"
	"encoding/base64"
	"encoding/json"
	"encoding/pem"
	"errors"
	"io"
	"net"
	"net/http"
	"net/url"
	"strconv"
	"time"
)

const (
	ServerID = "meowfocus-isolated-fixture"
	LoginA   = "companion-fixture-a"
	Password = "fixture-only companion test password 1!"
	MaxLine  = 4096
)

var ErrInvalid = errors.New("隔离验收握手无效")

type Offer struct {
	URL      string `json:"url"`
	Cert     string `json:"cert"`
	ServerID string `json:"server_id"`
}
type Ready struct {
	Offer
	PhoneA string `json:"phone_a"`
	PhoneB string `json:"phone_b"`
}

func validToken(s string) bool {
	v, e := base64.RawURLEncoding.DecodeString(s)
	return e == nil && len(v) == 32 && base64.RawURLEncoding.EncodeToString(v) == s
}
func ReadLine(r *bufio.Reader) ([]byte, error) {
	line, err := r.ReadSlice('\n')
	if err != nil || len(line) > MaxLine {
		return nil, ErrInvalid
	}
	return bytes.Clone(line), nil
}
func decodeStrict(line []byte, dst any, keys ...string) error {
	if len(line) == 0 || len(line) > MaxLine {
		return ErrInvalid
	}
	check := json.NewDecoder(bytes.NewReader(line))
	first, e := check.Token()
	if e != nil || first != json.Delim('{') {
		return ErrInvalid
	}
	seen := map[string]bool{}
	allowed := map[string]bool{}
	for _, k := range keys {
		allowed[k] = true
	}
	for check.More() {
		t, e := check.Token()
		k, ok := t.(string)
		if e != nil || !ok || seen[k] || !allowed[k] {
			return ErrInvalid
		}
		seen[k] = true
		var v string
		if check.Decode(&v) != nil || v == "" {
			return ErrInvalid
		}
	}
	last, e := check.Token()
	if e != nil || last != json.Delim('}') || len(seen) != len(keys) {
		return ErrInvalid
	}
	if check.Decode(new(any)) != io.EOF {
		return ErrInvalid
	}
	if json.Unmarshal(line, dst) != nil {
		return ErrInvalid
	}
	return nil
}
func ParseOffer(line []byte) (Offer, error) {
	var v Offer
	if err := decodeStrict(line, &v, "url", "cert", "server_id"); err != nil {
		return Offer{}, err
	}
	if _, err := v.transport(); err != nil {
		return Offer{}, err
	}
	return v, nil
}
func ParseReady(line []byte) (Ready, error) {
	var v Ready
	if e := decodeStrict(line, &v, "url", "cert", "server_id", "phone_a", "phone_b"); e != nil {
		return Ready{}, e
	}
	if !validToken(v.PhoneA) || !validToken(v.PhoneB) || v.PhoneA == v.PhoneB {
		return Ready{}, ErrInvalid
	}
	if _, e := v.Offer.transport(); e != nil {
		return Ready{}, e
	}
	return v, nil
}

// Only an exact numeric loopback origin and one fresh self-signed fixture CA
// from our child process are permitted. No proxy or system roots. Even if a
// caller uses the transport directly, it cannot dial a different endpoint.
func (o Offer) transport() (*http.Transport, error) {
	u, e := url.Parse(o.URL)
	if e != nil || o.ServerID != ServerID || u.Scheme != "https" || u.Hostname() != "127.0.0.1" || u.User != nil ||
		u.Path != "" || u.RawPath != "" || u.RawQuery != "" || u.ForceQuery || u.Fragment != "" || u.Opaque != "" || o.URL != "https://"+u.Host {
		return nil, ErrInvalid
	}
	port, e := strconv.Atoi(u.Port())
	if e != nil || port < 1024 || port > 65535 || u.Host != net.JoinHostPort("127.0.0.1", strconv.Itoa(port)) {
		return nil, ErrInvalid
	}
	block, rest := pem.Decode([]byte(o.Cert))
	if block == nil || block.Type != "CERTIFICATE" || len(bytes.TrimSpace(rest)) != 0 {
		return nil, ErrInvalid
	}
	ca, e := x509.ParseCertificate(block.Bytes)
	now := time.Now()
	if e != nil || !ca.IsCA || !ca.BasicConstraintsValid || ca.KeyUsage&x509.KeyUsageCertSign == 0 ||
		ca.CheckSignatureFrom(ca) != nil || now.Before(ca.NotBefore) || !now.Before(ca.NotAfter) ||
		ca.NotAfter.Sub(ca.NotBefore) > 62*time.Minute || ca.Subject.CommonName != "MeowFocus ephemeral fixture CA" {
		return nil, ErrInvalid
	}
	roots := x509.NewCertPool()
	roots.AddCert(ca)
	addr := u.Host
	dialer := &net.Dialer{Timeout: 4 * time.Second}
	return &http.Transport{
		Proxy: nil,
		DialContext: func(ctx context.Context, network, address string) (net.Conn, error) {
			if (network != "tcp" && network != "tcp4") || address != addr {
				return nil, ErrInvalid
			}
			return dialer.DialContext(ctx, "tcp4", addr)
		},
		TLSClientConfig:     &tls.Config{MinVersion: tls.VersionTLS12, RootCAs: roots, ServerName: "127.0.0.1"},
		TLSHandshakeTimeout: 4 * time.Second, ResponseHeaderTimeout: 5 * time.Second, MaxIdleConnsPerHost: 1, MaxConnsPerHost: 2,
	}, nil
}

type exactOriginTransport struct {
	inner  *http.Transport
	origin string
}

func (t exactOriginTransport) RoundTrip(r *http.Request) (*http.Response, error) {
	if r.URL == nil || r.URL.Scheme != "https" || "https://"+r.URL.Host != t.origin || r.URL.User != nil || r.Host != "" && r.Host != r.URL.Host {
		return nil, ErrInvalid
	}
	return t.inner.RoundTrip(r)
}
func (o Offer) Client() (*http.Client, error) {
	t, e := o.transport()
	if e != nil {
		return nil, e
	}
	return &http.Client{Transport: exactOriginTransport{inner: t, origin: o.URL}, Timeout: 8 * time.Second,
		CheckRedirect: func(*http.Request, []*http.Request) error { return http.ErrUseLastResponse }}, nil
}
