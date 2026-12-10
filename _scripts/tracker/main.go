// Command tracker serves a local web interface for the markdown issue tracker
// stored in .scratch/ and applies triage edits directly to issue files.
//
// Usage:
//
//	tracker [-addr host:port] [-root dir] [-open browser]
//
// The server binds only to loopback addresses and checks every request for a
// loopback Host header. Non-GET requests must also include the header
// "X-Tracker-Request: 1" so other web pages cannot trigger edits.
//
// HTTP endpoints:
//   - GET / serves the embedded single-page interface.
//   - GET /api/issues returns all parsed issues and the allowed triage roles.
//   - GET /api/issue?path=<rel> returns the raw markdown of one issue file.
//   - POST /api/action applies an Action to an issue file and returns the
//     updated Issue as JSON.
package main

import (
	_ "embed"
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
var indexHTML []byte

// server handles HTTP requests for a single .scratch directory.
type server struct {
	scratchDir string
	mu         sync.Mutex // serializes edits to issue files
}

func main() {
	addr := flag.String("addr", "127.0.0.1:8765", "listen address (must be a loopback address)")
	root := flag.String("root", "", "repository root containing .scratch/ (default: search upward from the working directory)")
	browser := flag.String("open", "", `open the page in a new window of this macOS browser once listening: "Safari", or a Chromium browser such as "Google Chrome"`)
	flag.Parse()

	scratchDir, err := findScratch(*root)
	if err != nil {
		log.Fatal(err)
	}
	host, _, err := net.SplitHostPort(*addr)
	if err != nil {
		log.Fatal(err)
	}
	if !isLoopbackHost(host) {
		log.Fatalf("refusing non-loopback address %s: the tracker edits files without authentication", *addr)
	}

	s := &server{scratchDir: scratchDir}
	mux := http.NewServeMux()
	mux.HandleFunc("GET /{$}", s.handleIndex)
	mux.HandleFunc("GET /api/issues", s.handleList)
	mux.HandleFunc("GET /api/issue", s.handleRaw)
	mux.HandleFunc("POST /api/action", s.handleAction)

	ln, err := net.Listen("tcp", *addr)
	if err != nil {
		log.Fatal(err)
	}
	pageURL := fmt.Sprintf("http://%s/", ln.Addr())
	fmt.Printf("Tracker for %s\nOpen %s\n", scratchDir, pageURL)
	if *browser != "" {
		if err := openWindow(*browser, pageURL); err != nil {
			log.Printf("could not open %s: %v", *browser, err)
		}
	}
	log.Fatal(http.Serve(ln, localOnly(mux)))
}

// safariNewWindow opens the URL passed in argv[1] in a new window of a running
// Safari process, or prints "not running" if Safari is closed. Passing the URL
// as an argument avoids interpolating untrusted text into the script.
const safariNewWindow = `on run argv
	if application "Safari" is not running then return "not running"
	tell application "Safari"
		make new document with properties {URL:item 1 of argv}
		activate
	end tell
end run`

// openWindow opens pageURL in a new browser window on macOS.
//
// Safari has no command-line flag for opening a new window, so a running Safari
// is controlled through AppleScript and a closed one is launched directly with
// the URL. Other browsers are assumed to accept Chromium's --new-window flag.
func openWindow(browser, pageURL string) error {
	if browser != "Safari" {
		return exec.Command("open", "-na", browser, "--args", "--new-window", pageURL).Run()
	}
	out, err := exec.Command("osascript", "-e", safariNewWindow, pageURL).Output()
	if err != nil {
		return err
	}
	if strings.TrimSpace(string(out)) == "not running" {
		return exec.Command("open", "-a", "Safari", pageURL).Run()
	}
	return nil
}

// findScratch locates the absolute path of the .scratch directory.
//
// When root is non-empty, it checks root/.scratch directly. Otherwise it walks
// upward from the current working directory until it finds a .scratch directory.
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

// isLoopbackHost reports whether host is "localhost" or a loopback IP address.
func isLoopbackHost(host string) bool {
	ip := net.ParseIP(strings.Trim(host, "[]"))
	return host == "localhost" || (ip != nil && ip.IsLoopback())
}

// localOnly wraps next with local-only request guards and standard headers.
//
// It rejects requests with a non-loopback Host header to prevent attacks where
// another domain resolves to 127.0.0.1. It also requires "X-Tracker-Request: 1"
// on non-GET requests so third-party web pages cannot send write requests from
// a browser.
func localOnly(next http.Handler) http.Handler {
	return http.HandlerFunc(func(w http.ResponseWriter, r *http.Request) {
		host, _, err := net.SplitHostPort(r.Host)
		if err != nil {
			host = r.Host
		}
		if !isLoopbackHost(host) {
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

// handleIndex serves the embedded HTML page with a Content-Security-Policy that
// limits resources to this server and inline styles and scripts.
func (s *server) handleIndex(w http.ResponseWriter, r *http.Request) {
	w.Header().Set("Content-Type", "text/html; charset=utf-8")
	w.Header().Set("Content-Security-Policy", "default-src 'self'; script-src 'unsafe-inline'; style-src 'unsafe-inline'")
	w.Write(indexHTML)
}

// handleList reads all issue files from disk and writes them along with Roles
// as a JSON object.
func (s *server) handleList(w http.ResponseWriter, r *http.Request) {
	issues, err := LoadIssues(s.scratchDir)
	if err != nil {
		http.Error(w, err.Error(), http.StatusInternalServerError)
		return
	}
	writeJSON(w, map[string]any{"issues": issues, "roles": Roles})
}

// handleRaw serves the raw markdown content of the issue file named by the
// "path" query parameter.
func (s *server) handleRaw(w http.ResponseWriter, r *http.Request) {
	abs, err := ResolveIssue(s.scratchDir, r.URL.Query().Get("path"))
	if err != nil {
		http.Error(w, err.Error(), http.StatusNotFound)
		return
	}
	content, err := os.ReadFile(abs)
	if err != nil {
		http.Error(w, err.Error(), http.StatusInternalServerError)
		return
	}
	w.Header().Set("Content-Type", "text/plain; charset=utf-8")
	w.Write(content)
}

// handleAction decodes an Action from the request body, checks that the target
// file still matches the client's Version, writes the updated markdown
// atomically, and returns the updated Issue as JSON.
func (s *server) handleAction(w http.ResponseWriter, r *http.Request) {
	var action Action
	if err := json.NewDecoder(io.LimitReader(r.Body, 64<<10)).Decode(&action); err != nil {
		http.Error(w, "invalid JSON", http.StatusBadRequest)
		return
	}
	abs, err := ResolveIssue(s.scratchDir, action.Path)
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
	if action.Version != version(before) {
		http.Error(w, "the issue changed on disk since the page loaded; reload and try again", http.StatusConflict)
		return
	}
	after, err := ApplyAction(string(before), action, time.Now())
	if err != nil {
		http.Error(w, err.Error(), http.StatusBadRequest)
		return
	}
	if err := writeAtomic(abs, []byte(after)); err != nil {
		http.Error(w, err.Error(), http.StatusInternalServerError)
		return
	}
	log.Printf("%s %s %s", action.Kind, action.Value, action.Path)
	writeJSON(w, ParseIssue(action.Path, []byte(after)))
}

// writeJSON encodes v as JSON with a 200 OK status.
func writeJSON(w http.ResponseWriter, v any) {
	w.Header().Set("Content-Type", "application/json")
	json.NewEncoder(w).Encode(v)
}
