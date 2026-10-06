// Command tracker serves a local browser view of the Local Markdown issue
// tracker in .scratch/ and applies triage edits directly to the issue files.
package main

import (
	"embed"
	"encoding/json"
	"errors"
	"flag"
	"fmt"
	"io"
	"log"
	"net"
	"net/http"
	"os"
	"os/exec"
	"path/filepath"
	"strings"
	"sync"
	"time"
)

//go:embed index.html
var static embed.FS

type server struct {
	scratch string
	mu      sync.Mutex // serializes read-modify-write on issue files
}

func main() {
	addr := flag.String("addr", "127.0.0.1:8765", "listen address (keep it on loopback)")
	root := flag.String("root", "", "repository root containing .scratch/ (default: search upward from the working directory)")
	browser := flag.String("open", "", `open the page in a new window of this macOS browser once listening: "Safari", or a Chromium browser such as "Google Chrome"`)
	flag.Parse()

	scratch, err := findScratch(*root)
	if err != nil {
		log.Fatal(err)
	}
	host, _, err := net.SplitHostPort(*addr)
	if err != nil {
		log.Fatal(err)
	}
	if ip := net.ParseIP(host); host != "localhost" && (ip == nil || !ip.IsLoopback()) {
		log.Fatalf("refusing non-loopback address %s: the tracker edits files without authentication", *addr)
	}

	s := &server{scratch: scratch}
	mux := http.NewServeMux()
	mux.HandleFunc("GET /{$}", s.index)
	mux.HandleFunc("GET /api/issues", s.list)
	mux.HandleFunc("GET /api/issue", s.raw)
	mux.HandleFunc("POST /api/action", s.action)

	ln, err := net.Listen("tcp", *addr)
	if err != nil {
		log.Fatal(err)
	}
	url := fmt.Sprintf("http://%s/", ln.Addr())
	fmt.Printf("Tracker for %s\nOpen %s\n", scratch, url)
	if *browser != "" {
		if err := openWindow(*browser, url); err != nil {
			log.Printf("could not open %s: %v", *browser, err)
		}
	}
	log.Fatal(http.Serve(ln, localOnly(mux)))
}

// safariNewWindow opens argv's URL as a new window in a running Safari.
// The URL is passed as an argument, never spliced into the script.
var safariNewWindow = []string{
	"on run argv",
	`if application "Safari" is not running then return "not running"`,
	`tell application "Safari"`,
	"make new document with properties {URL:item 1 of argv}",
	"activate",
	"end tell",
	`return "opened"`,
	"end run",
}

// openWindow opens url in a new browser window. Safari has no new-window
// flag, so a running Safari is driven through AppleScript and a stopped one
// is launched with the URL as its first window; Chromium browsers take
// --new-window.
func openWindow(browser, url string) error {
	if browser != "Safari" {
		return exec.Command("open", "-na", browser, "--args", "--new-window", url).Run()
	}
	var args []string
	for _, line := range safariNewWindow {
		args = append(args, "-e", line)
	}
	out, err := exec.Command("osascript", append(args, url)...).Output()
	if err != nil {
		return err
	}
	if strings.TrimSpace(string(out)) == "not running" {
		return exec.Command("open", "-a", "Safari", url).Run()
	}
	return nil
}

func findScratch(root string) (string, error) {
	if root != "" {
		dir := filepath.Join(root, ".scratch")
		if info, err := os.Stat(dir); err != nil || !info.IsDir() {
			return "", fmt.Errorf("no .scratch directory in %s", root)
		}
		return filepath.Abs(dir)
	}
	dir, err := os.Getwd()
	if err != nil {
		return "", err
	}
	for {
		candidate := filepath.Join(dir, ".scratch")
		if info, err := os.Stat(candidate); err == nil && info.IsDir() {
			return candidate, nil
		}
		parent := filepath.Dir(dir)
		if parent == dir {
			return "", errors.New("no .scratch directory found; run inside the repository or pass -root")
		}
		dir = parent
	}
}

// localOnly rejects requests whose Host is not loopback (DNS rebinding) and
// cross-site writes: browsers cannot send the custom header without a CORS
// preflight, which this server never approves.
func localOnly(next http.Handler) http.Handler {
	return http.HandlerFunc(func(w http.ResponseWriter, r *http.Request) {
		host, _, err := net.SplitHostPort(r.Host)
		if err != nil {
			host = r.Host
		}
		if ip := net.ParseIP(strings.Trim(host, "[]")); host != "localhost" && (ip == nil || !ip.IsLoopback()) {
			http.Error(w, "forbidden host", http.StatusForbidden)
			return
		}
		if r.Method != http.MethodGet && r.Header.Get("X-Tracker-Request") != "1" {
			http.Error(w, "missing X-Tracker-Request header", http.StatusForbidden)
			return
		}
		w.Header().Set("Cache-Control", "no-store")
		w.Header().Set("X-Content-Type-Options", "nosniff")
		next.ServeHTTP(w, r)
	})
}

func (s *server) index(w http.ResponseWriter, r *http.Request) {
	b, _ := static.ReadFile("index.html")
	w.Header().Set("Content-Type", "text/html; charset=utf-8")
	w.Header().Set("Content-Security-Policy", "default-src 'self'; script-src 'unsafe-inline'; style-src 'unsafe-inline'")
	w.Write(b)
}

func (s *server) list(w http.ResponseWriter, r *http.Request) {
	issues, err := LoadIssues(s.scratch)
	if err != nil {
		http.Error(w, err.Error(), http.StatusInternalServerError)
		return
	}
	writeJSON(w, http.StatusOK, map[string]any{"issues": issues, "roles": Roles})
}

func (s *server) raw(w http.ResponseWriter, r *http.Request) {
	abs, err := ResolveIssue(s.scratch, r.URL.Query().Get("path"))
	if err != nil {
		http.Error(w, err.Error(), http.StatusNotFound)
		return
	}
	b, err := os.ReadFile(abs)
	if err != nil {
		http.Error(w, err.Error(), http.StatusInternalServerError)
		return
	}
	w.Header().Set("Content-Type", "text/plain; charset=utf-8")
	w.Write(b)
}

func (s *server) action(w http.ResponseWriter, r *http.Request) {
	var a Action
	if err := json.NewDecoder(io.LimitReader(r.Body, 64<<10)).Decode(&a); err != nil {
		http.Error(w, "invalid JSON", http.StatusBadRequest)
		return
	}
	abs, err := ResolveIssue(s.scratch, a.Path)
	if err != nil {
		http.Error(w, err.Error(), http.StatusNotFound)
		return
	}

	s.mu.Lock()
	defer s.mu.Unlock()
	before, err := os.ReadFile(abs)
	if err != nil {
		http.Error(w, err.Error(), http.StatusInternalServerError)
		return
	}
	if a.Version != version(before) {
		http.Error(w, "the issue changed on disk since the page loaded; reload and try again", http.StatusConflict)
		return
	}
	after, err := ApplyAction(string(before), a, time.Now())
	if err != nil {
		http.Error(w, err.Error(), http.StatusBadRequest)
		return
	}
	if err := writeAtomic(abs, []byte(after)); err != nil {
		http.Error(w, err.Error(), http.StatusInternalServerError)
		return
	}
	log.Printf("%s %s %s", a.Kind, a.Value, a.Path)
	writeJSON(w, http.StatusOK, ParseIssue(a.Path, []byte(after)))
}

func writeJSON(w http.ResponseWriter, code int, v any) {
	w.Header().Set("Content-Type", "application/json")
	w.WriteHeader(code)
	json.NewEncoder(w).Encode(v)
}
