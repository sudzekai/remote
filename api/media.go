package main

import (
	w "github.com/pion/webrtc/v4"
	"remote/internal/rtc"
	"time"
)

type videoLimits struct{ Height, FPS, Mbps, Idle int }

func (s *space) videoConfig() videoLimits {
	l := s.db.Policy.Video
	if l.Height == 0 {
		return videoLimits{1440, 60, 20, 0}
	}
	l.Mbps = min(20, max(1, l.Mbps))
	return l
}
func (p *peer) stopMedia() {
	if p.media != nil {
		p.media.Close()
		p.media = nil
	}
	p.mediaID = ""
	p.live = nil
	p.once = nil
}
func (p *peer) signalMedia(q request) {
	if !p.voice || p.browser || p.voiceSession != q.Session || p.restricted("voice") || p.mediaAPI == nil || len(q.Session) > 64 || q.Session == "" {
		return
	}
	if q.Type == "answer" {
		if p.media != nil && p.mediaID == q.Session {
			p.media.Answer(q.SDP)
		}
		return
	}
	if q.Type != "offer" || p.media != nil {
		return
	}
	var session *rtc.Session
	deliver := func(event M) {
		p.mu.Lock()
		defer p.mu.Unlock()
		if p.online[p.id] != p || p.media != session || !p.voice {
			return
		}
		event["op"] = "rtc"
		event["session"] = p.mediaID
		p.send(wire(event))
		if event["state"] == "failed" {
			p.voice = false
			p.camera = false
			p.screen = false
			p.space.presence()
		}
	}
	var err error
	session, err = rtc.NewSession(p.mediaAPI, p.id, func(d w.SessionDescription) {
		deliver(M{"type": d.Type.String(), "sdp": d.SDP})
	}, func(kind byte, key bool) {
		deliver(M{"kind": string(kind), "key": key, "loss": 32})
	}, func() { deliver(M{"state": "failed"}) })
	if err != nil {
		p.send(wire(M{"op": "rtc", "session": q.Session, "state": "failed"}))
		return
	}
	p.media = session
	p.mediaID = q.Session
	p.space.demand()

	go session.Run(q.SDP)
}

// Keep all subscription and permission decisions off the RTP forwarding path.
func (p *peer) subscriptions() map[*rtc.Source]bool {
	want := map[*rtc.Source]bool{}
	for id, src := range p.online {
		if src == p || !src.voice || src.media == nil {
			continue
		}
		tracks := src.media.Sources
		if !p.deaf {
			want[tracks['A']] = true
		}
		if src.screen && (p.live["V"+id] || p.once["V"+id]) {
			want[tracks['V']] = true
		}
		if !p.deaf && src.screen && p.live["V"+id] {
			want[tracks['S']] = true
		}
		if src.camera && p.live["C"+id] {
			want[tracks['C']] = true
		}
	}
	return want
}

func (p *peer) watch(q request) {
	if !p.voice {
		return
	}
	p.live = map[string]bool{}
	for _, key := range q.Live {
		if p.available(key) {
			p.live[key] = true
		}
	}
	if p.once == nil {
		p.once = map[string]bool{}
	}
	for _, key := range q.Stills {
		if p.available(key) && key[0] == 'V' {
			p.once[key] = true
			p.previewUntil = time.Now().Add(6 * time.Second)
		}
	}
	p.space.demand()
}
func (p *peer) available(key string) bool {
	if len(key) < 2 {
		return false
	}
	src := p.online[key[1:]]
	return src != nil && src != p && src.voice && (key[0] == 'V' && src.screen || key[0] == 'C' && src.camera)
}
func (s *space) demand() {
	s.rotateMedia()
	viewers := map[string]bool{}
	for _, p := range s.online {
		if !p.voice {
			p.public = nil
			p.voiceSession = ""
			p.stopMedia()
		}
	}
	for _, v := range s.online {
		for _, set := range []map[string]bool{v.live, v.once} {
			for k := range set {
				if !v.voice || !v.available(k) {
					delete(set, k)
				} else {
					viewers[k] = true
				}
			}
		}
	}
	for id, p := range s.online {
		v, c := viewers["V"+id], viewers["C"+id]
		if v != p.sendScreen || c != p.sendCam {
			p.sendScreen = v
			p.sendCam = c
			p.send(wire(M{"op": "demand", "screen": v, "camera": c}))
		}
	}

	for _, p := range s.online {
		if p.media == nil {
			continue
		}
		maxMbps := s.videoConfig().Mbps
		tracks := p.media.Sources
		tracks['A'].Enable(p.keySent && !p.mute && !p.deaf, maxMbps)
		tracks['S'].Enable(p.keySent && p.screen && p.sendScreen, maxMbps)
		tracks['V'].Enable(p.keySent && p.screen && p.sendScreen, maxMbps)
		tracks['C'].Enable(p.keySent && p.camera && p.sendCam, maxMbps)
		p.media.Subscribe(p.subscriptions())
	}
}
func (s *space) checkIdle(now time.Time) {
	l := s.videoConfig()
	for _, p := range s.online {
		if len(p.once) > 0 && now.After(p.previewUntil) {
			p.once = nil
			s.demand()
		}
		if p.media != nil && p.media.LastActive().After(p.activeAt) {
			p.activeAt = p.media.LastActive()
		}
	}
	if l.Idle == 0 {
		return
	}
	changed := false
	for _, p := range s.online {
		if p.voice && now.Sub(p.activeAt) >= time.Duration(l.Idle)*time.Minute {
			p.voice = false
			p.screen = false
			p.camera = false
			events.record("system", s.id, p.id, "idle", "отключение")
			p.send(wire(M{"op": "idle"}))
			changed = true
		}
	}
	if changed {
		s.presence()
	}
}
func (h *catalog) idleLoop(stop <-chan struct{}) {
	for {
		select {
		case <-stop:
			return
		case <-time.After(10 * time.Second):
		}
		h.mu.RLock()
		for _, s := range h.rooms {
			s.mu.Lock()
			s.checkIdle(time.Now())
			s.trackCalls(time.Now(), true)
			s.mu.Unlock()
		}
		h.mu.RUnlock()
	}
}
