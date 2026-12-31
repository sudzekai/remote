package main

import (
	"bytes"
	"maps"
)

// Called under the room lock before enabling sources. A replacement of a
// connected device changes its ephemeral public key even for the same login.
func (s *space) rotateMedia() {
	members := map[string][]byte{}
	for id, p := range s.online {
		if p.voice && len(p.public) == 64 {
			members[id] = p.public
		}
	}
	if maps.EqualFunc(s.voiceMembers, members, bytes.Equal) {
		return
	}
	s.voiceMembers = members
	s.voiceEpoch = newID()
	for id := range members {
		p := s.online[id]
		p.keySent = false
		p.send(wire(M{"op": "roster", "session": p.voiceSession, "epoch": s.voiceEpoch, "members": members}))
	}
}

// Route only the addressed envelope. No secret, sender key or media
// decryption capability is required by the signalling service.
func (p *peer) relayKeys(q request) {
	if !p.voice || p.keySent || q.Session != p.voiceSession || q.Epoch != p.voiceEpoch || len(q.Boxes) != len(p.voiceMembers)-1 {
		return
	}
	for id, b := range q.Boxes {
		if id == p.id || len(b) != 60 || p.voiceMembers[id] == nil {
			return
		}
	}
	for id, b := range q.Boxes {
		dst := p.online[id]
		dst.send(wire(M{"op": "envelope", "session": dst.voiceSession, "epoch": p.voiceEpoch, "from": p.id, "box": b}))
	}
	p.keySent = true
	p.space.demand()
}
