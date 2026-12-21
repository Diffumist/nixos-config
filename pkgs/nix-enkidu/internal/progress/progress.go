package progress

import (
	"fmt"
	"io"
	"os"
	"slices"
	"strings"
	"sync"
)

const (
	barWidth         = 20
	maxActivePreview = 2
	maxActiveChars   = 44
)

type Tracker struct {
	mu     sync.Mutex
	w      io.Writer
	isTTY  bool
	label  string
	total  int
	done   int
	active map[string]string
}

func New(w io.Writer, label string, total int) *Tracker {
	return &Tracker{
		w:      w,
		isTTY:  detectTTY(w),
		label:  label,
		total:  total,
		active: make(map[string]string),
	}
}

func detectTTY(w io.Writer) bool {
	if os.Getenv("TERM") == "dumb" {
		return false
	}
	f, ok := w.(*os.File)
	if !ok {
		return false
	}
	fi, err := f.Stat()
	if err != nil {
		return false
	}
	return (fi.Mode() & os.ModeCharDevice) != 0
}

func (t *Tracker) Start(name, stage string) {
	if t == nil {
		return
	}
	t.mu.Lock()
	defer t.mu.Unlock()
	t.active[name] = stage
	t.renderLocked()
}

func (t *Tracker) Stage(name, stage string) {
	if t == nil {
		return
	}
	t.mu.Lock()
	defer t.mu.Unlock()
	t.active[name] = stage
	t.renderLocked()
}

func (t *Tracker) Done(name, nonTTYDetail string) {
	if t == nil {
		return
	}
	t.mu.Lock()
	defer t.mu.Unlock()
	delete(t.active, name)
	t.done++
	if t.isTTY {
		t.renderLocked()
		return
	}
	if nonTTYDetail != "" {
		fmt.Fprintf(t.w, "[%d/%d] %s: %s\n", t.done, t.total, name, nonTTYDetail)
	}
}

func (t *Tracker) Finish() {
	if t == nil {
		return
	}
	t.mu.Lock()
	defer t.mu.Unlock()
	if t.isTTY {
		fmt.Fprint(t.w, "\r\033[2K")
	}
}

func (t *Tracker) renderLocked() {
	if !t.isTTY || t.total <= 0 {
		return
	}
	line := FormatLine(t.label, t.done, t.total, formatActive(t.active))
	fmt.Fprintf(t.w, "\r\033[2K%s", line)
}

func FormatLine(label string, done, total int, activeSummary string) string {
	if total <= 0 {
		return ""
	}
	clamped := min(max(done, 0), total)
	filled := (clamped * barWidth) / total
	pct := (clamped * 100) / total
	bar := strings.Repeat("█", filled) + strings.Repeat("░", barWidth-filled)
	base := fmt.Sprintf("%s [%s] %d/%d (%d%%)", label, bar, clamped, total, pct)
	if activeSummary == "" {
		return base
	}
	return base + "  " + activeSummary
}

func formatActive(active map[string]string) string {
	if len(active) == 0 {
		return ""
	}
	names := make([]string, 0, len(active))
	for name := range active {
		names = append(names, name)
	}
	slices.Sort(names)

	shown := min(len(names), maxActivePreview)
	parts := make([]string, 0, shown)
	for _, name := range names[:shown] {
		if stage := active[name]; stage != "" {
			parts = append(parts, name+" ("+stage+")")
		} else {
			parts = append(parts, name)
		}
	}
	summary := strings.Join(parts, ", ")
	if extra := len(names) - shown; extra > 0 {
		summary += fmt.Sprintf(" +%d", extra)
	}
	if len(summary) > maxActiveChars {
		return summary[:maxActiveChars-3] + "..."
	}
	return summary
}
