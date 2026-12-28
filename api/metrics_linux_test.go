package main

import (
	"testing"
	"time"
)

func TestLinuxStats(t *testing.T) {
	go monitor()
	time.Sleep(2500 * time.Millisecond)
	m := statsView()
	for _, key := range []string{"cpu", "apiCPU", "rss", "mem", "used", "disk", "free", "rx", "tx", "load"} {
		if m[key] == nil {
			t.Fatal(key)
		}
	}
	if m["rss"].(float64) <= 0 || m["mem"].(float64) <= 0 {
		t.Fatal("RAM")
	}
}
