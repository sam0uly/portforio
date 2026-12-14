package main

import (
	"crypto/sha256"
	"encoding/hex"
	"fmt"
	"io"
	"io/fs"
	"log/slog"
	"mime"
	"net/http"
	"os"
	"path"
	"path/filepath"
	"strings"
)

type cachedAsset struct {
	raw          []byte
	gz           []byte
	contentType  string
	etag         string
	cacheControl string
}

// StaticHandler serves a pre-loaded, pre-compressed static dist directory from memory.
type StaticHandler struct {
	assets map[string]*cachedAsset
	logger *slog.Logger
}

// NewStaticHandler walks distDir once at startup, pre-computing ETags and gzipped payloads.
func NewStaticHandler(distDir string, logger *slog.Logger) (*StaticHandler, error) {
	if logger == nil {
		logger = slog.New(slog.NewTextHandler(io.Discard, nil))
	}

	absDir, err := filepath.Abs(distDir)
	if err != nil {
		return nil, fmt.Errorf("resolve dist dir: %w", err)
	}

	info, err := os.Stat(absDir)
	if err != nil {
		return nil, fmt.Errorf("stat dist dir %q: %w", absDir, err)
	}
	if !info.IsDir() {
		return nil, fmt.Errorf("dist path %q is not a directory", absDir)
	}

	assets := make(map[string]*cachedAsset, 64)
	var totalBytes int64

	err = filepath.WalkDir(absDir, func(fsPath string, d fs.DirEntry, walkErr error) error {
		if walkErr != nil {
			return walkErr
		}
		if d.IsDir() {
			return nil
		}

		rel, err := filepath.Rel(absDir, fsPath)
		if err != nil {
			return fmt.Errorf("relative path for %q: %w", fsPath, err)
		}
		urlPath := "/" + filepath.ToSlash(rel)

		raw, err := os.ReadFile(fsPath)
		if err != nil {
			return fmt.Errorf("read asset %q: %w", fsPath, err)
		}

		ct := detectContentType(urlPath)
		var gz []byte
		if isCompressibleContentType(ct) && len(raw) >= 128 {
			compressed, gzErr := gzipBytes(raw)
			if gzErr != nil {
				return fmt.Errorf("gzip asset %q: %w", urlPath, gzErr)
			}
			if len(compressed) < len(raw) {
				gz = compressed
			}
		}

		sum := sha256.Sum256(raw)
		etag := `"` + hex.EncodeToString(sum[:8]) + `"`

		assets[urlPath] = &cachedAsset{
			raw:          raw,
			gz:           gz,
			contentType:  ct,
			etag:         etag,
			cacheControl: cacheControlForPath(urlPath),
		}
		totalBytes += int64(len(raw) + len(gz))
		return nil
	})
	if err != nil {
		return nil, fmt.Errorf("walk dist dir: %w", err)
	}

	if _, ok := assets["/index.html"]; !ok {
		return nil, fmt.Errorf("dist dir %q missing index.html", absDir)
	}

	logger.Info("loaded static assets into memory", "files", len(assets), "bytes", totalBytes)
	return &StaticHandler{
		assets: assets,
		logger: logger,
	}, nil
}

// ServeHTTP serves static assets, prerendered routes, SPA fallback for /og-images, and 404.html.
func (h *StaticHandler) ServeHTTP(w http.ResponseWriter, r *http.Request) {
	if r.Method != http.MethodGet && r.Method != http.MethodHead {
		w.Header().Set("Allow", "GET, HEAD")
		http.Error(w, "method not allowed", http.StatusMethodNotAllowed)
		return
	}

	asset, status := h.resolve(r.URL.Path)

	w.Header().Set("X-Content-Type-Options", "nosniff")
	w.Header().Set("Referrer-Policy", "strict-origin-when-cross-origin")
	w.Header().Set("Content-Type", asset.contentType)
	w.Header().Set("ETag", asset.etag)

	if status == http.StatusOK {
		w.Header().Set("Cache-Control", asset.cacheControl)
		if matchETag(r.Header.Get("If-None-Match"), asset.etag) {
			w.WriteHeader(http.StatusNotModified)
			return
		}
	} else {
		w.Header().Set("Cache-Control", "no-store")
	}

	body := asset.raw
	if len(asset.gz) > 0 && acceptsGzip(r.Header.Get("Accept-Encoding")) {
		w.Header().Set("Content-Encoding", "gzip")
		w.Header().Set("Vary", "Accept-Encoding")
		body = asset.gz
	} else if len(asset.gz) > 0 {
		w.Header().Set("Vary", "Accept-Encoding")
	}

	w.WriteHeader(status)
	if r.Method != http.MethodHead {
		_, _ = w.Write(body)
	}
}

func (h *StaticHandler) resolve(reqPath string) (*cachedAsset, int) {
	cleanPath := path.Clean("/" + reqPath)

	if asset, ok := h.assets[cleanPath]; ok {
		return asset, http.StatusOK
	}
	if cleanPath == "/" {
		return h.assets["/index.html"], http.StatusOK
	}
	if asset, ok := h.assets[cleanPath+"/index.html"]; ok {
		return asset, http.StatusOK
	}
	if cleanPath == "/og-images" {
		return h.assets["/index.html"], http.StatusOK
	}
	if notFound, ok := h.assets["/404.html"]; ok {
		return notFound, http.StatusNotFound
	}
	return h.assets["/index.html"], http.StatusNotFound
}

func detectContentType(urlPath string) string {
	ext := strings.ToLower(path.Ext(urlPath))
	switch ext {
	case ".html":
		return "text/html; charset=utf-8"
	case ".js", ".mjs":
		return "application/javascript; charset=utf-8"
	case ".css":
		return "text/css; charset=utf-8"
	case ".json":
		return "application/json; charset=utf-8"
	case ".svg":
		return "image/svg+xml"
	case ".woff2":
		return "font/woff2"
	case ".txt":
		return "text/plain; charset=utf-8"
	case ".xml":
		return "application/xml; charset=utf-8"
	case ".ico":
		return "image/x-icon"
	case ".png":
		return "image/png"
	case ".jpg", ".jpeg":
		return "image/jpeg"
	}
	if ct := mime.TypeByExtension(ext); ct != "" {
		return ct
	}
	return "application/octet-stream"
}

func isCompressibleContentType(ct string) bool {
	return strings.HasPrefix(ct, "text/") ||
		strings.Contains(ct, "javascript") ||
		strings.Contains(ct, "json") ||
		strings.Contains(ct, "xml") ||
		strings.Contains(ct, "svg")
}

func cacheControlForPath(urlPath string) string {
	switch {
	case strings.HasPrefix(urlPath, "/assets/"), strings.HasPrefix(urlPath, "/fonts/"):
		return "public, max-age=31536000, immutable"
	case strings.HasPrefix(urlPath, "/images/"), strings.HasPrefix(urlPath, "/og/"), urlPath == "/favicon.ico":
		return "public, max-age=86400"
	case urlPath == "/robots.txt", urlPath == "/sitemap.xml", urlPath == "/llms.txt", urlPath == "/llms-full.txt":
		return "public, max-age=3600"
	default:
		return "public, max-age=60, must-revalidate"
	}
}

func matchETag(ifNoneMatch, etag string) bool {
	if ifNoneMatch == "" {
		return false
	}
	for part := range strings.SplitSeq(ifNoneMatch, ",") {
		candidate := strings.TrimSpace(part)
		if candidate == "*" || candidate == etag || strings.TrimPrefix(candidate, "W/") == etag {
			return true
		}
	}
	return false
}
