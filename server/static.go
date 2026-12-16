package main

import (
	"crypto/sha256"
	"fmt"
	"io"
	"io/fs"
	"mime"
	"net/http"
	"os"
	"path"
	"path/filepath"
	"regexp"
	"strconv"
	"strings"

	"charm.land/log/v2"
	"github.com/andybalholm/brotli"
)

type cachedAsset struct {
	raw          []byte
	br           []byte
	gz           []byte
	contentType  string
	etagRaw      string
	etagBr       string
	etagGz       string
	cacheControl string
}

func (a *cachedAsset) selectRepresentation(enc encodingKind) ([]byte, string, string) {
	switch enc {
	case encBrotli:
		return a.br, a.etagBr, encBrotli.contentEncoding()
	case encGzip:
		return a.gz, a.etagGz, encGzip.contentEncoding()
	default:
		return a.raw, a.etagRaw, ""
	}
}

// StaticHandler serves a pre-loaded, pre-compressed static dist directory from memory.
type StaticHandler struct {
	assets          map[string]*cachedAsset
	preloadLinks    []string
	homeHeroPreload string
	logger          *log.Logger
}

var (
	reHashedStylesheet = regexp.MustCompile(`/assets/[^"'\s]+\.css`)
	reHashedScript     = regexp.MustCompile(`/assets/[^"'\s]+\.js`)
)

// NewStaticHandler walks distDir once at startup, loading pre-compressed .br/.gz sidecars
// (or compressing compressible assets on boot when sidecars are absent) and extracting preload links.
func NewStaticHandler(distDir string, logger *log.Logger) (*StaticHandler, error) {
	if logger == nil {
		logger = log.New(io.Discard)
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
	var brCount, gzCount int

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
		if strings.HasSuffix(urlPath, ".br") || strings.HasSuffix(urlPath, ".gz") {
			return nil
		}

		raw, err := os.ReadFile(fsPath)
		if err != nil {
			return fmt.Errorf("read asset %q: %w", fsPath, err)
		}

		ct := detectContentType(urlPath)
		var br, gz []byte
		if isCompressibleContentType(ct) && len(raw) >= 128 {
			if sidecarBr, readErr := os.ReadFile(fsPath + ".br"); readErr == nil && len(sidecarBr) > 0 && len(sidecarBr) < len(raw) {
				br = sidecarBr
			} else if compressed, brErr := brotliBytes(raw, brotli.BestCompression); brErr == nil && len(compressed) < len(raw) {
				br = compressed
			}
			if len(br) > 0 {
				brCount++
			}

			if sidecarGz, readErr := os.ReadFile(fsPath + ".gz"); readErr == nil && len(sidecarGz) > 0 && len(sidecarGz) < len(raw) {
				gz = sidecarGz
			} else if compressed, gzErr := gzipBytes(raw); gzErr != nil {
				return fmt.Errorf("gzip asset %q: %w", urlPath, gzErr)
			} else if len(compressed) < len(raw) {
				gz = compressed
			}
			if len(gz) > 0 {
				gzCount++
			}
		}

		sum := sha256.Sum256(raw)
		assets[urlPath] = &cachedAsset{
			raw:          raw,
			br:           br,
			gz:           gz,
			contentType:  ct,
			etagRaw:      encodingETag(sum, encIdentity),
			etagBr:       encodingETag(sum, encBrotli),
			etagGz:       encodingETag(sum, encGzip),
			cacheControl: cacheControlForPath(urlPath),
		}
		totalBytes += int64(len(raw) + len(br) + len(gz))
		return nil
	})
	if err != nil {
		return nil, fmt.Errorf("walk dist dir: %w", err)
	}

	indexAsset, ok := assets["/index.html"]
	if !ok {
		return nil, fmt.Errorf("dist dir %q missing index.html", absDir)
	}

	preloadLinks := extractPreloadLinks(string(indexAsset.raw), assets)
	var homeHeroPreload string
	if _, ok := assets["/images/sam0-avatar.png"]; ok {
		homeHeroPreload = "</images/sam0-avatar.png>; rel=preload; as=image; crossorigin; fetchpriority=high"
	}

	logger.Info(
		"loaded static assets into memory",
		"files", len(assets),
		"brotli", brCount,
		"gzip", gzCount,
		"bytes", totalBytes,
	)
	return &StaticHandler{
		assets:          assets,
		preloadLinks:    preloadLinks,
		homeHeroPreload: homeHeroPreload,
		logger:          logger,
	}, nil
}

func extractPreloadLinks(indexHTML string, assets map[string]*cachedAsset) []string {
	links := make([]string, 0, 6)
	seen := make(map[string]struct{}, 6)
	addLink := func(url, descriptor string) {
		if _, exists := seen[url]; exists {
			return
		}
		seen[url] = struct{}{}
		links = append(links, "<"+url+">; "+descriptor)
	}

	for _, cssURL := range reHashedStylesheet.FindAllString(indexHTML, 4) {
		addLink(cssURL, "rel=preload; as=style")
	}
	for _, jsURL := range reHashedScript.FindAllString(indexHTML, 4) {
		addLink(jsURL, "rel=modulepreload")
	}
	for _, fontURL := range []string{
		"/fonts/bricolage-grotesque-latin-wght-normal.woff2",
		"/fonts/geist-latin-wght-normal.woff2",
		"/fonts/geist-mono-latin-wght-normal.woff2",
	} {
		if _, ok := assets[fontURL]; ok {
			addLink(fontURL, "rel=preload; as=font; type=font/woff2; crossorigin")
		}
	}
	return links
}

// ServeHTTP serves static assets with Brotli/Gzip negotiation, early hints on HTTP/2+, and 404.html fallback.
func (h *StaticHandler) ServeHTTP(w http.ResponseWriter, r *http.Request) {
	if r.Method != http.MethodGet && r.Method != http.MethodHead {
		w.Header().Set("Allow", "GET, HEAD")
		http.Error(w, "method not allowed", http.StatusMethodNotAllowed)
		return
	}

	asset, status := h.resolve(r.URL.Path)

	enc := negotiateEncoding(r.Header.Get("Accept-Encoding"), len(asset.br) > 0, len(asset.gz) > 0)
	body, etag, contentEncoding := asset.selectRepresentation(enc)

	w.Header().Set("X-Content-Type-Options", "nosniff")
	w.Header().Set("Referrer-Policy", "strict-origin-when-cross-origin")
	w.Header().Set("Content-Type", asset.contentType)
	w.Header().Set("ETag", etag)
	if len(asset.br) > 0 || len(asset.gz) > 0 {
		w.Header().Add("Vary", "Accept-Encoding")
	}

	if status == http.StatusOK {
		w.Header().Set("Cache-Control", asset.cacheControl)
		if contentEncoding != "" {
			w.Header().Set("Content-Encoding", contentEncoding)
		}
		if matchETag(r.Header.Get("If-None-Match"), etag) {
			w.WriteHeader(http.StatusNotModified)
			return
		}
		if r.Method == http.MethodGet && strings.HasPrefix(asset.contentType, "text/html") && len(h.preloadLinks) > 0 {
			for _, link := range h.preloadLinks {
				w.Header().Add("Link", link)
			}
			if h.homeHeroPreload != "" && path.Clean("/"+r.URL.Path) == "/" {
				w.Header().Add("Link", h.homeHeroPreload)
			}
			if r.ProtoAtLeast(2, 0) {
				w.WriteHeader(http.StatusEarlyHints)
			}
		}
	} else {
		w.Header().Set("Cache-Control", "no-store")
		if contentEncoding != "" {
			w.Header().Set("Content-Encoding", contentEncoding)
		}
	}

	w.Header().Set("Content-Length", strconv.Itoa(len(body)))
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
	case ".wasm":
		return "application/wasm"
	case ".webp":
		return "image/webp"
	case ".avif":
		return "image/avif"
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
		strings.Contains(ct, "svg") ||
		ct == "application/wasm"
}

func cacheControlForPath(urlPath string) string {
	switch {
	case strings.HasPrefix(urlPath, "/assets/"), strings.HasPrefix(urlPath, "/fonts/"):
		return "public, max-age=31536000, immutable"
	case strings.HasPrefix(urlPath, "/blog-data/"), strings.HasPrefix(urlPath, "/component-data/"), strings.HasPrefix(urlPath, "/twig-data/"):
		return "public, max-age=300, stale-while-revalidate=3600"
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
