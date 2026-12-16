package main

import (
	"net/http"
	"os"
	"strings"
	"time"
	"unicode/utf8"

	"charm.land/lipgloss/v2"
	"charm.land/log/v2"
)

// newLogger builds the process logger, honouring LOG_LEVEL (debug|info|warn|error).
func newLogger() *log.Logger {
	return log.NewWithOptions(os.Stderr, log.Options{
		ReportTimestamp: true,
		TimeFormat:      "15:04:05",
		Level:           logLevel(),
		Prefix:          "portforio",
	})
}

func logLevel() log.Level {
	switch strings.ToLower(strings.TrimSpace(os.Getenv("LOG_LEVEL"))) {
	case "debug":
		return log.DebugLevel
	case "warn":
		return log.WarnLevel
	case "error":
		return log.ErrorLevel
	default:
		return log.InfoLevel
	}
}

const bannerArt = `
█▀▀█ █▀▀█ █▀▀█ ▀▀█▀▀ █▀▀▀ █▀▀█ █▀▀█ █ █▀▀█
█▄▄█ █  █ █▄▄▀   █   █▀▀  █  █ █▄▄▀ █ █  █
█    ▀▀▀▀ ▀  ▀   ▀   ▀    ▀▀▀▀ ▀  ▀ ▀ ▀▀▀▀
`

var (
	ruleStyle  = lipgloss.NewStyle().Foreground(lipgloss.Color("240"))
	artStyle   = lipgloss.NewStyle().Foreground(lipgloss.Color("212")).Bold(true)
	nameStyle  = lipgloss.NewStyle().Foreground(lipgloss.Color("205")).Bold(true)
	labelStyle = lipgloss.NewStyle().Foreground(lipgloss.Color("241"))
	valueStyle = lipgloss.NewStyle().Foreground(lipgloss.Color("252"))
	warnStyle  = lipgloss.NewStyle().Foreground(lipgloss.Color("214"))
)

// banner prints the wordmark plus the addresses and modes the server booted with.
// It stays small so it reads well next to structured logs.
func banner(addr, distDir, username string, hasToken bool) {
	lines := strings.Split(strings.Trim(bannerArt, "\n"), "\n")
	width := 0
	for _, line := range lines {
		if w := utf8.RuneCountInString(line); w > width {
			width = w
		}
	}

	rule := ruleStyle.Render(strings.Repeat("╱", width))
	for i := range lines {
		if pad := width - utf8.RuneCountInString(lines[i]); pad > 0 {
			lines[i] += strings.Repeat(" ", pad)
		}
		lines[i] = artStyle.Render(lines[i])
	}

	github := valueStyle.Render("@" + username + " · live stats")
	if !hasToken {
		github = warnStyle.Render("@" + username + " · no token, stats disabled")
	}

	var out strings.Builder
	out.WriteString("\n")
	out.WriteString(rule)
	out.WriteString("\n")
	out.WriteString(nameStyle.Render("samouly.dev"))
	out.WriteString("  ")
	out.WriteString(labelStyle.Render("personal site and blog"))
	out.WriteString("\n")
	for _, line := range lines {
		out.WriteString(line)
		out.WriteString("\n")
	}
	out.WriteString(rule)
	out.WriteString("\n")
	out.WriteString(labelStyle.Render("listening  "))
	out.WriteString(valueStyle.Render(addr))
	out.WriteString("\n")
	out.WriteString(labelStyle.Render("assets     "))
	out.WriteString(valueStyle.Render(distDir))
	out.WriteString("\n")
	out.WriteString(labelStyle.Render("github     "))
	out.WriteString(github)
	out.WriteString("\n\n")
	_, _ = os.Stderr.WriteString(out.String())
}

type statusWriter struct {
	http.ResponseWriter
	status int
	bytes  int
}

func (w *statusWriter) WriteHeader(code int) {
	if w.status == 0 {
		w.status = code
	}
	w.ResponseWriter.WriteHeader(code)
}

func (w *statusWriter) Write(b []byte) (int, error) {
	if w.status == 0 {
		w.status = http.StatusOK
	}
	n, err := w.ResponseWriter.Write(b)
	w.bytes += n
	return n, err
}

// requestLogger logs API traffic at info and everything else at debug, so the
// default log stream stays readable while asset noise is one LOG_LEVEL away.
func requestLogger(logger *log.Logger, next http.Handler) http.Handler {
	return http.HandlerFunc(func(w http.ResponseWriter, r *http.Request) {
		start := time.Now()
		sw := &statusWriter{ResponseWriter: w}

		next.ServeHTTP(sw, r)

		status := sw.status
		if status == 0 {
			status = http.StatusOK
		}

		attrs := []any{
			"method", r.Method,
			"path", r.URL.Path,
			"status", status,
			"bytes", sw.bytes,
			"dur", time.Since(start).Round(time.Microsecond),
		}

		switch {
		case status >= http.StatusInternalServerError:
			logger.Error("request", attrs...)
		case status >= http.StatusBadRequest:
			logger.Warn("request", attrs...)
		case strings.HasPrefix(r.URL.Path, "/api/"):
			logger.Info("request", attrs...)
		default:
			logger.Debug("request", attrs...)
		}
	})
}
