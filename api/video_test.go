package main

import (
	"remote/internal/rtc"
	"testing"
	"time"
)

func TestConcurrentStreams(t *testing.T) {
	s := testSpace(t)
	s.online = map[string]*peer{}
	for _, id := range []string{"one", "two", "viewer"} {
		session, err := rtc.NewSession(nil, id, nil, nil, nil)
		if err != nil {
			t.Fatal(err)
		}
		defer session.Close()
		s.online[id] = &peer{media: session, space: s, id: id, voice: true, out: make(chan []byte, 64)}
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
	want := v.subscriptions()
	if len(want) != 8 {
		t.Fatal("expected audio, screen audio, camera and screen from both publishers")
	}
	for _, id := range []string{"one", "two"} {
		for _, track := range s.online[id].media.Sources {
			if !want[track] {
				t.Fatal("missing", id)
			}
		}
		for _, line := range []string{"VKHAAAA", "CKHAAAA", "SAAAA", "AAAAA"} {
			s.online[id].handle([]byte(line))
		}
	}
	if len(v.out) > 0 {
		t.Fatal("media passed over control socket")
	}
	v.deaf = true
	if len(v.subscriptions()) != 4 {
		t.Fatal("deaf viewer received audio")
	}
	s.online["one"].handle(wire(M{"op": "voice", "value": false}))
	if s.online["one"].camera || s.online["one"].screen || !s.online["two"].camera || !s.online["two"].screen {
		t.Fatal("leave")
	}
}

func TestPreviewOnce(t *testing.T) {
	s := testSpace(t)
	p := &peer{space: s, id: "p", voice: true, screen: true, out: make(chan []byte, 20)}
	v := &peer{space: s, id: "v", voice: true, out: make(chan []byte, 20)}
	s.online = map[string]*peer{"p": p, "v": v}
	var err error
	p.media, err = rtc.NewSession(nil, "p", nil, nil, nil)
	if err != nil {
		t.Fatal(err)
	}
	defer p.media.Close()
	v.watch(request{Stills: []string{"Vp"}})
	if !p.sendScreen || !v.subscriptions()[p.media.Sources['V']] || v.subscriptions()[p.media.Sources['S']] {
		t.Fatal("preview")
	}
	v.handle(wire(M{"op": "stillDone", "stills": []string{"Vp"}}))
	if p.sendScreen {
		t.Fatal("preview remained active")
	}
	v.watch(request{Stills: []string{"Vp"}})
	s.checkIdle(time.Now().Add(8 * time.Second))
	if p.sendScreen {
		t.Fatal("preview timeout")
	}
	s.db.Policy.Video = videoLimits{720, 30, 24, 1}
	if s.videoConfig().Mbps != 20 {
		t.Fatal("old policy")
	}
	s.checkIdle(time.Now().Add(61 * time.Second))
	if p.voice || v.voice {
		t.Fatal("idle")
	}
}
