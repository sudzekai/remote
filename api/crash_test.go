package main

import (
	"encoding/json"
	"fmt"
	"os"
	"os/exec"
	"path/filepath"
	"strings"
	"testing"
	"time"
)

func TestMain(m *testing.M) {
	if len(os.Args) == 2 && os.Args[1] == "--crash-observer" {
		observeCrash(os.Stdin)
		return
	}
	if os.Getenv("REMOTE_TEST_CRASH") == "1" {
		startObserver()
		panic("PRIVATE")
	}
	os.Exit(m.Run())
}

func TestRuntimeCrash(t *testing.T) {
	t.Chdir(t.TempDir())
	exe, err := os.Executable()
	if err != nil {
		t.Fatal(err)
	}
	child := exec.Command(exe)
	child.Env = append(os.Environ(), "REMOTE_TEST_CRASH=1")
	if err := child.Run(); err == nil {
		t.Fatal("expected abnormal exit")
	}
	for range 100 {
		if rows := reports("", true); len(rows) == 1 {
			text := rows[0]["text"].(string)
			if strings.Contains(text, "PRIVATE") || !strings.Contains(text, "panic") || !strings.Contains(text, "crash_test.go:") {
				t.Fatal(text)
			}
			return
		}
		time.Sleep(50 * time.Millisecond)
	}
	t.Fatal("observer failed")
}

func TestCrashPrivacy(t *testing.T) {
	t.Chdir(t.TempDir())
	events.Lock()
	prev := events.recent
	events.recent = []entry{{Time: 45, Kind: "user", Actor: "PRIVATE", Room: "PRIVATE", Action: "chat", Result: "PRIVATE"}, {Action: "PRIVATE"}}
	events.Unlock()
	defer func() { events.Lock(); events.recent = prev; events.Unlock() }()
	sample, _ := json.Marshal(latestSample())
	input := "sample " + string(sample) + "\n"
	observeCrash(strings.NewReader(input))
	if len(reports("", true)) != 0 {
		t.Fatal("normal exit")
	}
	observeCrash(strings.NewReader(input + "panic: PRIVATE password token\n\ngoroutine 1 [running]:\nmain.foo(PRIVATE)\n\t/PRIVATE/app/main.go:44 +0x123\n"))
	rows := reports("", true)
	if len(rows) != 1 {
		t.Fatal("missing report")
	}
	text := rows[0]["text"].(string)
	for _, key := range []string{"main.go:44", "panic", release, "45 chat", "HeapBytes"} {
		if !strings.Contains(text, key) {
			t.Fatal(key)
		}
	}
	if strings.Contains(text, "PRIVATE") {
		t.Fatal("private data")
	}
	id := rows[0]["id"].(string)
	if len(reports("../"+id, true)) != 1 || len(reports(id, true)) != 0 {
		t.Fatal("removal")
	}
}
func TestCrashRetention(t *testing.T) {
	t.Chdir(t.TempDir())
	for i := 0; i < 13; i++ {
		saveIncident(incident{Failure: fmt.Sprint(i)})
		time.Sleep(time.Millisecond)
	}
	rows := reports("", true)
	if len(rows) != 10 {
		t.Fatal(len(rows))
	}
	stale := filepath.Join(crashDir, rows[0]["id"].(string))
	old := time.Now().Add(-15 * 24 * time.Hour)
	if err := os.Chtimes(stale, old, old); err != nil {
		t.Fatal(err)
	}
	if len(reports("", true)) != 9 {
		t.Fatal("retention")
	}
}
