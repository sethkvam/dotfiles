package main

import (
	"crypto/sha256"
	"encoding/hex"
	"errors"
	"fmt"
	"os"
	"path/filepath"
	"regexp"
	"sort"
	"strings"
	"time"
)

// Issue is the tracker view of one .scratch/<feature>/issues/<NN>-<slug>.md file.
// The markdown file stays canonical; this struct is derived on every request.
type Issue struct {
	Path        string `json:"path"` // relative to .scratch/
	Feature     string `json:"feature"`
	Num         string `json:"num"`
	Title       string `json:"title"`
	Category    string `json:"category"`
	Status      string `json:"status"`
	State       string `json:"state"`
	Owner       string `json:"owner"`
	BlockedBy   string `json:"blockedBy"`
	Priority    string `json:"priority"`
	Estimate    string `json:"estimate"`
	Done        int    `json:"done"`
	Total       int    `json:"total"`
	Summary     string `json:"summary"`
	LastComment string `json:"lastComment"`
	Modified    string `json:"modified"`
	Version     string `json:"version"` // content hash for optimistic concurrency
}

var (
	issuePathRe = regexp.MustCompile(`^[A-Za-z0-9._-]+/issues/[A-Za-z0-9._-]+\.md$`)
	metaRe      = regexp.MustCompile(`^([A-Z][A-Za-z ]{1,20}):\s*(.*)$`)
	metaItemRe  = regexp.MustCompile(`^- [A-Z][A-Za-z ]{1,20}:`)
	checkboxRe  = regexp.MustCompile(`^\s*- \[([ xX])\]`)
	estimateRe  = regexp.MustCompile(`\*\*Estimate:\*\*\s*(.+)$`)
	datedRe     = regexp.MustCompile(`^(?:### )?(\d{4}-\d{2}-\d{2}.*)$`)
	numTitleRe  = regexp.MustCompile(`^\d+:\s*`)
	commentsRe  = regexp.MustCompile(`(?m)^## Comments\s*$`)
)

// Roles are the canonical triage roles from docs/agents/triage-labels.md.
var Roles = []string{"needs-triage", "needs-info", "ready-for-agent", "ready-for-human", "wontfix"}

func version(b []byte) string {
	h := sha256.Sum256(b)
	return hex.EncodeToString(h[:8])
}

// ParseIssue derives the tracker fields from an issue file's markdown.
func ParseIssue(rel string, text []byte) Issue {
	is := Issue{Path: rel, Version: version(text)}
	is.Feature = strings.SplitN(rel, "/", 2)[0]
	base := filepath.Base(rel)
	if i := strings.IndexByte(base, '-'); i > 0 {
		is.Num = base[:i]
	}

	inComments, inSource, inHeader := false, false, true
	var summary []string
	summaryDone := false
	for _, line := range strings.Split(string(text), "\n") {
		trimmed := strings.TrimSpace(line)
		switch {
		case strings.HasPrefix(line, "# ") && is.Title == "":
			is.Title = numTitleRe.ReplaceAllString(strings.TrimPrefix(line, "# "), "")
			continue
		case strings.HasPrefix(line, "## "):
			inHeader = false
			inComments = strings.TrimSpace(line) == "## Comments"
			// Provenance sections never describe the work itself.
			inSource = strings.TrimSpace(line) == "## Source"
			if len(summary) > 0 {
				summaryDone = true
			}
			continue
		}
		if inComments {
			if m := datedRe.FindStringSubmatch(trimmed); m != nil {
				is.LastComment = m[1]
			}
			continue
		}
		if m := metaRe.FindStringSubmatch(trimmed); m != nil && inHeader {
			v := strings.TrimSpace(m[2])
			switch m[1] {
			case "Category":
				is.Category = v
			case "Status":
				is.Status = v
			case "State":
				is.State = v
			case "Owner":
				is.Owner = v
			case "Blocked by":
				is.BlockedBy = v
			case "Priority":
				is.Priority = v
			}
			continue
		}
		if m := checkboxRe.FindStringSubmatch(line); m != nil {
			is.Total++
			if m[1] != " " {
				is.Done++
			}
		}
		if m := estimateRe.FindStringSubmatch(trimmed); m != nil && is.Estimate == "" {
			is.Estimate = strings.TrimSpace(m[1])
		}
		if summaryDone || inSource {
			continue
		}
		if trimmed == "" {
			if len(summary) > 0 {
				summaryDone = true
			}
			continue
		}
		// A leading checkbox is the task itself in imported checklist issues.
		if checkboxRe.MatchString(trimmed) && len(summary) == 0 {
			summary = append(summary, strings.TrimSpace(trimmed[5:]))
			summaryDone = true
			continue
		}
		if skipSummaryLine(trimmed) {
			continue
		}
		summary = append(summary, trimmed)
	}
	is.Summary = truncate(strings.Join(summary, " "), 320)
	if is.State == "" {
		is.State = "open"
	}
	return is
}

func skipSummaryLine(s string) bool {
	return strings.HasPrefix(s, "**What to build:**") ||
		strings.HasPrefix(s, "<!--") ||
		strings.HasPrefix(s, "- **") ||
		strings.HasPrefix(s, "|") ||
		metaItemRe.MatchString(s) ||
		checkboxRe.MatchString(s) ||
		metaRe.MatchString(s)
}

func truncate(s string, n int) string {
	s = strings.TrimPrefix(strings.TrimPrefix(s, "**What to do:**"), " ")
	r := []rune(s)
	if len(r) <= n {
		return s
	}
	return strings.TrimSpace(string(r[:n])) + "…"
}

// ResolveIssue validates a client-supplied path and returns its absolute location.
func ResolveIssue(scratch, rel string) (string, error) {
	if !issuePathRe.MatchString(rel) || strings.Contains(rel, "..") {
		return "", errors.New("invalid issue path")
	}
	abs := filepath.Join(scratch, filepath.FromSlash(rel))
	info, err := os.Lstat(abs)
	if err != nil {
		return "", err
	}
	if !info.Mode().IsRegular() {
		return "", errors.New("issue path is not a regular file")
	}
	return abs, nil
}

// LoadIssues reads every issue file under scratch, sorted by path.
func LoadIssues(scratch string) ([]Issue, error) {
	paths, err := filepath.Glob(filepath.Join(scratch, "*", "issues", "*.md"))
	if err != nil {
		return nil, err
	}
	sort.Strings(paths)
	issues := make([]Issue, 0, len(paths))
	for _, p := range paths {
		b, err := os.ReadFile(p)
		if err != nil {
			return nil, err
		}
		rel, _ := filepath.Rel(scratch, p)
		is := ParseIssue(filepath.ToSlash(rel), b)
		if info, err := os.Stat(p); err == nil {
			is.Modified = info.ModTime().Format("2006-01-02")
		}
		issues = append(issues, is)
	}
	return issues, nil
}

// SetField replaces the first "Key: value" line, or inserts one after the
// nearest existing header field (or the title) when it is missing.
func SetField(text, key, value string) string {
	re := regexp.MustCompile(`(?m)^` + regexp.QuoteMeta(key) + `:.*$`)
	if loc := re.FindStringIndex(text); loc != nil {
		return text[:loc[0]] + key + ": " + value + text[loc[1]:]
	}
	for _, anchor := range []string{"State", "Status", "Category"} {
		are := regexp.MustCompile(`(?m)^` + anchor + `:.*$`)
		if loc := are.FindStringIndex(text); loc != nil {
			return text[:loc[1]] + "\n" + key + ": " + value + text[loc[1]:]
		}
	}
	if loc := regexp.MustCompile(`(?m)^# .*$`).FindStringIndex(text); loc != nil {
		return text[:loc[1]] + "\n\n" + key + ": " + value + text[loc[1]:]
	}
	return key + ": " + value + "\n" + text
}

// AppendComment adds a dated entry at the end of the ## Comments section,
// creating the section when the file has none.
func AppendComment(text string, day time.Time, msg string) string {
	text = strings.TrimRight(text, "\n")
	if !commentsRe.MatchString(text) {
		text += "\n\n## Comments"
	}
	return text + "\n\n" + day.Format("2006-01-02") + ": " + msg + "\n"
}

// Action is a direct edit requested from the browser.
type Action struct {
	Path    string `json:"path"`
	Version string `json:"version"`
	Kind    string `json:"kind"`  // status | close | wontfix | reopen | comment
	Value   string `json:"value"` // role for kind=status
	Note    string `json:"note"`
}

// ApplyAction returns the edited markdown for a, recording a dated comment.
func ApplyAction(text string, a Action, day time.Time) (string, error) {
	note := strings.Join(strings.Fields(a.Note), " ")
	var msg string
	switch a.Kind {
	case "status":
		if !validRole(a.Value) || a.Value == "wontfix" {
			return "", fmt.Errorf("unknown role %q", a.Value)
		}
		text = SetField(text, "Status", a.Value)
		msg = "Status set to " + a.Value + "."
	case "close":
		text = SetField(text, "State", "closed")
		msg = "Closed."
	case "wontfix":
		text = SetField(text, "Status", "wontfix")
		text = SetField(text, "State", "closed")
		msg = "Closed as wontfix."
	case "reopen":
		text = SetField(text, "State", "open")
		msg = "Reopened."
	case "comment":
		if note == "" {
			return "", errors.New("a comment needs a note")
		}
		return AppendComment(text, day, note), nil
	default:
		return "", fmt.Errorf("unknown action %q", a.Kind)
	}
	if note != "" {
		msg += " " + note
	}
	return AppendComment(text, day, msg), nil
}

func validRole(r string) bool {
	for _, v := range Roles {
		if v == r {
			return true
		}
	}
	return false
}

// writeAtomic replaces path with data while keeping its permissions.
func writeAtomic(path string, data []byte) error {
	info, err := os.Stat(path)
	if err != nil {
		return err
	}
	tmp, err := os.CreateTemp(filepath.Dir(path), ".tracker-*")
	if err != nil {
		return err
	}
	defer os.Remove(tmp.Name())
	if _, err := tmp.Write(data); err != nil {
		tmp.Close()
		return err
	}
	if err := tmp.Chmod(info.Mode().Perm()); err != nil {
		tmp.Close()
		return err
	}
	if err := tmp.Close(); err != nil {
		return err
	}
	return os.Rename(tmp.Name(), path)
}
