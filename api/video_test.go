package main

import (
	"strings"
	"testing"
	"time"
)

func TestConcurrentStreams(t *testing.T) {
	s := testSpace(t)
	s.online = map[string]*peer{}
	for _, id := range []string{"one", "two", "viewer"} {
		s.online[id] = &peer{space: s, id: id, voice: true, out: make(chan []byte, 64)}
	}
	for _, id := range []string{"one", "two"} {
		for _, op := range []string{"share", "camera"} {
			s.online[id].handle(wire(M{"op": op, "value": true}))
		}
	}
	v := s.online["viewer"]
	v.watch(request{Live: []string{"Vone", "Cone", "Vtwo", "Ctwo"}})
	for len(v.out) > 0 {
		<-v.out
	}
	for _, id := range []string{"one", "two"} {
		for _, line := range []string{"VKHAAAAAWdCwB7aAoC/5cBEAAADAAQAAAMAyDxYuoAAAAABaM4PyAAAAAFlqg==", "CKHAAAAAWdCwB7aAoC/5cBEAAADAAQAAAMAyDxYuoAAAAABaM4PyAAAAAFlqg==", "SAAAA"} {
			s.online[id].handle([]byte(line))
			select {
			case b := <-v.out:
				if strings.TrimSpace(string(b)) != id+"|"+line {
					t.Fatal(string(b))
				}
			default:
				t.Fatal("missing", id, line)
			}
		}
	}
	s.online["one"].handle(wire(M{"op": "voice", "value": false}))
	if s.online["one"].camera || s.online["one"].screen || !s.online["two"].camera || s.stream != "two" {
		t.Fatal("leave")
	}
}

func TestPreviewOnce(t *testing.T) {
	s := testSpace(t)
	p := &peer{space: s, id: "p", voice: true, screen: true, out: make(chan []byte, 20)}
	v := &peer{space: s, id: "v", voice: true, out: make(chan []byte, 20)}
	s.online = map[string]*peer{"p": p, "v": v}
	frame := []byte("VKHAAAAAWdCwB7aAoC/5cBEAAADAAQAAAMAyDxYuoAAAAABaM4PyAAAAAFlqg==")
	p.handle(frame)
	if len(v.out) != 0 {
		t.Fatal("unsubscribed")
	}
	v.watch(request{Stills: []string{"Vp"}})
	p.handle(frame)
	p.handle(frame)
	p.handle([]byte("SAAAA"))
	if len(v.out) != 1 || p.sendScreen {
		t.Fatal("one shot")
	}
	l := videoLimits{359, 5, 1, 1}
	m := meter{}
	if m.allow(frame, l, time.Now()) {
		t.Fatal("resolution")
	}
	l.Height = 720
	m = meter{}
	for range 5 {
		if !m.allow(frame, l, time.Now()) {
			t.Fatal("valid")
		}
	}
	if m.allow(frame, l, time.Now()) {
		t.Fatal("fps")
	}
	s.db.Policy.Video = l
	s.checkIdle(time.Now().Add(61 * time.Second))
	if p.voice || v.voice {
		t.Fatal("idle")
	}
}
