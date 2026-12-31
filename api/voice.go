package main

import (
	"bytes"
	"time"
)

func (p *peer) updateVoice(q request) bool {
	switch q.Op {
	case "deaf":
		p.deaf = q.Value
	case "voice":
		if q.Value {
			if p.browser || len(q.Call) != 32 || len(q.Public) != 64 || q.Session == "" || len(q.Session) > 64 || p.voice || p.restricted("voice") {
				p.send(wire(M{"op": "voiceDenied", "text": "Для звонка нужен клиент Remote 2.12 с поддержкой сквозного шифрования"}))
				return false
			}
			for _, other := range p.online {
				if other.voice && !bytes.Equal(other.call, q.Call) {
					p.send(wire(M{"op": "voiceDenied", "text": "Код звонка не совпадает. Запросите код у участника."}))
					return false
				}
			}
			p.call = q.Call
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
