package main

import (
	"encoding/json"
	"strings"
)

func (p *peer) handle(b []byte) {
	s := p.space
	if len(b) == 0 || s.db.Users[p.id].Banned {
		return
	}

	if b[0] != '{' {
		return
	}
	var q request
	if len(b) > 270000 || json.Unmarshal(b, &q) != nil {
		return
	}
	if p.browser {
		switch q.Op {
		case "sessions", "revoke", "nickname", "color", "avatar", "userBanner", "getBanner", "password", "ping", "voice", "mute", "deaf", "rtc", "camera", "chat", "typing":
		case "watch":
			for _, k := range q.Live {
				if !strings.HasPrefix(k, "C") {
					return
				}
			}
			q.Stills = nil
		default:
			return
		}
	}
	if p.sessionAction(q) {
		return
	}
	auditAction(q, s.id, p.id)
	if p.moderate(q) {
		return
	}
	switch q.Op {
	case "password":
		p.password(q)
		return
	case "color":
		p.setColor(q.Color)
		return
	case "nickname":
		p.nickname(q.Name)
		return
	case "getBanner":
		if u, ok := s.db.Users[q.Target]; ok && !u.Left && !u.Banned && valid.MatchString(q.Target) {
			p.send(s.imageEvent(q.Target, "userBanner"))
		}
		return
	case "avatar", "userBanner":
		p.image(q.Op, q.Text)
		return
	case "typing":
		p.relayTyping(q.Value)
		return
	case "boxes":
		p.relayKeys(q)
		return
	case "rtc":
		p.signalMedia(q)
		return
	case "stillDone":
		for _, id := range q.Stills {
			delete(p.once, id)
		}
		s.demand()
		return
	case "watch":
		p.watch(q)
		p.send(wire(M{"op": "watching"}))
		return
	case "ping":
		p.send(wire(M{"op": "pong"}))
		return
	case "chat":
		p.postChat(q)
		return
	case "kick", "ban", "unban":
		if !p.manageMember(q) {
			return
		}
	default:
		if !p.updateVoice(q) {
			return
		}
	}
	s.presence()
}
