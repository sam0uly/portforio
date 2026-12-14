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
	"strings"
	"sync"
	"sync/atomic"
	"testing"
	"time"
)

func TestStaticHandler(t *testing.T) {
	dir := t.TempDir()
	files := map[string]string{
		"index.html":          "<!doctype html><html><body>home</body></html>" + strings.Repeat(" ", 128),
		"404.html":            "<!doctype html><html><body>not found</body></html>",
		"blog/index.html":     "<!doctype html><html><body>blog</body></html>",
		"assets/app-123.js":   "console.log('hello');" + strings.Repeat("a", 200),
		"fonts/geist.woff2":   "wOF2binaryfontdata",
		"robots.txt":          "User-agent: *\nAllow: /\n",
		"images/avatar.png":   "pngbytes",
		"blog-data/post.json": `{"ok":true}`,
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
							"totalCommitContributions": ` + itoa(int(c)) + `,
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
}

func itoa(n int) string {
	if n == 0 {
		return "0"
	}
	var buf [20]byte
	i := len(buf)
	for n > 0 {
		i--
		buf[i] = byte('0' + n%10)
		n /= 10
	}
	return string(buf[i:])
}
