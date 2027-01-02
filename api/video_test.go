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

func TestCameraOverlayPerViewer(t *testing.T) {
	s := testSpace(t)
	s.online = map[string]*peer{}
	for _, id := range []string{"host", "first", "second"} {
		media, err := rtc.NewSession(nil, id, nil, nil, nil)
		if err != nil {
			t.Fatal(err)
		}
		defer media.Close()
		s.online[id] = &peer{space: s, id: id, voice: true, media: media, out: make(chan []byte, 64)}
	}
	host, a, b := s.online["host"], s.online["first"], s.online["second"]
	host.screen, host.camera = true, true
	tracks := host.media.Sources
	both := request{Live: []string{"Vhost", "Chost"}}
	screen := request{Live: []string{"Vhost"}}
	a.watch(both)
	b.watch(both)
	a.watch(screen)
	if a.subscriptions()[tracks['C']] || !a.subscriptions()[tracks['V']] || !a.subscriptions()[tracks['S']] ||
		!b.subscriptions()[tracks['C']] || !b.subscriptions()[tracks['V']] || !host.sendCam {
		t.Fatal("one viewer hiding the camera affected another viewer or the screen")
	}
	b.watch(screen)
	if host.sendCam || !host.sendScreen {
		t.Fatal("camera demand remained without viewers")
	}
	a.watch(both)
	if !host.sendCam || !a.subscriptions()[tracks['C']] || b.subscriptions()[tracks['C']] {
		t.Fatal("camera not restored independently")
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
func TestVoiceSurvivesWorkspaceSwitch(t *testing.T) {
	h := unifiedFixture(t)
	a, b := h.resolve(""), h.resolve("Other")
	var devices []*peer
	for _, id := range []string{"sudzekai", "admin"} {
		pair, ok := h.root.issue(id, "", false)
		if !ok {
			t.Fatal("token")
		}
		p := &peer{id: id, space: h.root, sid: tokenID(pair.Access), out: make(chan []byte, 1024), children: map[string]*peer{}}
		p.until.Store(h.root.db.Users[id].Grants[p.sid].Until)
		h.root.attach(p)
		h.subscribeRooms(p)
		devices = append(devices, p)
		child := p.children[a.id]
		child.voice = true
		media, err := rtc.NewSession(nil, id, nil, nil, nil)
		if err != nil {
			t.Fatal(err)
		}
		child.media = media
		defer media.Close()
	}
	send := func(p *peer, q request) {
		if !h.route(p, q, wireRequest(q)) {
			t.Fatal("closed")
		}
	}
	publisher, viewer := devices[0], devices[1]
	src, dst := publisher.children[a.id], viewer.children[a.id]
	before, receiver := src.media, dst.media
	for _, op := range []string{"share", "camera"} {
		send(publisher, request{Op: op, Value: true, ServerID: a.id})
	}
	send(viewer, request{Op: "watch", Live: []string{"Vsudzekai", "Csudzekai"}, ServerID: a.id})
	for i := 0; i < 60; i++ {
		id := b.id
		if i%2 == 1 {
			id = a.id
		}
		send(publisher, request{Op: "view", ServerID: id})
		if !src.voice || !src.screen || !src.camera || src.media != before || dst.media != receiver || len(dst.subscriptions()) != 4 {
			t.Fatalf("lost streams after switch %d", i)
		}
		if len(publisher.children[b.id].subscriptions()) != 0 {
			t.Fatal("cross-room media")
		}
	}
	send(viewer, request{Op: "ban", ServerID: a.id, Target: publisher.id})
	if publisher.children[a.id] != nil || publisher.children[b.id] == nil || src.media != nil || len(dst.subscriptions()) != 0 {
		t.Fatal("revocation")
	}
}
