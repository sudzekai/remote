package main

import (
	"encoding/base64"
	"github.com/bluenviron/mediacommon/v2/pkg/codecs/h264"
	"time"
)

type videoLimits struct{ Height, FPS, Mbps, Idle int }

func (s *space) videoConfig() videoLimits {
	l := s.db.Policy.Video
	if l.Height == 0 {
		return videoLimits{1440, 60, 24, 0}
	}
	return l
}

type meter struct {
	start, warn   time.Time
	frames, bytes int
	valid         bool
}

func (m *meter) allow(b []byte, l videoLimits, now time.Time) bool {
	if len(b) < 5 || b[2] != 'H' || (b[1] != 'K' && b[1] != 'D') {
		return false
	}
	if now.Sub(m.start) >= time.Second {
		m.start = now
		m.bytes = 0
		m.frames = 0
	}
	m.frames++
	m.bytes += base64.StdEncoding.DecodedLen(len(b) - 3)
	if m.frames > l.FPS || m.bytes > l.Mbps*125000 {
		m.valid = false
		return false
	}
	key := b[1] == 'K'
	if !key && !m.valid {
		return false
	}
	m.valid = false
	data, err := base64.StdEncoding.DecodeString(string(b[3:]))
	if err != nil {
		return false
	}
	var au h264.AnnexB
	if au.Unmarshal(data) != nil {
		return false
	}
	sps, idr, slice := false, false, false
	for _, nal := range au {
		if len(nal) == 0 {
			return false
		}
		switch nal[0] & 31 {
		case 7:
			var info h264.SPS
			if !key || info.Unmarshal(nal) != nil || info.Height() <= 0 || info.Width() <= 0 || info.Height() > l.Height || info.Width() > l.Height*16/9 {
				return false
			}
			sps = true
		case 5:
			idr = true
		case 1:
			slice = true
		case 6, 8, 9, 12:
		default:
			return false
		}
	}
	m.valid = key && sps && idr || !key && !idr && slice
	return m.valid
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
	viewers := map[string]bool{}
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
}
func (p *peer) relay(b []byte) {
	s := p.space
	kind := b[0]
	key := string(kind) + p.id
	now := time.Now()
	if kind == 'A' {
		p.activeAt = now
	}
	if kind == 'S' {
		key = "V" + p.id
	}
	if kind == 'C' || kind == 'V' {
		meter := &p.screenRate
		if kind == 'C' {
			meter = &p.camRate
		}
		if !meter.allow(b, s.videoConfig(), now) {
			if now.Sub(meter.warn) > 2*time.Second {
				p.send(wire(M{"op": "slow", "camera": kind == 'C'}))
				meter.warn = now
			}
			return
		}
		p.activeAt = now
	}
	data := append([]byte(p.id+"|"), b...)
	data = append(data, 10)
	changed := false
	for _, v := range s.online {
		if v == p || !v.voice {
			continue
		}
		once := kind == 'V' && len(b) > 1 && b[1] == 'K' && v.once[key]
		if kind != 'A' && !once && !v.live[key] {
			continue
		}

		if (kind == 'V' || kind == 'C') && len(v.out) > cap(v.out)/2 {
			m := &p.screenRate
			if kind == 'C' {
				m = &p.camRate
			}
			if now.Sub(m.warn) > 2*time.Second {
				p.send(wire(M{"op": "slow", "camera": kind == 'C'}))
				m.warn = now
			}
			continue
		}
		if once {
			delete(v.once, key)
			changed = true
		}
		v.send(data)
	}
	if changed {
		s.demand()
	}
}
func (s *space) checkIdle(now time.Time) {
	l := s.videoConfig()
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
func (h *catalog) idleLoop() {
	for {
		time.Sleep(10 * time.Second)
		h.mu.RLock()
		for _, s := range h.rooms {
			s.mu.Lock()
			s.checkIdle(time.Now())
			s.mu.Unlock()
		}
		h.mu.RUnlock()
	}
}
