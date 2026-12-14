package main

import (
	"context"
	"errors"
	"log/slog"
	"net/http"
	"os"
	"os/signal"
	"strings"
	"syscall"
	"time"
)

func main() {
	logger := slog.New(slog.NewTextHandler(os.Stdout, &slog.HandlerOptions{
		Level: slog.LevelInfo,
	}))

	ctx, stop := signal.NotifyContext(context.Background(), syscall.SIGINT, syscall.SIGTERM)
	defer stop()

	port := envOrDefault("PORT", "8080")
	distDir := envOrDefault("DIST_DIR", "./dist")
	ghUsername := envOrDefault("GH_USERNAME", "sam0uly")
	ghToken := firstNonEmptyEnv("GH_STATS_TOKEN", "GH_TOKEN", "GITHUB_TOKEN")
	cacheTTL := envDurationOrDefault("GH_CACHE_TTL", 15*time.Second, logger)
	refreshCooldown := envDurationOrDefault("GH_REFRESH_COOLDOWN", 3*time.Second, logger)

	staticHandler, err := NewStaticHandler(distDir, logger)
	if err != nil {
		logger.Error("failed to initialize static handler", "error", err)
		os.Exit(1)
	}

	ghService := NewGitHubStatsService(GitHubConfig{
		Username:        ghUsername,
		Token:           ghToken,
		CacheTTL:        cacheTTL,
		RefreshCooldown: refreshCooldown,
		Logger:          logger,
	})

	go func() {
		warmCtx, cancel := context.WithTimeout(ctx, 20*time.Second)
		defer cancel()
		ghService.Warm(warmCtx)
	}()

	mux := http.NewServeMux()
	mux.HandleFunc("GET /healthz", func(w http.ResponseWriter, _ *http.Request) {
		w.Header().Set("Content-Type", "text/plain; charset=utf-8")
		w.Header().Set("Cache-Control", "no-store")
		w.WriteHeader(http.StatusOK)
		_, _ = w.Write([]byte("ok\n"))
	})
	mux.Handle("/api/github-stats", ghService)
	mux.Handle("/", staticHandler)

	srv := &http.Server{
		Addr:              ":" + port,
		Handler:           mux,
		ReadHeaderTimeout: 5 * time.Second,
		WriteTimeout:      25 * time.Second,
		IdleTimeout:       60 * time.Second,
	}

	errCh := make(chan error, 1)
	go func() {
		logger.Info("server listening", "addr", srv.Addr, "dist", distDir, "username", ghUsername)
		if serveErr := srv.ListenAndServe(); serveErr != nil && !errors.Is(serveErr, http.ErrServerClosed) {
			errCh <- serveErr
		}
		close(errCh)
	}()

	select {
	case serveErr := <-errCh:
		if serveErr != nil {
			logger.Error("server exited with error", "error", serveErr)
			os.Exit(1)
		}
	case <-ctx.Done():
		logger.Info("shutdown signal received")
		shutdownCtx, cancel := context.WithTimeout(context.Background(), 5*time.Second)
		defer cancel()
		if err := srv.Shutdown(shutdownCtx); err != nil {
			logger.Error("graceful shutdown failed", "error", err)
		}
	}
}

func envOrDefault(key, fallback string) string {
	if v := strings.TrimSpace(os.Getenv(key)); v != "" {
		return v
	}
	return fallback
}

func firstNonEmptyEnv(keys ...string) string {
	for _, k := range keys {
		if v := strings.TrimSpace(os.Getenv(k)); v != "" {
			return v
		}
	}
	return ""
}

func envDurationOrDefault(key string, fallback time.Duration, logger *slog.Logger) time.Duration {
	raw := strings.TrimSpace(os.Getenv(key))
	if raw == "" {
		return fallback
	}
	d, err := time.ParseDuration(raw)
	if err != nil || d <= 0 {
		logger.Warn("invalid duration env var; using default", "key", key, "value", raw, "default", fallback)
		return fallback
	}
	return d
}
