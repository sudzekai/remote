package main

import (
	"bufio"
	"encoding/json"
	"fmt"
	"io"
	"log"
	"os"
	"os/exec"
	"path/filepath"
	"regexp"
	"runtime"
	"runtime/debug"
	"slices"
	"strings"
	"sync"
	"time"
)

const crashDir = "reports"

var crashName = regexp.MustCompile("^api-[0-9]{19}\\.json$")
var reportLock sync.Mutex

type snapshot struct {
	At         time.Time
	RSSMiB     float64
	HeapBytes  uint64
	Goroutines int
	Events     []string
}
type incident struct {
	Version, Environment, Failure string
	Time                          time.Time
	Resources                     snapshot
	Stack                         []string
}

func latestSample() snapshot {
	var m runtime.MemStats
	runtime.ReadMemStats(&m)
	rss, _ := statsView()["rss"].(float64)
	s := snapshot{At: time.Now().UTC(), RSSMiB: rss, HeapBytes: m.HeapAlloc, Goroutines: runtime.NumGoroutine()}
	events.Lock()
	defer events.Unlock()
	for _, e := range events.recent[max(0, len(events.recent)-16):] {
		switch e.Action {
		case "start", "voice", "camera", "share", "mute", "chat", "adminLogin", "adminLogout", "storage", "rotation", "create", "remove", "stop", "login", "logout", "register", "kick", "ban", "deleteMessage", "avatar", "deaf":
			s.Events = append(s.Events, fmt.Sprintf("%d %s", e.Time, e.Action))
		default:
			s.Events = append(s.Events, fmt.Sprintf("%d event", e.Time))
		}
	}
	return s
}

// The observer receives snapshots and then the runtime traceback via a private pipe.
// Discard panic values, arguments, absolute paths and raw log lines.
func observeCrash(input io.Reader) {
	scan := bufio.NewScanner(input)
	scan.Buffer(make([]byte, 4096), 1<<20)
	r := incident{Version: release, Environment: runtime.GOOS + "/" + runtime.GOARCH + " " + runtime.Version()}
	frame := regexp.MustCompile("^.+/([a-zA-Z0-9_]+\\.go:[0-9]{1,7})(?: \\+0x[0-9a-f]+)?$")
	inStack := false
	for scan.Scan() {
		line := scan.Text()
		if r.Failure == "" {
			if strings.HasPrefix(line, "sample ") {
				var s snapshot
				if json.Unmarshal([]byte(line[7:]), &s) == nil {
					r.Resources = s
				}
				continue
			}
			r.Time = time.Now().UTC()
			r.Failure = "runtime failure"
			switch {
			case strings.HasPrefix(line, "panic:"):
				r.Failure = "panic"
			case strings.HasPrefix(line, "fatal error:"):
				r.Failure = "fatal error"
			case strings.HasPrefix(line, "SIG"):
				r.Failure = "signal"
			case line == "startup failed":
				r.Failure = "startup failed"
			}
		}
		if strings.HasPrefix(line, "goroutine ") {
			inStack = true
		}
		if inStack && len(r.Stack) < 32 && strings.HasPrefix(line, "\t") {
			if match := frame.FindStringSubmatch(strings.ReplaceAll(strings.TrimSpace(line), "\\", "/")); match != nil {
				r.Stack = append(r.Stack, match[1])
			}
		}
	}
	if r.Failure != "" {
		saveIncident(r)
	}
}
func saveIncident(r incident) {
	if os.MkdirAll(crashDir, 0700) != nil {
		return
	}
	data, err := json.MarshalIndent(r, "", "  ")
	if err != nil {
		return
	}
	f, err := os.CreateTemp(crashDir, ".writing-")
	if err != nil {
		return
	}
	defer os.Remove(f.Name())
	_, err = f.Write(data)
	if f.Close() != nil || err != nil {
		return
	}
	if os.Rename(f.Name(), filepath.Join(crashDir, fmt.Sprintf("api-%019d.json", time.Now().UnixNano()))) == nil {
		reports("", false)
	}
}
func reports(remove string, read bool) []M {
	reportLock.Lock()
	defer reportLock.Unlock()
	result := []M{}
	entries, _ := os.ReadDir(crashDir)
	slices.Reverse(entries)
	count := 0
	for _, f := range entries {
		if !crashName.MatchString(f.Name()) || !f.Type().IsRegular() {
			continue
		}
		info, err := f.Info()
		if err != nil {
			continue
		}
		path := filepath.Join(crashDir, f.Name())
		if f.Name() == remove || time.Since(info.ModTime()) > 14*24*time.Hour || count >= 10 {
			if os.Remove(path) == nil {
				continue
			}
		}
		count++
		if !read || info.Size() > 32768 {
			continue
		}
		b, err := os.ReadFile(path)
		if err == nil && json.Valid(b) {
			result = append(result, M{"id": f.Name(), "text": string(b)})
		}
	}
	return result
}
func startupFailure(err any) {
	if crashPipe != nil {
		fmt.Fprintln(crashPipe, "startup failed")
	}
	log.Fatal(err)
}

var crashPipe *os.File

func startObserver() {
	reports("", false)
	exe, err := os.Executable()
	if err != nil {
		return
	}
	reader, writer, err := os.Pipe()
	if err != nil {
		return
	}
	defer reader.Close()
	child := exec.Command(exe, "--crash-observer")
	child.Stdin = reader
	if child.Start() != nil {
		writer.Close()
		return
	}
	go child.Wait()
	if debug.SetCrashOutput(writer, debug.CrashOptions{}) != nil {
		writer.Close()
		return
	}
	crashPipe = writer
	sample := func() { b, _ := json.Marshal(latestSample()); fmt.Fprintf(writer, "sample %s\n", b) }
	sample()
	go func() {
		ticker := time.NewTicker(10 * time.Second)
		for n := 0; ; n++ {
			<-ticker.C
			sample()
			if n%360 == 359 {
				reports("", false)
			}
		}
	}()
}
