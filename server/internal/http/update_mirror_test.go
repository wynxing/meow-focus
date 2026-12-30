package apphttp

import (
	"io"
	"net/http"
	"net/http/httptest"
	"os"
	"path/filepath"
	"strings"
	"testing"
)

func TestUpdateMirrorHTTPSAndRestrictedPaths(t *testing.T) {
	dir := t.TempDir()
	tag := "v1.1.3"
	name := "meow-focus-" + tag + "-android.apk"
	if err := os.Mkdir(filepath.Join(dir, tag), 0755); err != nil {
		t.Fatal(err)
	}
	for path, data := range map[string]string{
		"latest.json":                          "{\"tag_name\":\"v1.1.3\"}",
		tag + "/" + name:                       "official-package",
		tag + "/" + name + ".sha256.txt":       "checksum",
		"secret.env":                           "not public",
		tag + "/meow-focus-v1.1.2-android.apk": "wrong version",
	} {
		if err := os.WriteFile(filepath.Join(dir, path), []byte(data), 0644); err != nil {
			t.Fatal(err)
		}
	}
	if err := os.Symlink(filepath.Join(dir, "secret.env"), filepath.Join(dir, "v1.2.0")); err != nil {
		t.Fatal(err)
	}
	handler := WithUpdateMirror(http.HandlerFunc(func(w http.ResponseWriter, r *http.Request) { _, _ = io.WriteString(w, "api") }), dir)
	server := httptest.NewTLSServer(handler)
	defer server.Close()
	client := server.Client()
	cases := []struct {
		method, path, rangeHeader, body string
		status                          int
	}{
		{"GET", "/healthz", "", "api", 200},
		{"GET", "/updates/latest.json", "", "{\"tag_name\":\"v1.1.3\"}", 200},
		{"GET", "/updates/" + tag + "/" + name, "", "official-package", 200},
		{"GET", "/updates/" + tag + "/" + name, "bytes=0-7", "official", 206},
		{"HEAD", "/updates/" + tag + "/" + name, "", "", 200},
		{"GET", "/updates/" + tag + "/" + name + ".sha256.txt", "", "checksum", 200},
		{"POST", "/updates/latest.json", "", "method not allowed", 405},
		{"GET", "/updates/", "", "404", 404},
		{"GET", "/updates/secret.env", "", "404", 404},
		{"GET", "/updates/" + tag + "/meow-focus-v1.1.2-android.apk", "", "404", 404},
		{"GET", "/updates/" + tag + "/%2e%2e/secret.env", "", "404", 404},
		{"GET", "/updates/v1.2.0/meow-focus-v1.2.0-android.apk", "", "404", 404},
	}
	for _, c := range cases {
		req, err := http.NewRequest(c.method, server.URL+c.path, nil)
		if err != nil {
			t.Fatal(err)
		}
		if c.rangeHeader != "" {
			req.Header.Set("Range", c.rangeHeader)
		}
		res, err := client.Do(req)
		if err != nil {
			t.Fatal(err)
		}
		body, err := io.ReadAll(res.Body)
		res.Body.Close()
		if err != nil || res.StatusCode != c.status || !strings.Contains(string(body), c.body) {
			t.Fatalf("%s %s: %d %s %v", c.method, c.path, res.StatusCode, body, err)
		}
		if c.path == "/updates/latest.json" && c.method == "GET" && res.Header.Get("Cache-Control") != "no-store" {
			t.Fatal("cached latest")
		}
	}
	plain := httptest.NewRecorder()
	handler.ServeHTTP(plain, httptest.NewRequest("GET", "/updates/latest.json", nil))
	if plain.Code != 426 {
		t.Fatalf("plain update status %d", plain.Code)
	}
}
