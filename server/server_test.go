package main

import (
	"compress/gzip"
	"context"
	"encoding/json/v2"
	"io"
	"net/http"
	"net/http/httptest"
	"os"
	"path/filepath"
	"strconv"
	"strings"
	"sync"
	"sync/atomic"
	"testing"
	"time"

	"github.com/andybalholm/brotli"
)

func TestStaticHandler(t *testing.T) {
	dir := t.TempDir()
	htmlDoc := `<!doctype html><html><head><link rel="stylesheet" href="/assets/app-123.css"><script type="module" src="/assets/app-123.js"></script></head><body>home` + strings.Repeat(" ", 128) + `</body></html>`
	precompressedBody := strings.Repeat("precompressed-brotli-payload-", 12)
	precompressedBr, err := brotliBytes([]byte(precompressedBody), brotli.BestCompression)
	if err != nil {
		t.Fatalf("brotliBytes: %v", err)
	}

	files := map[string]string{
		"index.html":            htmlDoc,
		"404.html":              "<!doctype html><html><body>not found</body></html>",
		"blog/index.html":       "<!doctype html><html><body>blog</body></html>",
		"assets/app-123.js":     "console.log('hello');" + strings.Repeat("a", 200),
		"assets/app-123.css":    "body{color:#fff}" + strings.Repeat(" ", 128),
		"fonts/geist.woff2":     "wOF2binaryfontdata",
		"robots.txt":            "User-agent: *\nAllow: /\n",
		"images/avatar.png":     "pngbytes",
		"images/sam0-avatar.png": "avatarbytes",
		"blog-data/post.json":   `{"ok":true}`,
		"assets/sidecar.js":     precompressedBody,
	}
	for rel, content := range files {
		full := filepath.Join(dir, filepath.FromSlash(rel))
		if err := os.MkdirAll(filepath.Dir(full), 0o755); err != nil {
			t.Fatalf("mkdir %s: %v", rel, err)
		}
		if err := os.WriteFile(full, []byte(content), 0o644); err != nil {
			t.Fatalf("write %s: %v", rel, err)
		}
	}
	if err := os.WriteFile(filepath.Join(dir, "assets", "sidecar.js.br"), precompressedBr, 0o644); err != nil {
		t.Fatalf("write sidecar.br: %v", err)
	}

	h, err := NewStaticHandler(dir, nil)
	if err != nil {
		t.Fatalf("NewStaticHandler: %v", err)
	}

	tests := []struct {
		name             string
		method           string
		path             string
		acceptGzip       bool
		wantStatus       int
		wantBodyContains string
		wantCacheControl string
		wantContentType  string
	}{
		{
			name:             "root serves index.html with gzip",
			method:           http.MethodGet,
			path:             "/",
			acceptGzip:       true,
			wantStatus:       http.StatusOK,
			wantBodyContains: "home",
			wantCacheControl: "public, max-age=60, must-revalidate",
			wantContentType:  "text/html; charset=utf-8",
		},
		{
			name:             "prerendered route without trailing slash",
			method:           http.MethodGet,
			path:             "/blog",
			wantStatus:       http.StatusOK,
			wantBodyContains: "blog",
			wantCacheControl: "public, max-age=60, must-revalidate",
		},
		{
			name:             "prerendered route with trailing slash",
			method:           http.MethodGet,
			path:             "/blog/",
			wantStatus:       http.StatusOK,
			wantBodyContains: "blog",
		},
		{
			name:             "og-images SPA fallback",
			method:           http.MethodGet,
			path:             "/og-images",
			wantStatus:       http.StatusOK,
			wantBodyContains: "home",
		},
		{
			name:             "hashed asset immutable cache",
			method:           http.MethodGet,
			path:             "/assets/app-123.js",
			acceptGzip:       true,
			wantStatus:       http.StatusOK,
			wantBodyContains: "console.log",
			wantCacheControl: "public, max-age=31536000, immutable",
			wantContentType:  "application/javascript; charset=utf-8",
		},
		{
			name:             "font immutable cache",
			method:           http.MethodGet,
			path:             "/fonts/geist.woff2",
			wantStatus:       http.StatusOK,
			wantBodyContains: "wOF2",
			wantCacheControl: "public, max-age=31536000, immutable",
			wantContentType:  "font/woff2",
		},
		{
			name:             "unknown route returns 404 page",
			method:           http.MethodGet,
			path:             "/missing-route",
			wantStatus:       http.StatusNotFound,
			wantBodyContains: "not found",
			wantCacheControl: "no-store",
		},
		{
			name:       "POST rejected",
			method:     http.MethodPost,
			path:       "/",
			wantStatus: http.StatusMethodNotAllowed,
		},
	}

	for _, tc := range tests {
		t.Run(tc.name, func(t *testing.T) {
			req := httptest.NewRequest(tc.method, tc.path, nil)
			if tc.acceptGzip {
				req.Header.Set("Accept-Encoding", "gzip")
			}
			rec := httptest.NewRecorder()
			h.ServeHTTP(rec, req)

			res := rec.Result()
			defer func() { _ = res.Body.Close() }()

			if res.StatusCode != tc.wantStatus {
				t.Fatalf("status = %d, want %d", res.StatusCode, tc.wantStatus)
			}
			if tc.wantCacheControl != "" && res.Header.Get("Cache-Control") != tc.wantCacheControl {
				t.Fatalf("Cache-Control = %q, want %q", res.Header.Get("Cache-Control"), tc.wantCacheControl)
			}
			if tc.wantContentType != "" && res.Header.Get("Content-Type") != tc.wantContentType {
				t.Fatalf("Content-Type = %q, want %q", res.Header.Get("Content-Type"), tc.wantContentType)
			}

			var rawBody []byte
			if res.Header.Get("Content-Encoding") == "gzip" {
				zr, gzErr := gzip.NewReader(res.Body)
				if gzErr != nil {
					t.Fatalf("gzip.NewReader: %v", gzErr)
				}
				rawBody, err = io.ReadAll(zr)
				_ = zr.Close()
				if err != nil {
					t.Fatalf("read gzipped body: %v", err)
				}
			} else {
				rawBody, err = io.ReadAll(res.Body)
				if err != nil {
					t.Fatalf("read body: %v", err)
				}
			}

			if tc.wantBodyContains != "" && !strings.Contains(string(rawBody), tc.wantBodyContains) {
				t.Fatalf("body %q does not contain %q", string(rawBody), tc.wantBodyContains)
			}
		})
	}

	t.Run("etag returns 304 not modified", func(t *testing.T) {
		firstReq := httptest.NewRequest(http.MethodGet, "/assets/app-123.js", nil)
		firstRec := httptest.NewRecorder()
		h.ServeHTTP(firstRec, firstReq)
		etag := firstRec.Header().Get("ETag")
		if etag == "" {
			t.Fatal("expected non-empty ETag")
		}

		secondReq := httptest.NewRequest(http.MethodGet, "/assets/app-123.js", nil)
		secondReq.Header.Set("If-None-Match", etag)
		secondRec := httptest.NewRecorder()
		h.ServeHTTP(secondRec, secondReq)
		if secondRec.Code != http.StatusNotModified {
			t.Fatalf("status = %d, want 304", secondRec.Code)
		}
	})

	t.Run("prefers brotli over gzip and sets distinct ETag, Link preloads, and Content-Length", func(t *testing.T) {
		brReq := httptest.NewRequest(http.MethodGet, "/", nil)
		brReq.Header.Set("Accept-Encoding", "gzip, deflate, br")
		brRec := httptest.NewRecorder()
		h.ServeHTTP(brRec, brReq)
		if brRec.Code != http.StatusOK {
			t.Fatalf("status = %d, want 200", brRec.Code)
		}
		if got := brRec.Header().Get("Content-Encoding"); got != "br" {
			t.Fatalf("Content-Encoding = %q, want br", got)
		}
		if got := brRec.Header().Get("Vary"); !strings.Contains(got, "Accept-Encoding") {
			t.Fatalf("Vary = %q, want Accept-Encoding", got)
		}
		if got := brRec.Header().Get("Content-Length"); got != strconv.Itoa(brRec.Body.Len()) {
			t.Fatalf("Content-Length = %q, want %d", got, brRec.Body.Len())
		}
		links := strings.Join(brRec.Header().Values("Link"), "\n")
		if !strings.Contains(links, "</assets/app-123.css>; rel=preload; as=style") ||
			!strings.Contains(links, "</assets/app-123.js>; rel=modulepreload") ||
			!strings.Contains(links, "</images/sam0-avatar.png>; rel=preload; as=image; crossorigin; fetchpriority=high") {
			t.Fatalf("missing expected Link preload headers:\n%s", links)
		}

		decoded, brErr := io.ReadAll(brotli.NewReader(brRec.Body))
		if brErr != nil {
			t.Fatalf("brotli decode: %v", brErr)
		}
		if !strings.Contains(string(decoded), "home") {
			t.Fatalf("decoded body %q missing home", string(decoded))
		}

		rawReq := httptest.NewRequest(http.MethodGet, "/", nil)
		rawRec := httptest.NewRecorder()
		h.ServeHTTP(rawRec, rawReq)
		if brRec.Header().Get("ETag") == rawRec.Header().Get("ETag") {
			t.Fatalf("expected distinct ETags for br (%q) and raw (%q)", brRec.Header().Get("ETag"), rawRec.Header().Get("ETag"))
		}

		condReq := httptest.NewRequest(http.MethodGet, "/", nil)
		condReq.Header.Set("Accept-Encoding", "br")
		condReq.Header.Set("If-None-Match", brRec.Header().Get("ETag"))
		condRec := httptest.NewRecorder()
		h.ServeHTTP(condRec, condReq)
		if condRec.Code != http.StatusNotModified {
			t.Fatalf("conditional br status = %d, want 304", condRec.Code)
		}
	})

	t.Run("respects RFC 9110 q=0 negotiation", func(t *testing.T) {
		gzOnlyReq := httptest.NewRequest(http.MethodGet, "/assets/app-123.js", nil)
		gzOnlyReq.Header.Set("Accept-Encoding", "br;q=0, gzip;q=0.9")
		gzOnlyRec := httptest.NewRecorder()
		h.ServeHTTP(gzOnlyRec, gzOnlyReq)
		if got := gzOnlyRec.Header().Get("Content-Encoding"); got != "gzip" {
			t.Fatalf("Content-Encoding = %q, want gzip", got)
		}

		noneReq := httptest.NewRequest(http.MethodGet, "/assets/app-123.js", nil)
		noneReq.Header.Set("Accept-Encoding", "br;q=0, gzip;q=0")
		noneRec := httptest.NewRecorder()
		h.ServeHTTP(noneRec, noneReq)
		if got := noneRec.Header().Get("Content-Encoding"); got != "" {
			t.Fatalf("Content-Encoding = %q, want empty", got)
		}
	})

	t.Run("loads precompressed .br sidecar and hides raw .br URL", func(t *testing.T) {
		req := httptest.NewRequest(http.MethodGet, "/assets/sidecar.js", nil)
		req.Header.Set("Accept-Encoding", "br, gzip")
		rec := httptest.NewRecorder()
		h.ServeHTTP(rec, req)
		if rec.Code != http.StatusOK || rec.Header().Get("Content-Encoding") != "br" {
			t.Fatalf("sidecar status=%d enc=%q", rec.Code, rec.Header().Get("Content-Encoding"))
		}
		decoded, brErr := io.ReadAll(brotli.NewReader(rec.Body))
		if brErr != nil || string(decoded) != precompressedBody {
			t.Fatalf("sidecar decode mismatch err=%v", brErr)
		}

		directBrReq := httptest.NewRequest(http.MethodGet, "/assets/sidecar.js.br", nil)
		directBrRec := httptest.NewRecorder()
		h.ServeHTTP(directBrRec, directBrReq)
		if directBrRec.Code != http.StatusNotFound {
			t.Fatalf("direct .br URL status = %d, want 404", directBrRec.Code)
		}
	})
}

func TestGitHubStatsService(t *testing.T) {
	var (
		overviewCalls    atomic.Int32
		failMode         atomic.Bool
		transient502Once atomic.Bool
		commitsCount     atomic.Int32
	)
	commitsCount.Store(42)

	srv := httptest.NewServer(http.HandlerFunc(func(w http.ResponseWriter, r *http.Request) {
		if failMode.Load() {
			http.Error(w, "upstream outage", http.StatusBadGateway)
			return
		}
		if transient502Once.Swap(false) {
			http.Error(w, "transient bad gateway", http.StatusBadGateway)
			return
		}

		var req graphQLRequest
		bodyBytes, err := io.ReadAll(r.Body)
		if err != nil {
			http.Error(w, err.Error(), http.StatusBadRequest)
			return
		}
		if err := json.Unmarshal(bodyBytes, &req); err != nil {
			http.Error(w, err.Error(), http.StatusBadRequest)
			return
		}

		w.Header().Set("Content-Type", "application/json")
		switch {
		case strings.Contains(req.Query, "contributionsCollection"):
			overviewCalls.Add(1)
			c := commitsCount.Load()
			_, _ = w.Write([]byte(`{
				"data": {
					"user": {
						"organizations": { "nodes": [ { "login": "charmbracelet" } ] },
						"contributionsCollection": {
							"totalCommitContributions": ` + strconv.Itoa(int(c)) + `,
							"restrictedContributionsCount": 8,
							"contributionCalendar": {
								"totalContributions": 50,
								"weeks": [
									{ "contributionDays": [ { "date": "2026-12-14", "contributionCount": 3 } ] }
								]
							}
						},
						"pullRequests": { "totalCount": 12 }
					}
				}
			}`))
		case strings.Contains(req.Query, "search(query:"):
			_, _ = w.Write([]byte(`{
				"data": {
					"search": {
						"issueCount": 2,
						"pageInfo": { "hasNextPage": false, "endCursor": null },
						"nodes": [
							{
								"number": 10,
								"title": "Public PR",
								"url": "https://github.com/sam0uly/twig/pull/10",
								"state": "MERGED",
								"createdAt": "2026-12-10T10:00:00Z",
								"mergedAt": "2026-12-11T12:00:00Z",
								"additions": 25,
								"deletions": 4,
								"repository": { "nameWithOwner": "sam0uly/twig", "isPrivate": false }
							},
							{
								"number": 99,
								"title": "Private PR",
								"url": "https://github.com/sam0uly/secret/pull/99",
								"state": "OPEN",
								"createdAt": "2026-12-12T10:00:00Z",
								"mergedAt": "",
								"additions": 1,
								"deletions": 1,
								"repository": { "nameWithOwner": "sam0uly/secret", "isPrivate": true }
							}
						]
					}
				}
			}`))
		case strings.Contains(req.Query, "ownerAffiliations:"):
			_, _ = w.Write([]byte(`{
				"data": {
					"user": {
						"repositories": {
							"nodes": [
								{ "nameWithOwner": "sam0uly/twig", "stargazerCount": 120 },
								{ "nameWithOwner": "charmbracelet/shared", "stargazerCount": 30 }
							],
							"pageInfo": { "hasNextPage": false, "endCursor": null }
						}
					}
				}
			}`))
		case strings.Contains(req.Query, "organization(login:"):
			_, _ = w.Write([]byte(`{
				"data": {
					"organization": {
						"repositories": {
							"nodes": [
								{ "nameWithOwner": "charmbracelet/shared", "stargazerCount": 30 },
								{ "nameWithOwner": "charmbracelet/bubbletea", "stargazerCount": 50 }
							],
							"pageInfo": { "hasNextPage": false, "endCursor": null }
						}
					}
				}
			}`))
		default:
			http.Error(w, "unknown query", http.StatusBadRequest)
		}
	}))
	defer srv.Close()

	svc := NewGitHubStatsService(GitHubConfig{
		Username:        "sam0uly",
		Token:           "test-token",
		Endpoint:        srv.URL,
		CacheTTL:        15 * time.Second,
		RefreshCooldown: 10 * time.Millisecond,
	})

	t.Run("concurrent initial requests deduplicate into single fetch", func(t *testing.T) {
		const workers = 6
		var wg sync.WaitGroup
		errs := make(chan error, workers)
		for range workers {
			wg.Add(1)
			go func() {
				defer wg.Done()
				req := httptest.NewRequest(http.MethodGet, "/api/github-stats", nil)
				rec := httptest.NewRecorder()
				svc.ServeHTTP(rec, req)
				if rec.Code != http.StatusOK {
					errs <- io.ErrUnexpectedEOF
					return
				}
				var decoded Stats
				if err := json.Unmarshal(rec.Body.Bytes(), &decoded); err != nil {
					errs <- err
					return
				}
				if decoded.Stars != 200 || decoded.Commits != 50 || decoded.PRs != 12 || len(decoded.RecentPRs) != 1 {
					errs <- io.ErrShortWrite
				}
			}()
		}
		wg.Wait()
		close(errs)
		for err := range errs {
			t.Fatalf("worker error: %v", err)
		}
		if got := overviewCalls.Load(); got != 1 {
			t.Fatalf("overviewCalls = %d, want 1", got)
		}
	})

	t.Run("subsequent request hits cache", func(t *testing.T) {
		req := httptest.NewRequest(http.MethodGet, "/api/github-stats", nil)
		rec := httptest.NewRecorder()
		svc.ServeHTTP(rec, req)
		if rec.Code != http.StatusOK {
			t.Fatalf("status = %d, want 200", rec.Code)
		}
		if rec.Header().Get("X-Cache") != "HIT" {
			t.Fatalf("X-Cache = %q, want HIT", rec.Header().Get("X-Cache"))
		}
		if rec.Header().Get("Cache-Control") != "no-store" {
			t.Fatalf("Cache-Control = %q, want no-store", rec.Header().Get("Cache-Control"))
		}
	})

	t.Run("refresh=1 bypasses TTL after cooldown", func(t *testing.T) {
		time.Sleep(20 * time.Millisecond)
		commitsCount.Store(99)
		req := httptest.NewRequest(http.MethodGet, "/api/github-stats?refresh=1", nil)
		rec := httptest.NewRecorder()
		svc.ServeHTTP(rec, req)
		if rec.Code != http.StatusOK {
			t.Fatalf("status = %d, want 200", rec.Code)
		}
		if rec.Header().Get("X-Cache") != "MISS" {
			t.Fatalf("X-Cache = %q, want MISS", rec.Header().Get("X-Cache"))
		}
		var decoded Stats
		if err := json.Unmarshal(rec.Body.Bytes(), &decoded); err != nil {
			t.Fatalf("unmarshal: %v", err)
		}
		if decoded.Commits != 107 {
			t.Fatalf("commits = %d, want 107", decoded.Commits)
		}
	})

	t.Run("upstream error falls back to stale cache", func(t *testing.T) {
		time.Sleep(20 * time.Millisecond)
		failMode.Store(true)
		req := httptest.NewRequest(http.MethodGet, "/api/github-stats?refresh=1", nil)
		rec := httptest.NewRecorder()
		svc.ServeHTTP(rec, req)
		if rec.Code != http.StatusOK {
			t.Fatalf("status = %d, want 200 stale fallback", rec.Code)
		}
		if rec.Header().Get("X-Cache") != "STALE" {
			t.Fatalf("X-Cache = %q, want STALE", rec.Header().Get("X-Cache"))
		}
	})

	t.Run("missing token without cache returns 503", func(t *testing.T) {
		noTokenSvc := NewGitHubStatsService(GitHubConfig{
			Endpoint: srv.URL,
		})
		noTokenSvc.Warm(context.Background())

		req := httptest.NewRequest(http.MethodGet, "/api/github-stats", nil)
		rec := httptest.NewRecorder()
		noTokenSvc.ServeHTTP(rec, req)
		if rec.Code != http.StatusServiceUnavailable {
			t.Fatalf("status = %d, want 503", rec.Code)
		}
	})

	t.Run("stale cache serves immediately while background refresh runs", func(t *testing.T) {
		failMode.Store(false)
		commitsCount.Store(10)
		swrSvc := NewGitHubStatsService(GitHubConfig{
			Username:        "sam0uly",
			Token:           "test-token",
			Endpoint:        srv.URL,
			CacheTTL:        30 * time.Millisecond,
			RefreshCooldown: 10 * time.Millisecond,
		})

		firstReq := httptest.NewRequest(http.MethodGet, "/api/github-stats", nil)
		firstRec := httptest.NewRecorder()
		swrSvc.ServeHTTP(firstRec, firstReq)
		if firstRec.Code != http.StatusOK || firstRec.Header().Get("X-Cache") != "MISS" {
			t.Fatalf("first status=%d X-Cache=%q, want 200 MISS", firstRec.Code, firstRec.Header().Get("X-Cache"))
		}

		time.Sleep(45 * time.Millisecond)
		commitsCount.Store(25)

		staleReq := httptest.NewRequest(http.MethodGet, "/api/github-stats", nil)
		staleRec := httptest.NewRecorder()
		swrSvc.ServeHTTP(staleRec, staleReq)
		if staleRec.Code != http.StatusOK || staleRec.Header().Get("X-Cache") != "STALE" {
			t.Fatalf("stale status=%d X-Cache=%q, want 200 STALE", staleRec.Code, staleRec.Header().Get("X-Cache"))
		}
		var staleDecoded Stats
		if err := json.Unmarshal(staleRec.Body.Bytes(), &staleDecoded); err != nil {
			t.Fatalf("unmarshal stale: %v", err)
		}
		if staleDecoded.Commits != 18 {
			t.Fatalf("stale commits = %d, want 18", staleDecoded.Commits)
		}

		deadline := time.Now().Add(2 * time.Second)
		for {
			checkReq := httptest.NewRequest(http.MethodGet, "/api/github-stats", nil)
			checkRec := httptest.NewRecorder()
			swrSvc.ServeHTTP(checkRec, checkReq)
			var freshDecoded Stats
			if err := json.Unmarshal(checkRec.Body.Bytes(), &freshDecoded); err == nil && freshDecoded.Commits == 33 {
				if checkRec.Header().Get("X-Cache") != "HIT" {
					t.Fatalf("refreshed X-Cache = %q, want HIT", checkRec.Header().Get("X-Cache"))
				}
				break
			}
			if time.Now().After(deadline) {
				t.Fatal("background SWR refresh did not update cached commits to 33 in time")
			}
			time.Sleep(15 * time.Millisecond)
		}
	})

	t.Run("transient 502 recovers on retry", func(t *testing.T) {
		failMode.Store(false)
		commitsCount.Store(77)
		transient502Once.Store(true)

		retrySvc := NewGitHubStatsService(GitHubConfig{
			Username: "sam0uly",
			Token:    "test-token",
			Endpoint: srv.URL,
			CacheTTL: time.Minute,
		})
		req := httptest.NewRequest(http.MethodGet, "/api/github-stats", nil)
		rec := httptest.NewRecorder()
		retrySvc.ServeHTTP(rec, req)
		if rec.Code != http.StatusOK {
			t.Fatalf("status = %d, want 200 after retry", rec.Code)
		}
		var decoded Stats
		if err := json.Unmarshal(rec.Body.Bytes(), &decoded); err != nil {
			t.Fatalf("unmarshal retry: %v", err)
		}
		if decoded.Commits != 85 {
			t.Fatalf("commits = %d, want 85", decoded.Commits)
		}
	})

	t.Run("serves brotli and supports ETag 304 on github stats", func(t *testing.T) {
		req := httptest.NewRequest(http.MethodGet, "/api/github-stats", nil)
		req.Header.Set("Accept-Encoding", "gzip, deflate, br")
		rec := httptest.NewRecorder()
		svc.ServeHTTP(rec, req)
		if rec.Code != http.StatusOK {
			t.Fatalf("status = %d, want 200", rec.Code)
		}
		if got := rec.Header().Get("Content-Encoding"); got != "br" {
			t.Fatalf("Content-Encoding = %q, want br", got)
		}
		if got := rec.Header().Get("Content-Length"); got != strconv.Itoa(rec.Body.Len()) {
			t.Fatalf("Content-Length = %q, want %d", got, rec.Body.Len())
		}
		decodedBytes, brErr := io.ReadAll(brotli.NewReader(rec.Body))
		if brErr != nil {
			t.Fatalf("brotli decode stats: %v", brErr)
		}
		var stats Stats
		if err := json.Unmarshal(decodedBytes, &stats); err != nil {
			t.Fatalf("unmarshal brotli stats: %v", err)
		}
		if stats.Stars != 200 {
			t.Fatalf("stars = %d, want 200", stats.Stars)
		}

		condReq := httptest.NewRequest(http.MethodGet, "/api/github-stats", nil)
		condReq.Header.Set("Accept-Encoding", "br")
		condReq.Header.Set("If-None-Match", rec.Header().Get("ETag"))
		condRec := httptest.NewRecorder()
		svc.ServeHTTP(condRec, condReq)
		if condRec.Code != http.StatusNotModified {
			t.Fatalf("conditional status = %d, want 304", condRec.Code)
		}
	})
}

func TestGoModuleHandler(t *testing.T) {
	fallbackCalled := false
	fallback := http.HandlerFunc(func(w http.ResponseWriter, _ *http.Request) {
		fallbackCalled = true
		w.WriteHeader(http.StatusOK)
		_, _ = w.Write([]byte("fallback"))
	})

	h := NewGoModuleHandler("sam0uly", fallback)

	t.Run("serves go-import and go-source for crayon", func(t *testing.T) {
		req := httptest.NewRequest(http.MethodGet, "https://samouly.dev/crayon?go-get=1", nil)
		rec := httptest.NewRecorder()
		h.ServeHTTP(rec, req)

		if rec.Code != http.StatusOK {
			t.Fatalf("status = %d, want 200", rec.Code)
		}
		if ct := rec.Header().Get("Content-Type"); ct != "text/html; charset=utf-8" {
			t.Fatalf("Content-Type = %q, want text/html; charset=utf-8", ct)
		}
		body := rec.Body.String()
		wantImport := `<meta name="go-import" content="samouly.dev/crayon git https://github.com/sam0uly/crayon">`
		if !strings.Contains(body, wantImport) {
			t.Fatalf("body missing go-import %q: %s", wantImport, body)
		}
		wantSource := `<meta name="go-source" content="samouly.dev/crayon https://github.com/sam0uly/crayon https://github.com/sam0uly/crayon/tree/main{/dir} https://github.com/sam0uly/crayon/blob/main{/dir}/{file}#L{line}">`
		if !strings.Contains(body, wantSource) {
			t.Fatalf("body missing go-source %q: %s", wantSource, body)
		}
	})

	t.Run("preserves requested casing, custom branch, and subpackage paths", func(t *testing.T) {
		req := httptest.NewRequest(http.MethodGet, "https://samouly.fun/bubbleMonitor/cmd/bub?go-get=1", nil)
		rec := httptest.NewRecorder()
		h.ServeHTTP(rec, req)

		if rec.Code != http.StatusOK {
			t.Fatalf("status = %d, want 200", rec.Code)
		}
		body := rec.Body.String()
		wantImport := `<meta name="go-import" content="samouly.fun/bubbleMonitor git https://github.com/sam0uly/bubbleMonitor">`
		if !strings.Contains(body, wantImport) {
			t.Fatalf("body missing go-import %q: %s", wantImport, body)
		}
		if !strings.Contains(body, "/tree/master{/dir}") {
			t.Fatalf("body missing master branch: %s", body)
		}
	})

	t.Run("delegates unknown paths to fallback", func(t *testing.T) {
		fallbackCalled = false
		req := httptest.NewRequest(http.MethodGet, "https://samouly.dev/blog", nil)
		rec := httptest.NewRecorder()
		h.ServeHTTP(rec, req)

		if !fallbackCalled {
			t.Fatal("expected fallback handler to be called for /blog")
		}
		if rec.Body.String() != "fallback" {
			t.Fatalf("body = %q, want fallback", rec.Body.String())
		}
	})
}
