package main

import (
	"bytes"
	"cmp"
	"context"
	"crypto/sha256"
	"encoding/json/v2"
	"errors"
	"fmt"
	"io"
	"net/http"
	"slices"
	"strconv"
	"strings"
	"sync"
	"time"

	"charm.land/log/v2"
)

const defaultGitHubGraphQLEndpoint = "https://api.github.com/graphql"

var errMissingGitHubToken = errors.New("missing GitHub token")

// Day represents one contribution calendar day in the GitHub graph payload.
type Day struct {
	Date  string `json:"date"`
	Count int    `json:"count"`
}

// PullRequest represents a public pull request entry displayed in the PR drawer.
type PullRequest struct {
	Number    int    `json:"number"`
	Title     string `json:"title"`
	URL       string `json:"url"`
	State     string `json:"state"`
	Repo      string `json:"repo"`
	Date      string `json:"date"`
	Additions int    `json:"additions"`
	Deletions int    `json:"deletions"`
}

// Stats matches the JSON schema decoded by src/elm/Features/GithubGraph.elm.
type Stats struct {
	Username           string        `json:"username"`
	ProfileURL         string        `json:"profileUrl"`
	Orgs               []string      `json:"orgs"`
	TotalContributions int           `json:"totalContributions"`
	Commits            int           `json:"commits"`
	PRs                int           `json:"prs"`
	Stars              int           `json:"stars"`
	FetchedAt          string        `json:"fetchedAt"`
	Weeks              [][]Day       `json:"weeks"`
	RecentPRs          []PullRequest `json:"recentPrs"`
}

// GitHubConfig configures GitHubStatsService.
type GitHubConfig struct {
	Username        string
	Token           string
	Endpoint        string
	CacheTTL        time.Duration
	RefreshCooldown time.Duration
	HTTPClient      *http.Client
	Logger          *log.Logger
}

type cachedStatsPayload struct {
	raw       []byte
	br        []byte
	gz        []byte
	etagRaw   string
	etagBr    string
	etagGz    string
	fetchedAt time.Time
}

type inflightFetch struct {
	done    chan struct{}
	payload *cachedStatsPayload
	err     error
}

// GitHubStatsService serves live GitHub contribution stats over HTTP with short TTL caching,
// stale-while-revalidate serving, and single-flight request deduplication.
type GitHubStatsService struct {
	username        string
	token           string
	endpoint        string
	cacheTTL        time.Duration
	refreshCooldown time.Duration
	client          *http.Client
	logger          *log.Logger

	mu       sync.Mutex
	cached   *cachedStatsPayload
	inflight *inflightFetch
}

// NewGitHubStatsService constructs a GitHubStatsService with safe defaults.
func NewGitHubStatsService(cfg GitHubConfig) *GitHubStatsService {
	username := cfg.Username
	if username == "" {
		username = "sam0uly"
	}
	endpoint := cfg.Endpoint
	if endpoint == "" {
		endpoint = defaultGitHubGraphQLEndpoint
	}
	cacheTTL := cfg.CacheTTL
	if cacheTTL <= 0 {
		cacheTTL = 15 * time.Second
	}
	cooldown := cfg.RefreshCooldown
	if cooldown <= 0 {
		cooldown = 3 * time.Second
	}
	client := cfg.HTTPClient
	if client == nil {
		client = &http.Client{Timeout: 15 * time.Second}
	}
	logger := cfg.Logger
	if logger == nil {
		logger = log.New(io.Discard)
	}

	return &GitHubStatsService{
		username:        username,
		token:           strings.TrimSpace(cfg.Token),
		endpoint:        endpoint,
		cacheTTL:        cacheTTL,
		refreshCooldown: cooldown,
		client:          client,
		logger:          logger,
	}
}

// Warm primes the cache once on startup without failing server boot if GitHub is unreachable.
func (s *GitHubStatsService) Warm(ctx context.Context) {
	if s.token == "" {
		s.logger.Warn("github stats cache warm skipped: no token configured")
		return
	}
	if _, _, err := s.GetPayload(ctx, true); err != nil {
		s.logger.Warn("github stats initial warm failed", "error", err)
	}
}

// ServeHTTP handles GET /api/github-stats requests.
func (s *GitHubStatsService) ServeHTTP(w http.ResponseWriter, r *http.Request) {
	if r.Method != http.MethodGet && r.Method != http.MethodHead {
		w.Header().Set("Allow", "GET, HEAD")
		http.Error(w, "method not allowed", http.StatusMethodNotAllowed)
		return
	}

	forceRefresh := r.URL.Query().Get("refresh") == "1"

	payload, cacheStatus, err := s.GetPayload(r.Context(), forceRefresh)
	if err != nil {
		w.Header().Set("Content-Type", "application/json; charset=utf-8")
		w.Header().Set("Cache-Control", "no-store")
		w.WriteHeader(http.StatusServiceUnavailable)
		if r.Method != http.MethodHead {
			_, _ = w.Write([]byte(`{"error":"github stats unavailable"}`))
		}
		return
	}

	enc := negotiateEncoding(r.Header.Get("Accept-Encoding"), len(payload.br) > 0, len(payload.gz) > 0)
	body := payload.raw
	etag := payload.etagRaw
	contentEncoding := ""
	switch enc {
	case encBrotli:
		body = payload.br
		etag = payload.etagBr
		contentEncoding = enc.contentEncoding()
	case encGzip:
		body = payload.gz
		etag = payload.etagGz
		contentEncoding = enc.contentEncoding()
	}

	w.Header().Set("Content-Type", "application/json; charset=utf-8")
	w.Header().Set("Cache-Control", "no-store")
	w.Header().Set("Vary", "Accept-Encoding")
	w.Header().Set("ETag", etag)
	w.Header().Set("X-Cache", cacheStatus)
	w.Header().Set("X-Content-Type-Options", "nosniff")
	if contentEncoding != "" {
		w.Header().Set("Content-Encoding", contentEncoding)
	}

	if matchETag(r.Header.Get("If-None-Match"), etag) {
		w.WriteHeader(http.StatusNotModified)
		return
	}

	w.Header().Set("Content-Length", strconv.Itoa(len(body)))
	w.WriteHeader(http.StatusOK)
	if r.Method != http.MethodHead {
		_, _ = w.Write(body)
	}
}

// GetPayload returns cached or freshly fetched GitHub stats bytes along with a cache status label
// ("HIT", "MISS", or "STALE"). Stale cache entries are served immediately while a background refresh
// updates the cache, and concurrent blocking callers share a single upstream fetch.
func (s *GitHubStatsService) GetPayload(ctx context.Context, forceRefresh bool) (*cachedStatsPayload, string, error) {
	s.mu.Lock()
	now := time.Now()
	if s.cached != nil {
		age := now.Sub(s.cached.fetchedAt)
		if age < s.cacheTTL && (!forceRefresh || age < s.refreshCooldown) {
			payload := s.cached
			s.mu.Unlock()
			return payload, "HIT", nil
		}
		if !forceRefresh {
			if s.inflight == nil {
				s.startFlightLocked()
			}
			payload := s.cached
			s.mu.Unlock()
			return payload, "STALE", nil
		}
	}

	flight := s.inflight
	if flight == nil {
		flight = s.startFlightLocked()
	}
	s.mu.Unlock()

	select {
	case <-ctx.Done():
		return nil, "", ctx.Err()
	case <-flight.done:
	}

	if flight.err == nil {
		return flight.payload, "MISS", nil
	}

	s.mu.Lock()
	stale := s.cached
	s.mu.Unlock()

	if stale != nil {
		s.logger.Warn("github stats refresh failed; serving stale cache", "error", flight.err)
		return stale, "STALE", nil
	}
	return nil, "", flight.err
}

func (s *GitHubStatsService) startFlightLocked() *inflightFetch {
	flight := &inflightFetch{done: make(chan struct{})}
	s.inflight = flight

	go func() {
		defer func() {
			if r := recover(); r != nil {
				s.mu.Lock()
				if flight.err == nil && flight.payload == nil {
					flight.err = fmt.Errorf("github stats fetch panic: %v", r)
				}
				if s.inflight == flight {
					s.inflight = nil
				}
				close(flight.done)
				s.mu.Unlock()
			}
		}()

		// Use a detached timeout so one cancelled browser tab doesn't abort other waiters.
		fetchCtx, cancel := context.WithTimeout(context.Background(), 20*time.Second)
		payload, err := s.fetchAndEncode(fetchCtx)
		cancel()

		if err != nil {
			s.logger.Warn("github stats fetch failed", "error", err)
		}

		s.mu.Lock()
		flight.payload = payload
		flight.err = err
		if err == nil {
			s.cached = payload
		}
		if s.inflight == flight {
			s.inflight = nil
		}
		close(flight.done)
		s.mu.Unlock()
	}()

	return flight
}

func (s *GitHubStatsService) fetchAndEncode(ctx context.Context) (*cachedStatsPayload, error) {
	if s.token == "" {
		return nil, errMissingGitHubToken
	}

	var (
		user       *graphQLUserOverview
		publicPRs  []PullRequest
		userRepos  []graphQLRepoNode
		overviewEr error
		prsErr     error
		reposErr   error
		wg         sync.WaitGroup
	)

	wg.Add(3)
	go func() {
		defer wg.Done()
		user, overviewEr = s.fetchOverview(ctx)
	}()
	go func() {
		defer wg.Done()
		publicPRs, prsErr = s.fetchAllPublicPRs(ctx)
	}()
	go func() {
		defer wg.Done()
		userRepos, reposErr = s.fetchUserRepos(ctx)
	}()
	wg.Wait()

	if err := errors.Join(overviewEr, prsErr, reposErr); err != nil {
		return nil, fmt.Errorf("fetch primary github data: %w", err)
	}

	orgs := make([]string, 0, len(user.Organizations.Nodes))
	for _, n := range user.Organizations.Nodes {
		if n.Login != "" {
			orgs = append(orgs, n.Login)
		}
	}

	starMap := make(map[string]int, len(userRepos))
	for _, repo := range userRepos {
		if repo.NameWithOwner != "" {
			starMap[repo.NameWithOwner] = repo.StargazerCount
		}
	}

	if len(orgs) > 0 {
		type orgResult struct {
			org   string
			repos []graphQLRepoNode
			err   error
		}
		results := make([]orgResult, len(orgs))
		var orgWG sync.WaitGroup
		for i, org := range orgs {
			orgWG.Add(1)
			go func(idx int, orgLogin string) {
				defer orgWG.Done()
				repos, err := s.fetchOrgRepos(ctx, orgLogin)
				results[idx] = orgResult{org: orgLogin, repos: repos, err: err}
			}(i, org)
		}
		orgWG.Wait()

		for _, res := range results {
			if res.err != nil {
				s.logger.Warn("skipping org repos", "org", res.org, "error", res.err)
				continue
			}
			for _, repo := range res.repos {
				if repo.NameWithOwner != "" {
					starMap[repo.NameWithOwner] = repo.StargazerCount
				}
			}
		}
	}

	totalStars := 0
	for _, count := range starMap {
		totalStars += count
	}

	calendar := user.ContributionsCollection.ContributionCalendar
	weeks := make([][]Day, 0, len(calendar.Weeks))
	for _, w := range calendar.Weeks {
		days := make([]Day, 0, len(w.ContributionDays))
		for _, d := range w.ContributionDays {
			days = append(days, Day{
				Date:  d.Date,
				Count: d.ContributionCount,
			})
		}
		weeks = append(weeks, days)
	}

	fetchedCommits := user.ContributionsCollection.TotalCommitContributions +
		user.ContributionsCollection.RestrictedContributionsCount
	prsTotal := user.PullRequests.TotalCount
	if prsTotal == 0 {
		prsTotal = len(publicPRs)
	}

	now := time.Now().UTC()
	stats := Stats{
		Username:           s.username,
		ProfileURL:         "https://github.com/" + s.username,
		Orgs:               orgs,
		TotalContributions: calendar.TotalContributions,
		Commits:            fetchedCommits,
		PRs:                prsTotal,
		Stars:              totalStars,
		FetchedAt:          now.Format(time.RFC3339Nano),
		Weeks:              weeks,
		RecentPRs:          publicPRs,
	}

	raw, err := json.Marshal(stats)
	if err != nil {
		return nil, fmt.Errorf("marshal stats json: %w", err)
	}

	var br []byte
	if compressed, brErr := brotliBytes(raw, 6); brErr == nil && len(compressed) < len(raw) {
		br = compressed
	}

	var gz []byte
	compressedGz, err := gzipBytes(raw)
	if err != nil {
		return nil, fmt.Errorf("gzip stats json: %w", err)
	}
	if len(compressedGz) < len(raw) {
		gz = compressedGz
	}

	sum := sha256.Sum256(raw)

	return &cachedStatsPayload{
		raw:       raw,
		br:        br,
		gz:        gz,
		etagRaw:   encodingETag(sum, encIdentity),
		etagBr:    encodingETag(sum, encBrotli),
		etagGz:    encodingETag(sum, encGzip),
		fetchedAt: now,
	}, nil
}

type graphQLRequest struct {
	Query     string         `json:"query"`
	Variables map[string]any `json:"variables,omitempty"`
}

type graphQLError struct {
	Message string `json:"message"`
}

type graphQLResponse[T any] struct {
	Data   T              `json:"data"`
	Errors []graphQLError `json:"errors"`
}

func doGraphQL[T any](ctx context.Context, s *GitHubStatsService, query string, variables map[string]any) (T, error) {
	var zero T

	reqBody, err := json.Marshal(graphQLRequest{
		Query:     query,
		Variables: variables,
	})
	if err != nil {
		return zero, fmt.Errorf("marshal graphql request: %w", err)
	}

	const maxAttempts = 2
	for attempt := range maxAttempts {
		req, reqErr := http.NewRequestWithContext(ctx, http.MethodPost, s.endpoint, bytes.NewReader(reqBody))
		if reqErr != nil {
			return zero, fmt.Errorf("build graphql request: %w", reqErr)
		}
		req.Header.Set("Authorization", "Bearer "+s.token)
		req.Header.Set("Content-Type", "application/json")
		req.Header.Set("User-Agent", "portforio-github-stats")

		resp, doErr := s.client.Do(req)
		if doErr != nil {
			if attempt == 0 && waitRetryDelay(ctx, 300*time.Millisecond) {
				continue
			}
			return zero, fmt.Errorf("execute graphql request: %w", doErr)
		}

		body, readErr := io.ReadAll(io.LimitReader(resp.Body, 8<<20))
		_ = resp.Body.Close()
		if readErr != nil {
			if attempt == 0 && waitRetryDelay(ctx, 300*time.Millisecond) {
				continue
			}
			return zero, fmt.Errorf("read graphql response: %w", readErr)
		}

		if resp.StatusCode < 200 || resp.StatusCode >= 300 {
			if isRetryableStatus(resp.StatusCode) && attempt == 0 && waitRetryDelay(ctx, 300*time.Millisecond) {
				continue
			}
			snippet := string(body)
			if len(snippet) > 300 {
				snippet = snippet[:300]
			}
			return zero, fmt.Errorf("github graphql HTTP %d: %s", resp.StatusCode, snippet)
		}

		var parsed graphQLResponse[T]
		if err := json.Unmarshal(body, &parsed); err != nil {
			return zero, fmt.Errorf("unmarshal graphql response: %w", err)
		}
		if len(parsed.Errors) > 0 {
			msgs := make([]string, len(parsed.Errors))
			for i, e := range parsed.Errors {
				msgs[i] = e.Message
			}
			return zero, fmt.Errorf("github graphql errors: %s", strings.Join(msgs, "; "))
		}

		return parsed.Data, nil
	}

	return zero, errors.New("execute graphql request: retries exhausted")
}

func isRetryableStatus(status int) bool {
	return status == http.StatusTooManyRequests ||
		status == http.StatusBadGateway ||
		status == http.StatusServiceUnavailable ||
		status == http.StatusGatewayTimeout
}

func waitRetryDelay(ctx context.Context, delay time.Duration) bool {
	if ctx.Err() != nil {
		return false
	}
	timer := time.NewTimer(delay)
	defer timer.Stop()
	select {
	case <-ctx.Done():
		return false
	case <-timer.C:
		return true
	}
}

type graphQLPageInfo struct {
	HasNextPage bool    `json:"hasNextPage"`
	EndCursor   *string `json:"endCursor"`
}

type graphQLRepoNode struct {
	NameWithOwner  string `json:"nameWithOwner"`
	StargazerCount int    `json:"stargazerCount"`
}

type graphQLUserOverview struct {
	Organizations struct {
		Nodes []struct {
			Login string `json:"login"`
		} `json:"nodes"`
	} `json:"organizations"`
	ContributionsCollection struct {
		TotalCommitContributions     int `json:"totalCommitContributions"`
		RestrictedContributionsCount int `json:"restrictedContributionsCount"`
		ContributionCalendar         struct {
			TotalContributions int `json:"totalContributions"`
			Weeks              []struct {
				ContributionDays []struct {
					Date              string `json:"date"`
					ContributionCount int    `json:"contributionCount"`
				} `json:"contributionDays"`
			} `json:"weeks"`
		} `json:"contributionCalendar"`
	} `json:"contributionsCollection"`
	PullRequests struct {
		TotalCount int `json:"totalCount"`
	} `json:"pullRequests"`
}

func (s *GitHubStatsService) fetchOverview(ctx context.Context) (*graphQLUserOverview, error) {
	const query = `
		query($login: String!) {
			user(login: $login) {
				organizations(first: 50) {
					nodes { login }
				}
				contributionsCollection {
					totalCommitContributions
					restrictedContributionsCount
					contributionCalendar {
						totalContributions
						weeks {
							contributionDays {
								date
								contributionCount
							}
						}
					}
				}
				pullRequests(first: 1, states: [OPEN, MERGED, CLOSED]) {
					totalCount
				}
			}
		}
	`
	type payload struct {
		User *graphQLUserOverview `json:"user"`
	}
	data, err := doGraphQL[payload](ctx, s, query, map[string]any{"login": s.username})
	if err != nil {
		return nil, err
	}
	if data.User == nil {
		return nil, fmt.Errorf("github user not found: %s", s.username)
	}
	return data.User, nil
}

func (s *GitHubStatsService) fetchAllPublicPRs(ctx context.Context) ([]PullRequest, error) {
	const query = `
		query($q: String!, $cursor: String) {
			search(query: $q, type: ISSUE, first: 100, after: $cursor) {
				issueCount
				pageInfo { hasNextPage endCursor }
				nodes {
					... on PullRequest {
						number
						title
						url
						state
						createdAt
						mergedAt
						additions
						deletions
						repository {
							nameWithOwner
							isPrivate
						}
					}
				}
			}
		}
	`
	type searchNode struct {
		Number     int    `json:"number"`
		Title      string `json:"title"`
		URL        string `json:"url"`
		State      string `json:"state"`
		CreatedAt  string `json:"createdAt"`
		MergedAt   string `json:"mergedAt"`
		Additions  int    `json:"additions"`
		Deletions  int    `json:"deletions"`
		Repository *struct {
			NameWithOwner string `json:"nameWithOwner"`
			IsPrivate     bool   `json:"isPrivate"`
		} `json:"repository"`
	}
	type payload struct {
		Search struct {
			PageInfo graphQLPageInfo `json:"pageInfo"`
			Nodes    []searchNode    `json:"nodes"`
		} `json:"search"`
	}

	prs := make([]PullRequest, 0, 32)
	var cursor *string
	searchQuery := fmt.Sprintf("is:pr author:%s is:public sort:updated-desc", s.username)

	for {
		vars := map[string]any{"q": searchQuery}
		if cursor != nil {
			vars["cursor"] = *cursor
		}
		data, err := doGraphQL[payload](ctx, s, query, vars)
		if err != nil {
			return nil, err
		}

		for _, node := range data.Search.Nodes {
			if node.Repository == nil || node.Repository.IsPrivate || node.Number == 0 {
				continue
			}
			dateStr := node.MergedAt
			if dateStr == "" {
				dateStr = node.CreatedAt
			}
			if len(dateStr) > 10 {
				dateStr = dateStr[:10]
			}
			prs = append(prs, PullRequest{
				Number:    node.Number,
				Title:     node.Title,
				URL:       node.URL,
				State:     node.State,
				Repo:      node.Repository.NameWithOwner,
				Date:      dateStr,
				Additions: node.Additions,
				Deletions: node.Deletions,
			})
		}

		if !data.Search.PageInfo.HasNextPage || data.Search.PageInfo.EndCursor == nil || len(prs) >= 250 {
			break
		}
		cursor = data.Search.PageInfo.EndCursor
	}

	slices.SortFunc(prs, func(a, b PullRequest) int {
		if c := cmp.Compare(b.Date, a.Date); c != 0 {
			return c
		}
		return cmp.Compare(b.Number, a.Number)
	})

	return prs, nil
}

func (s *GitHubStatsService) fetchUserRepos(ctx context.Context) ([]graphQLRepoNode, error) {
	const query = `
		query($login: String!, $cursor: String) {
			user(login: $login) {
				repositories(
					first: 100
					after: $cursor
					ownerAffiliations: [OWNER, COLLABORATOR, ORGANIZATION_MEMBER]
					isFork: false
				) {
					nodes {
						nameWithOwner
						stargazerCount
					}
					pageInfo { hasNextPage endCursor }
				}
			}
		}
	`
	type payload struct {
		User *struct {
			Repositories struct {
				Nodes    []graphQLRepoNode `json:"nodes"`
				PageInfo graphQLPageInfo   `json:"pageInfo"`
			} `json:"repositories"`
		} `json:"user"`
	}

	repos := make([]graphQLRepoNode, 0, 32)
	var cursor *string

	for {
		vars := map[string]any{"login": s.username}
		if cursor != nil {
			vars["cursor"] = *cursor
		}
		data, err := doGraphQL[payload](ctx, s, query, vars)
		if err != nil {
			return nil, err
		}
		if data.User == nil {
			break
		}

		repos = append(repos, data.User.Repositories.Nodes...)
		if !data.User.Repositories.PageInfo.HasNextPage || data.User.Repositories.PageInfo.EndCursor == nil {
			break
		}
		cursor = data.User.Repositories.PageInfo.EndCursor
	}

	return repos, nil
}

func (s *GitHubStatsService) fetchOrgRepos(ctx context.Context, orgLogin string) ([]graphQLRepoNode, error) {
	const query = `
		query($login: String!, $cursor: String) {
			organization(login: $login) {
				repositories(first: 100, after: $cursor, isFork: false) {
					nodes {
						nameWithOwner
						stargazerCount
					}
					pageInfo { hasNextPage endCursor }
				}
			}
		}
	`
	type payload struct {
		Organization *struct {
			Repositories struct {
				Nodes    []graphQLRepoNode `json:"nodes"`
				PageInfo graphQLPageInfo   `json:"pageInfo"`
			} `json:"repositories"`
		} `json:"organization"`
	}

	repos := make([]graphQLRepoNode, 0, 16)
	var cursor *string

	for {
		vars := map[string]any{"login": orgLogin}
		if cursor != nil {
			vars["cursor"] = *cursor
		}
		data, err := doGraphQL[payload](ctx, s, query, vars)
		if err != nil {
			return nil, err
		}
		if data.Organization == nil {
			break
		}

		repos = append(repos, data.Organization.Repositories.Nodes...)
		if !data.Organization.Repositories.PageInfo.HasNextPage || data.Organization.Repositories.PageInfo.EndCursor == nil {
			break
		}
		cursor = data.Organization.Repositories.PageInfo.EndCursor
	}

	return repos, nil
}
