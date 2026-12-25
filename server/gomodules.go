package main

import (
	"fmt"
	"html"
	"net"
	"net/http"
	"strings"
)

const defaultGoVanityHost = "samouly.dev"

type goModuleEntry struct {
	Repo   string
	Branch string
}

var goModules = map[string]goModuleEntry{
	"spin":          {Repo: "spin"},
	"bubblemonitor": {Repo: "bubbleMonitor", Branch: "master"},
	"bub":           {Repo: "bubbleMonitor"},
	"mditor":        {Repo: "mditor"},
	"llamanager":    {Repo: "Llamanager"},
	"sitch":         {Repo: "sitch"},
	"twig":          {Repo: "twig"},
	"crayon":        {Repo: "crayon"},
}

// GoModuleHandler serves Go vanity import meta tags for known module paths
// and delegates all other requests to the fallback handler.
type GoModuleHandler struct {
	githubUser string
	siteHost   string
	fallback   http.Handler
}

func NewGoModuleHandler(githubUser string, fallback http.Handler) *GoModuleHandler {
	if githubUser == "" {
		githubUser = "sam0uly"
	}
	return &GoModuleHandler{
		githubUser: githubUser,
		fallback:   fallback,
	}
}

func (h *GoModuleHandler) ServeHTTP(w http.ResponseWriter, r *http.Request) {
	if r.Method == http.MethodGet || r.Method == http.MethodHead {
		if name, entry, ok := lookupGoModule(r.URL.Path); ok {
			host := h.resolveHost(r.Host)
			body := goImportHTML(host, h.githubUser, name, entry)

			w.Header().Set("X-Content-Type-Options", "nosniff")
			w.Header().Set("Referrer-Policy", "strict-origin-when-cross-origin")
			w.Header().Set("Content-Type", "text/html; charset=utf-8")
			w.Header().Set("Cache-Control", "public, max-age=300")
			w.WriteHeader(http.StatusOK)
			if r.Method != http.MethodHead {
				_, _ = w.Write([]byte(body))
			}
			return
		}
	}

	h.fallback.ServeHTTP(w, r)
}

func (h *GoModuleHandler) resolveHost(reqHost string) string {
	if h.siteHost != "" {
		return h.siteHost
	}
	host := strings.TrimSpace(reqHost)
	if parsedHost, _, err := net.SplitHostPort(host); err == nil {
		host = parsedHost
	}
	host = strings.ToLower(strings.TrimSuffix(host, "."))
	if host == "" || host == "localhost" || host == "127.0.0.1" || host == "::1" || host == "example.com" {
		return defaultGoVanityHost
	}
	return host
}

func lookupGoModule(urlPath string) (string, goModuleEntry, bool) {
	trimmed := strings.TrimPrefix(urlPath, "/")
	if trimmed == "" {
		return "", goModuleEntry{}, false
	}
	name, _, _ := strings.Cut(trimmed, "/")
	if name == "" {
		return "", goModuleEntry{}, false
	}
	entry, ok := goModules[strings.ToLower(name)]
	return name, entry, ok
}

func goImportHTML(siteHost, githubUser, name string, entry goModuleEntry) string {
	branch := entry.Branch
	if branch == "" {
		branch = "main"
	}
	importPath := html.EscapeString(siteHost + "/" + name)
	repoURL := html.EscapeString("https://github.com/" + githubUser + "/" + entry.Repo)
	branchEsc := html.EscapeString(branch)

	return fmt.Sprintf(
		`<!DOCTYPE html><html><head>`+
			`<meta name="go-import" content="%s git %s">`+
			`<meta name="go-source" content="%s %s %s/tree/%s{/dir} %s/blob/%s{/dir}/{file}#L{line}">`+
			`<meta http-equiv="refresh" content="0; url=%s">`+
			`<title>%s</title></head><body></body></html>`,
		importPath, repoURL,
		importPath, repoURL, repoURL, branchEsc, repoURL, branchEsc,
		repoURL,
		importPath,
	)
}
