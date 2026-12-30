package apphttp

import (
	"net/http"
	"os"
	"path/filepath"
	"regexp"
	"strings"
	"time"
)

const updatePrefix = "/updates/"
const maxUpdateAPKSize = 200 * 1024 * 1024

var updateAssetPath = regexp.MustCompile(`^(v(?:0|[1-9][0-9]*)\.(?:0|[1-9][0-9]*)\.(?:0|[1-9][0-9]*))/(meow-focus-v[0-9]+\.[0-9]+\.[0-9]+-android\.apk(?:\.sha256\.txt)?)$`)

// WithUpdateMirror serves only project release artifacts, not a general
// directory server. The operator owns the mirror directory and publishes
// complete, immutable release directories before replacing latest.json.
func WithUpdateMirror(next http.Handler, dir string) http.Handler {
	if dir == "" {
		return next
	}
	downloads := make(chan struct{}, 2)
	return http.HandlerFunc(func(w http.ResponseWriter, r *http.Request) {
		if !strings.HasPrefix(r.URL.Path, updatePrefix) {
			next.ServeHTTP(w, r)
			return
		}
		w.Header().Set("X-Content-Type-Options", "nosniff")
		w.Header().Set("Cache-Control", "no-store")
		if r.TLS == nil {
			http.Error(w, "HTTPS required", http.StatusUpgradeRequired)
			return
		}
		if r.Method != http.MethodGet && r.Method != http.MethodHead {
			w.Header().Set("Allow", "GET, HEAD")
			http.Error(w, "method not allowed", http.StatusMethodNotAllowed)
			return
		}
		rel := strings.TrimPrefix(r.URL.Path, updatePrefix)
		maxSize := int64(8192)
		contentType := "application/json"
		isAPK := false
		if rel != "latest.json" {
			m := updateAssetPath.FindStringSubmatch(rel)
			if m == nil {
				http.NotFound(w, r)
				return
			}
			name := "meow-focus-" + m[1] + "-android.apk"
			if m[2] == name {
				maxSize = maxUpdateAPKSize
				contentType = "application/vnd.android.package-archive"
				isAPK = true
			} else if m[2] == name+".sha256.txt" {
				maxSize = 1024
				contentType = "text/plain; charset=utf-8"
			} else {
				http.NotFound(w, r)
				return
			}
			// Do not serve a symlinked version directory.
			info, err := os.Lstat(filepath.Join(dir, m[1]))
			if err != nil || !info.IsDir() {
				http.NotFound(w, r)
				return
			}
		}
		path := filepath.Join(dir, filepath.FromSlash(rel))
		info, err := os.Lstat(path)
		if err != nil || !info.Mode().IsRegular() || info.Size() <= 0 || info.Size() > maxSize {
			http.NotFound(w, r)
			return
		}
		file, err := os.Open(path)
		if err != nil {
			http.NotFound(w, r)
			return
		}
		defer file.Close()
		// Stat the opened file: latest.json may have been atomically replaced
		// after Lstat. For immutable APKs the opened file is always the same.
		info, err = file.Stat()
		if err != nil || !info.Mode().IsRegular() || info.Size() <= 0 || info.Size() > maxSize {
			http.NotFound(w, r)
			return
		}
		if isAPK && r.Method == http.MethodGet {
			select {
			case downloads <- struct{}{}:
				defer func() { <-downloads }()
			default:
				w.Header().Set("Retry-After", "30")
				http.Error(w, "downloads busy", http.StatusServiceUnavailable)
				return
			}
			if strings.Contains(r.Header.Get("Range"), ",") {
				http.Error(w, "multiple ranges unsupported", http.StatusRequestedRangeNotSatisfiable)
				return
			}
			// Do not hold an APK download slot indefinitely on a stalled client.
			_ = http.NewResponseController(w).SetWriteDeadline(time.Now().Add(20 * time.Minute))
		}
		if rel != "latest.json" {
			w.Header().Set("Cache-Control", "public, max-age=86400, immutable")
		}
		w.Header().Set("Content-Type", contentType)
		http.ServeContent(w, r, info.Name(), info.ModTime(), file)
	})
}
