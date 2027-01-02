package main

import (
	"log"
	"strings"
	"time"
	"unicode/utf8"
)

func (p *peer) relayTyping(active bool) {
	s := p.space
	if p.restricted("text") {
		return
	}
	// Only relay the authenticated identity and flag, never any draft or client-supplied name.
	event := wire(M{"op": "typing", "id": p.id, "value": active})
	for _, other := range s.online {
		if other != p {
			other.send(event)
		}
	}
}

func (p *peer) postChat(q request) {
	s := p.space
	t := strings.TrimSpace(q.Text)
	if p.restricted("text") || (len(t) == 0 && len(q.Files) == 0) || utf8.RuneCountInString(t) > 2000 {
		if len(q.Files) > 0 || q.Ack {
			p.send(wire(M{"op": "batch", "ok": false}))
		}
		return
	}
	m := M{"op": "chat", "name": s.db.Users[p.id].Name, "id": p.id, "text": t, "time": time.Now().UnixMilli()}
	// Keep only the reference so removed messages disappear from quotes too.
	if q.Reply != "" {
		for _, original := range s.db.History {
			if original["mid"] == q.Reply {
				m["reply"] = q.Reply
				break
			}
		}
	}
	p.activeAt = time.Now()
	if len(q.Files) > 0 {
		p.send(wire(M{"op": "batch", "ok": p.publishFiles(m, q.Files)}))
	} else {
		ok := p.post(m)
		if q.Ack {
			p.send(wire(M{"op": "batch", "ok": ok}))
		}
	}
}

func (p *peer) post(m M) bool {
	s := p.space

	m["mid"] = newID()
	before := s.db.History
	s.db.History = append(s.db.History, m)
	if len(s.db.History) > s.limits().Depth {

		s.db.History = s.db.History[1:]
	}
	if s.appendMessage(p.id, m) != nil {
		s.db.History = before
		if m["attachments"] == nil {
			s.eraseFile(m)
		}
		events.record("error", s.id, p.id, "chat", "ошибка записи")
		log.Print("message storage failure")
		return false
	}
	if len(before) >= s.limits().Depth {
		s.eraseFile(before[0])
		before[0] = nil
	}
	m["sentCount"] = s.db.Users[p.id].Messages
	m["roomCount"] = s.calls.messages
	s.broadcast(wire(m))
	delete(m, "sentCount")
	delete(m, "roomCount")
	return true
}
