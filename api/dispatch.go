package main

import (
	"strings"
)

// Check the browser command set before dispatch to either catalog or room.
func (q *request) allowBrowser() bool {
	switch q.Op {
	case "directory", "view", "history", "read", "join", "leave", "notifySettings", "silence", "logout",
		"sessions", "revoke", "nickname", "color", "avatar", "userBanner", "getBanner", "password", "ping", "voice", "mute", "deaf", "rtc", "camera", "chat", "typing":
		return true
	case "watch":
		for _, k := range q.Live {
			if !strings.HasPrefix(k, "C") {
				return false
			}
		}
		q.Stills = nil
		return true
	}
	return false
}

func (p *peer) handleRequest(q request) {
	s := p.space
	if s.db.Users[p.id].Banned {
		return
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
