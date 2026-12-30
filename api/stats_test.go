package main

import (
	"bytes"
	"encoding/base64"
	"image"
	"image/jpeg"
	"os"
	"testing"
	"time"
)

func TestCallIntervals(t *testing.T) {
	s := testSpace(t)
	a, b := actor(s, *admin), actor(s, "user")
	start := time.Now()
	tick := func(sec int) time.Time { return start.Add(time.Duration(sec) * time.Second) }
	a.voice = true
	s.trackCalls(start, false)
	b.voice = true
	s.trackCalls(tick(5), false)
	s.trackCalls(tick(7), true)
	a.voice = false
	s.trackCalls(tick(10), false)
	if s.callSnapshot(tick(12))["callMs"] != int64(12000) || s.voiceTotal("user", tick(12)) != 7000 {
		t.Fatal("late join")
	}
	delete(s.online, "user")
	s.trackCalls(tick(20), false)
	if s.calls.total != 20000 || s.db.Users[*admin].VoiceMS != 10000 || s.db.Users["user"].VoiceMS != 15000 {
		t.Fatal(s.calls)
	}
	a.voice = true
	s.trackCalls(tick(30), false)
	a.voice = false
	s.trackCalls(tick(32), false)
	if s.calls.total != 22000 || !s.calls.started.IsZero() {
		t.Fatal("overlap or idle counted")
	}
	if s.calls.messages != 1 || s.db.Users["user"].Messages != 1 {
		t.Fatal("migration")
	}
	command(a, request{Op: "chat", Text: "test"})
	if s.calls.messages != 2 || s.db.Users[*admin].Messages != 1 {
		t.Fatal("counter")
	}
	s.db.History = nil
	if err := s.save(); err != nil {
		t.Fatal(err)
	}
	h, e := openStore("sqlite", "test.db")
	if e != nil {
		t.Fatal(e)
	}
	defer h.sql.Close()
	r := h.resolve("")
	if r.calls.messages != 2 || r.calls.total != 22000 || r.db.Users[*admin].VoiceMS != 12000 || r.db.Users["user"].Messages != 1 {
		t.Fatal("reload")
	}
}
func TestUserBanner(t *testing.T) {
	s := testSpace(t)
	a := actor(s, "user")
	a.browser = true
	var raw bytes.Buffer
	jpeg.Encode(&raw, image.NewRGBA(image.Rect(0, 0, 800, 400)), nil)
	data := base64.StdEncoding.EncodeToString(raw.Bytes())
	command(a, request{Op: "userBanner", Text: data})
	if !bytes.Contains(s.imageEvent("user", "userBanner"), []byte(data)) {
		t.Fatal("upload")
	}
	command(a, request{Op: "userBanner", Text: "invalid"})
	if !bytes.Contains(s.imageEvent("user", "userBanner"), []byte(data)) {
		t.Fatal("overwrite")
	}
	command(a, request{Op: "userBanner"})
	if _, e := os.Stat("banners/user.jpg"); !os.IsNotExist(e) {
		t.Fatal("reset")
	}
}
