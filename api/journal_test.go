package main

import (
	"os"
	"strings"
	"testing"
	"time"
)

func TestJournal(t *testing.T) {
	t.Chdir(t.TempDir())
	j := journal{}
	if e := j.init(); e != nil {
		t.Fatal(e)
	}
	j.view(request{Op: "rotation", Rotation: rotation{1, 1, 2}})
	j.record("user", "alpha", "test", "login", "ok")
	j.record("error", "beta", "guest", "invalid", "failed")
	rows := j.view(request{Feature: "user", Server: "alpha", Text: "TEST"})["logs"].([]entry)
	if len(rows) != 1 || rows[0].Actor != "test" {
		t.Fatal(rows)
	}
	j.view(request{Op: "rotation", Rotation: rotation{0, 7, 9}})
	if j.policy.MB != 1 {
		t.Fatal("validation")
	}
	for range 1200 {
		j.record("user", "beta", "test", "chat", strings.Repeat("x", 920))
	}
	if _, err := os.Stat(logPath(1)); err != nil {
		t.Fatal(err)
	}
	j.record("system", "", "", "restart", "ok")
	next := journal{}
	if err := next.init(); err != nil || next.policy != j.policy || len(next.recent) == 0 {
		t.Fatal("restore")
	}
	next.prune(time.Now().Add(72 * time.Hour))
	if _, err := os.Stat(logPath(1)); !os.IsNotExist(err) || len(next.recent) != 0 {
		t.Fatal("expiry")
	}
}
