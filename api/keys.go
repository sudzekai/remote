package main

import (
	"bytes"
	"encoding/hex"
	"maps"
	"remote/internal/rtc"
)

// Pin one signing identity to the authenticated login session across
// reconnects, access token renewals and server restarts.
func (p *peer) bindIdentity(pub []byte) bool {
	if !rtc.ValidJoin(p.space.id, p.id, pub) || hex.EncodeToString(pub[64:80]) != p.sid {
		return false
	}
	source := p.space
	if p.parent != nil {
		source = p.parent.space
	}
	gs := source.db.Users[p.id].Grants
	g, ok := gs[p.sid]
	if !ok || g.Browser {
		return false
	}
	identity := hex.EncodeToString(pub[32:64])
	if g.MediaIdentity != "" {
		return g.MediaIdentity == identity
	}
	g.MediaIdentity = identity
	next := maps.Clone(gs)
	next[p.sid] = g
	return source.storeGrants(p.id, next)
}

// Called under the room lock before enabling sources. A replacement of a
// connected device changes its ephemeral public key even for the same login.
func (s *space) rotateMedia() {
	members := map[string][]byte{}
	for id, p := range s.online {
		if p.voice && len(p.public) == rtc.AnnouncementSize {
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
