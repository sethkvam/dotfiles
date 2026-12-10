package main

import (
	"net/http"
	"net/http/httptest"
	"os"
	"path/filepath"
	"strings"
	"testing"
	"time"
)

const fixture = `# 03: Expose five starter skills

Category: enhancement
Status: needs-triage
State: open
Owner: sethkvam/dotfiles
Blocked by: None recorded; confirm during triage.

**What to build:** Expose five starter skills.

## Imported scope and acceptance criteria

- **Estimate:** 10–15 minutes

- [ ] Create individual links.
- [x] Experiment with a catalog.

## Comments

2026-10-05: Repository side done.
`

var day = time.Date(2026, 10, 6, 12, 0, 0, 0, time.UTC)

func TestParseIssue(t *testing.T) {
	issue := ParseIssue("claude-setup/issues/03-starter-skills.md", []byte(fixture))
	want := Issue{Feature: "claude-setup", Num: "03", Title: "Expose five starter skills", Status: "needs-triage",
		State: "open", Estimate: "10–15 minutes", Done: 1, Total: 2, LastComment: "2026-10-05: Repository side done.",
		Summary: "Create individual links."}
	got := issue
	got.Path, got.Version, got.Category, got.Owner, got.BlockedBy = "", "", "", "", ""
	if got != want {
		t.Fatalf("ParseIssue:\n got %+v\nwant %+v", got, want)
	}
}

func TestApplyActionEditsHeaderAndComments(t *testing.T) {
	out, err := ApplyAction(fixture, Action{Kind: "wontfix", Note: "Superseded\nby 07."}, day)
	if err != nil {
		t.Fatal(err)
	}
	for _, want := range []string{"\nStatus: wontfix\n", "\nState: closed\n",
		"2026-10-05: Repository side done.\n\n2026-10-06: Closed as wontfix. Superseded by 07.\n"} {
		if !strings.Contains(out, want) {
			t.Errorf("missing %q in:\n%s", want, out)
		}
	}
	if strings.Count(out, "## Comments") != 1 {
		t.Errorf("comments section duplicated:\n%s", out)
	}
}

func TestApplyActionAddsMissingFieldsAndSection(t *testing.T) {
	out, err := ApplyAction("# 01: voice mode\n\nCategory: enhancement\n\nBody.\n", Action{Kind: "status", Value: "needs-info"}, day)
	if err != nil {
		t.Fatal(err)
	}
	want := "# 01: voice mode\n\nCategory: enhancement\nStatus: needs-info\n\nBody.\n\n## Comments\n\n2026-10-06: Status set to needs-info.\n"
	if out != want {
		t.Fatalf("got:\n%q\nwant:\n%q", out, want)
	}
	if _, err := ApplyAction(fixture, Action{Kind: "status", Value: "done"}, day); err == nil {
		t.Error("accepted an unknown role")
	}
	if _, err := ApplyAction(fixture, Action{Kind: "comment"}, day); err == nil {
		t.Error("accepted an empty comment")
	}
}

func TestResolveIssueRejectsEscapes(t *testing.T) {
	scratch := t.TempDir()
	os.MkdirAll(filepath.Join(scratch, "f", "issues"), 0o755)
	os.WriteFile(filepath.Join(scratch, "f", "issues", "01-a.md"), []byte(fixture), 0o644)
	if _, err := ResolveIssue(scratch, "f/issues/01-a.md"); err != nil {
		t.Fatalf("valid path rejected: %v", err)
	}
	for _, bad := range []string{"../f/issues/01-a.md", "f/issues/../../x.md", "/etc/issues/x.md", "f/spec.md", "f/issues/01-a.txt"} {
		if _, err := ResolveIssue(scratch, bad); err == nil {
			t.Errorf("accepted %q", bad)
		}
	}
}

func TestActionEndpoint(t *testing.T) {
	scratch := t.TempDir()
	os.MkdirAll(filepath.Join(scratch, "f", "issues"), 0o755)
	file := filepath.Join(scratch, "f", "issues", "01-a.md")
	os.WriteFile(file, []byte(fixture), 0o640)
	s := &server{scratchDir: scratch}
	mux := http.NewServeMux()
	mux.HandleFunc("POST /api/action", s.handleAction)
	h := localOnly(mux)

	post := func(host, header, body string) int {
		req := httptest.NewRequest("POST", "http://"+host+"/api/action", strings.NewReader(body))
		if header != "" {
			req.Header.Set("X-Tracker-Request", header)
		}
		rec := httptest.NewRecorder()
		h.ServeHTTP(rec, req)
		return rec.Code
	}
	body := `{"path":"f/issues/01-a.md","version":"` + version([]byte(fixture)) + `","kind":"close"}`

	if code := post("evil.example:8765", "1", body); code != http.StatusForbidden {
		t.Errorf("non-loopback Host: got %d", code)
	}
	if code := post("127.0.0.1:8765", "", body); code != http.StatusForbidden {
		t.Errorf("missing header: got %d", code)
	}
	if code := post("127.0.0.1:8765", "1", body); code != http.StatusOK {
		t.Fatalf("valid request: got %d", code)
	}
	if code := post("localhost:8765", "1", body); code != http.StatusConflict {
		t.Errorf("stale version: got %d", code)
	}
	b, _ := os.ReadFile(file)
	info, _ := os.Stat(file)
	if !strings.Contains(string(b), "State: closed") || info.Mode().Perm() != 0o640 {
		t.Errorf("file not updated in place: mode %v\n%s", info.Mode().Perm(), b)
	}
}
