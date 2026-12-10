package main

import (
	"crypto/sha256"
	"encoding/hex"
	"errors"
	"fmt"
	"os"
	"path/filepath"
	"regexp"
	"slices"
	"strings"
	"time"
)

// Issue is the structured view of a single markdown issue file under
// .scratch/<feature>/issues/<NN>-<slug>.md.
//
// The markdown file on disk is always the source of truth. Issue values are
// parsed fresh on each request.
type Issue struct {
	// Path is the issue file path relative to .scratch/, using forward slashes.
	Path string `json:"path"`
	// Feature is the feature directory name (the first segment of Path).
	Feature string `json:"feature"`
	// Num is the leading number prefix before the first hyphen in the filename.
	Num string `json:"num"`
	// Title is the first level-1 heading, with any leading "NN: " prefix removed.
	Title string `json:"title"`
	// Category is the Category header value, such as "bug" or "enhancement".
	Category string `json:"category"`
	// Status is the triage role from the Status header (see Roles).
	Status string `json:"status"`
	// State is "open" or "closed". Missing State headers default to "open".
	State string `json:"state"`
	// Owner is the Owner header value.
	Owner string `json:"owner"`
	// BlockedBy is the Blocked by header value.
	BlockedBy string `json:"blockedBy"`
	// Priority is the Priority header value.
	Priority string `json:"priority"`
	// Estimate is the first inline "**Estimate:**" value found in the body.
	Estimate string `json:"estimate"`
	// Done is the count of checked task list items ("- [x]" or "- [X]").
	Done int `json:"done"`
	// Total is the total count of task list items in the issue body.
	Total int `json:"total"`
	// Summary is the first descriptive paragraph or leading task item, capped at
	// 320 runes.
	Summary string `json:"summary"`
	// LastComment is the final dated line found under "## Comments".
	LastComment string `json:"lastComment"`
	// Modified is the file's last modification date in YYYY-MM-DD format.
	Modified string `json:"modified"`
	// Version is a short hash of the file contents, used to detect edits on disk
	// before applying an Action.
	Version string `json:"version"`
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

// Roles lists the canonical triage roles defined in docs/agents/triage-labels.md.
var Roles = []string{
	"needs-triage",
	"needs-info",
	"ready-for-agent",
	"ready-for-human",
	"wontfix",
}

// version returns a 16-character hex digest of data used to detect concurrent
// file modifications.
func version(data []byte) string {
	sum := sha256.Sum256(data)
	return hex.EncodeToString(sum[:8])
}

// ParseIssue extracts tracker metadata, checklist counts, summary text, and
// the latest comment from the raw markdown content of an issue file.
//
// relPath should be the slash-separated path relative to .scratch/, such as
// "claude-setup/issues/03-starter-skills.md". ParseIssue does not set Modified
// because it operates only on in-memory content.
func ParseIssue(relPath string, content []byte) Issue {
	issue := Issue{Path: relPath, Version: version(content)}
	issue.Feature, _, _ = strings.Cut(relPath, "/")
	base := filepath.Base(relPath)
	if i := strings.IndexByte(base, '-'); i > 0 {
		issue.Num = base[:i]
	}

	inComments, inSource, inHeader := false, false, true
	var summary []string
	summaryDone := false
	for _, line := range strings.Split(string(content), "\n") {
		trimmed := strings.TrimSpace(line)
		switch {
		case strings.HasPrefix(line, "# ") && issue.Title == "":
			issue.Title = numTitleRe.ReplaceAllString(strings.TrimPrefix(line, "# "), "")
			continue
		case strings.HasPrefix(line, "## "):
			inHeader = false
			inComments = trimmed == "## Comments"
			// Source sections record where an issue came from, not the work itself.
			inSource = trimmed == "## Source"
			if len(summary) > 0 {
				summaryDone = true
			}
			continue
		}
		if inComments {
			if m := datedRe.FindStringSubmatch(trimmed); m != nil {
				issue.LastComment = m[1]
			}
			continue
		}
		if m := metaRe.FindStringSubmatch(trimmed); m != nil && inHeader {
			v := strings.TrimSpace(m[2])
			switch m[1] {
			case "Category":
				issue.Category = v
			case "Status":
				issue.Status = v
			case "State":
				issue.State = v
			case "Owner":
				issue.Owner = v
			case "Blocked by":
				issue.BlockedBy = v
			case "Priority":
				issue.Priority = v
			}
			continue
		}
		checkbox := checkboxRe.FindStringSubmatch(line)
		if checkbox != nil {
			issue.Total++
			if checkbox[1] != " " {
				issue.Done++
			}
		}
		if m := estimateRe.FindStringSubmatch(trimmed); m != nil && issue.Estimate == "" {
			issue.Estimate = strings.TrimSpace(m[1])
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
		if checkbox != nil {
			// A leading checkbox is the task itself in imported checklist issues.
			if len(summary) == 0 {
				summary = append(summary, strings.TrimSpace(trimmed[5:]))
				summaryDone = true
			}
			continue
		}
		if strings.HasPrefix(trimmed, "**What to build:**") ||
			strings.HasPrefix(trimmed, "<!--") ||
			strings.HasPrefix(trimmed, "- **") ||
			strings.HasPrefix(trimmed, "|") ||
			metaItemRe.MatchString(trimmed) ||
			metaRe.MatchString(trimmed) {
			continue
		}
		summary = append(summary, trimmed)
	}
	issue.Summary = strings.TrimSpace(strings.TrimPrefix(strings.Join(summary, " "), "**What to do:**"))
	if runes := []rune(issue.Summary); len(runes) > 320 {
		issue.Summary = strings.TrimSpace(string(runes[:320])) + "…"
	}
	if issue.State == "" {
		issue.State = "open"
	}
	return issue
}

// ResolveIssue validates a client-supplied relative path under scratchDir and
// returns its absolute file path.
//
// relPath must match "<feature>/issues/<file>.md", must not contain "..", and
// must point to an existing regular file. Symlinks and directories are rejected.
func ResolveIssue(scratchDir, relPath string) (string, error) {
	if !issuePathRe.MatchString(relPath) || strings.Contains(relPath, "..") {
		return "", errors.New("invalid issue path")
	}
	abs := filepath.Join(scratchDir, filepath.FromSlash(relPath))
	info, err := os.Lstat(abs)
	if err != nil {
		return "", err
	}
	if !info.Mode().IsRegular() {
		return "", errors.New("issue path is not a regular file")
	}
	return abs, nil
}

// LoadIssues reads and parses every issue file matching
// "<scratchDir>/*/issues/*.md", returning the results sorted by path.
func LoadIssues(scratchDir string) ([]Issue, error) {
	paths, err := filepath.Glob(filepath.Join(scratchDir, "*", "issues", "*.md"))
	if err != nil {
		return nil, err
	}
	slices.Sort(paths)
	issues := make([]Issue, 0, len(paths))
	for _, p := range paths {
		content, err := os.ReadFile(p)
		if err != nil {
			return nil, err
		}
		rel, _ := filepath.Rel(scratchDir, p)
		issue := ParseIssue(filepath.ToSlash(rel), content)
		if info, err := os.Stat(p); err == nil {
			issue.Modified = info.ModTime().Format("2006-01-02")
		}
		issues = append(issues, issue)
	}
	return issues, nil
}

// SetField replaces the first "Key: ..." line in text with "key: value".
//
// If no matching line exists, SetField inserts the new field right after the
// first existing State, Status, or Category line (checked in that order), or
// after the level-1 title heading, or at the top of the document.
func SetField(text, key, value string) string {
	line := key + ": " + value
	re := regexp.MustCompile(`(?m)^` + regexp.QuoteMeta(key) + `:.*$`)
	if loc := re.FindStringIndex(text); loc != nil {
		return text[:loc[0]] + line + text[loc[1]:]
	}
	for _, anchor := range []string{"State", "Status", "Category"} {
		anchorRe := regexp.MustCompile(`(?m)^` + anchor + `:.*$`)
		if loc := anchorRe.FindStringIndex(text); loc != nil {
			return text[:loc[1]] + "\n" + line + text[loc[1]:]
		}
	}
	if loc := regexp.MustCompile(`(?m)^# .*$`).FindStringIndex(text); loc != nil {
		return text[:loc[1]] + "\n\n" + line + text[loc[1]:]
	}
	return line + "\n" + text
}

// AppendComment adds a dated entry ("YYYY-MM-DD: message") to the end of text
// under the "## Comments" heading, creating that section if it is missing.
func AppendComment(text string, date time.Time, message string) string {
	text = strings.TrimRight(text, "\n")
	if !commentsRe.MatchString(text) {
		text += "\n\n## Comments"
	}
	return text + "\n\n" + date.Format("2006-01-02") + ": " + message + "\n"
}

// Action describes a single edit requested against an issue file.
type Action struct {
	// Path is the issue path relative to .scratch/.
	Path string `json:"path"`
	// Version is the Issue.Version observed by the client when it loaded the file.
	Version string `json:"version"`
	// Kind selects the edit to perform: "status", "close", "wontfix", "reopen",
	// or "comment".
	Kind string `json:"kind"`
	// Value holds the target role when Kind is "status".
	Value string `json:"value"`
	// Note is an optional explanation appended to the comment line, or the
	// required comment text when Kind is "comment".
	Note string `json:"note"`
}

// ApplyAction applies action to the markdown text of an issue and appends a
// dated comment recording the change.
//
// Supported values for action.Kind are:
//   - "status": sets Status to action.Value, which must be a role in Roles
//     other than "wontfix" (use "wontfix" to close as wontfix).
//   - "close": sets State to "closed".
//   - "wontfix": sets Status to "wontfix" and State to "closed".
//   - "reopen": sets State to "open".
//   - "comment": appends action.Note as a comment (returns an error if empty).
//
// Whitespace and line breaks in action.Note are collapsed to single spaces so
// each comment stays on one line.
func ApplyAction(text string, action Action, date time.Time) (string, error) {
	note := strings.Join(strings.Fields(action.Note), " ")
	var message string
	switch action.Kind {
	case "status":
		if !slices.Contains(Roles, action.Value) || action.Value == "wontfix" {
			return "", fmt.Errorf("unknown role %q", action.Value)
		}
		text = SetField(text, "Status", action.Value)
		message = "Status set to " + action.Value + "."
	case "close":
		text = SetField(text, "State", "closed")
		message = "Closed."
	case "wontfix":
		text = SetField(text, "Status", "wontfix")
		text = SetField(text, "State", "closed")
		message = "Closed as wontfix."
	case "reopen":
		text = SetField(text, "State", "open")
		message = "Reopened."
	case "comment":
		if note == "" {
			return "", errors.New("a comment needs a note")
		}
		return AppendComment(text, date, note), nil
	default:
		return "", fmt.Errorf("unknown action %q", action.Kind)
	}
	if note != "" {
		message += " " + note
	}
	return AppendComment(text, date, message), nil
}

// writeAtomic replaces path with data by writing to a temporary file in the
// same directory, copying the original file permissions, and renaming it into
// place.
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
