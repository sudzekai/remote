package main

import (
	"time"
)

func (p *peer) updateVoice(q request) bool {
	switch q.Op {
	case "deaf":
		p.deaf = q.Value
	case "voice":
		if q.Value {
			if p.browser || q.Session == "" || len(q.Session) > 64 || p.voice || p.restricted("voice") || !p.bindIdentity(q.Public) {
				p.send(wire(M{"op": "voiceDenied", "text": "Не удалось подтвердить ключ устройства. Войдите в аккаунт заново."}))
				return false
			}
			p.public = q.Public
			p.voiceSession = q.Session
		}
		p.deaf = q.Deaf
		p.activeAt = time.Now()
		p.voice = q.Value && !p.restricted("voice")
		if !p.voice {
			p.camera = false
			p.screen = false
		}
	case "mute":
		p.mute = q.Value
	case "share":
		p.activeAt = time.Now()
		p.screen = q.Value && p.voice && !p.restricted("screen")
	case "camera":
		p.activeAt = time.Now()
		p.camera = q.Value && p.voice && !p.restricted("camera")
	default:
		return false
	}
	return true
}
