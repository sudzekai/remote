package main

import (
	"crypto/rand"
	"maps"
	"strings"
	"time"
)

type roomTicket struct {
	Expires   int64
	Remaining int
}

func (h *catalog) refreshDirectories(id string) {
	for p := range h.root.clients {
		if p.id == id || id == "" {
			if id == "" {
				h.subscribeRooms(p)
			}
			p.send(wire(h.directory(p)))
		}
	}
}
func (h *catalog) membership(p *peer, q request) {
	fail := func() { p.result(q.Op, "Сервер или приглашение недоступны", false) }
	var s *space
	key := codeKey(q.Code)
	for _, room := range h.rooms {
		if q.Op == "join" && q.Code != "" {
			room.mu.Lock()
			_, ok := room.db.Policy.Invitations[key]
			room.mu.Unlock()
			if ok {
				s = room
				break
			}
		} else if q.ServerID == room.id {
			s = room
			break
		}
	}
	if s == nil {
		fail()
		return
	}
	s.mu.Lock()
	changed := ""
	defer func() {
		s.mu.Unlock()
		if changed != "" {
			h.refreshDirectories(changed)
		}
	}()
	before := s.db.Policy
	if q.Op != "join" && !s.eligible(p.id) {
		fail()
		return
	}
	now := time.Now().UnixMilli()
	id := p.id
	m, exists := s.db.Users[id]
	privileged := s.isAdmin(id)
	switch q.Op {
	case "read", "notifySettings", "silence":
		if q.Op == "read" {
			m.Read = now
		} else if q.Op == "notifySettings" {
			if q.Alerts < 0 || q.Alerts > 3 || q.ChannelAlerts < 0 || q.ChannelAlerts > 3 {
				return
			}
			m.Alerts = q.Alerts
			m.ChannelAlerts = q.ChannelAlerts
		} else {
			if q.Seconds < 0 || q.Seconds > 365*86400 {
				return
			}
			m.MutedUntil = now + 1000*q.Seconds
		}
		if s.updateAccount(id, m) != nil {
			fail()
			return
		}
		for device := range s.clients {
			if device.id == id {
				device.send(wire(M{"op": "counters", "room": s.summary(id)}))
			}
		}
		return
	case "invite", "revokeInvite":
		if !privileged {
			fail()
			return
		}
		codes := maps.Clone(before.Invitations)
		if codes == nil {
			codes = map[string]roomTicket{}
		}
		raw := ""
		if q.Op == "invite" {
			if q.Seconds < 60 || q.Seconds > 365*86400 || q.Uses < 0 || q.Uses > 10000 {
				fail()
				return
			}
			for k, v := range codes {
				if v.Expires <= now {
					delete(codes, k)
				}
			}
			if len(codes) >= 256 {
				fail()
				return
			}
			raw = strings.ToLower(rand.Text())
			key = codeKey(raw)
			codes[key] = roomTicket{now + 1000*q.Seconds, max(1, q.Uses)}
		} else {
			delete(codes, key)
		}
		s.db.Policy.Invitations = codes
		if s.saveSettings("") != nil {
			s.db.Policy = before
			fail()
			return
		}
		p.children[s.id].send(wire(M{"op": "invite", "code": raw, "expires": codes[key].Expires}))
		return
	case "join":
		if p.id == h.owner || m.Banned || exists && !m.Left {
			fail()
			return
		}
		if q.Code != "" {
			ticket := before.Invitations[key]
			if ticket.Expires <= now || ticket.Remaining < 1 {
				fail()
				return
			}
			codes := maps.Clone(before.Invitations)
			ticket.Remaining--
			if ticket.Remaining == 0 {
				delete(codes, key)
			} else {
				codes[key] = ticket
			}
			s.db.Policy.Invitations = codes
		} else if s.mode() != "open" {
			fail()
			return
		}
	case "kick", "ban", "unban":
		id = q.Target
		m, exists = s.db.Users[id]
		if !privileged || !exists || id == h.owner || id == p.id || m.Admin && p.id != h.owner {
			fail()
			return
		}
	case "leave":
		if p.id == h.owner {
			fail()
			return
		}
	default:
		return
	}
	s.trackCalls(time.Now(), true)
	m = s.db.Users[id]
	old := m
	if q.Op == "join" {
		a := h.root.db.Users[id]
		if !exists {
			m = account{UID: a.UID, Name: a.Name, Color: a.Color, Created: now, Read: now}
		}
		m.Left = false
	} else if q.Op == "unban" {
		m.Banned = false
	} else {
		m.Left = true
		m.Admin = false
		if q.Op == "ban" {
			m.Banned = true
		}
	}
	s.db.Users[id] = m
	if s.saveSettings(id) != nil {
		s.db.Policy = before
		if exists {
			s.db.Users[id] = old
		} else {
			delete(s.db.Users, id)
		}
		fail()
		return
	}
	changed = id
	if !s.eligible(id) {
		for c := range s.clients {
			if c.id == id {
				c.send(wire(M{"op": "revoked"}))
				s.detach(c)
			}
		}
	} else {
		for a := range h.root.clients {
			if a.id == id {
				s.subscribe(a)
			}
		}
	}
	s.presence()
	events.record("user", s.id, p.id, q.Op, id)
}
