package main

import (
	"crypto/rand"
	"maps"
	"sort"
	"time"
)

func (h *catalog) accounts() []M {
	rows := []M{}
	for login, a := range h.root.db.Users {
		if login == h.owner {
			continue
		}
		rooms := []string{}
		count, ms := a.Messages, a.VoiceMS
		for _, s := range h.rooms {
			s.mu.Lock()
			m, ok := s.db.Users[login]
			count += m.Messages
			ms += s.voiceTotal(login, time.Now())
			if ok && !m.Left && !m.Banned {
				rooms = append(rooms, s.db.Name)
			}
			s.mu.Unlock()
		}
		sort.Strings(rooms)
		rows = append(rows, M{"id": login, "uid": a.UID, "name": a.Name, "created": a.Created, "messages": count, "voiceMs": ms, "rooms": rooms, "banned": a.Banned})
	}
	sort.Slice(rows, func(i, j int) bool { return rows[i]["id"].(string) < rows[j]["id"].(string) })
	return rows
}

func (h *catalog) globalAction(q request, hash string) string {
	const denied = "Действие недоступно"
	const failed = "Ошибка записи"
	r := h.root
	if q.Op == "registration" || q.Op == "rootInvite" {
		before, closed := r.db.Policy, r.db.Closed
		msg := "Регистрация обновлена"
		if q.Op == "rootInvite" {
			if r.mode() != "invite" {
				return denied
			}
			codes := maps.Clone(before.Codes)
			if codes == nil {
				codes = map[string]int64{}
			}
			for key, expiry := range codes {
				if expiry <= time.Now().UnixMilli() {
					delete(codes, key)
				}
			}
			if len(codes) >= 256 {
				return denied
			}
			raw := rand.Text()
			codes[codeKey(raw)] = time.Now().Add(24 * time.Hour).UnixMilli()
			r.db.Policy.Codes = codes
			msg = raw
		} else {
			if q.Mode != "closed" && q.Mode != "invite" && q.Mode != "open" {
				return denied
			}
			r.db.Closed = q.Mode == "closed"
			r.db.Policy.RegistrationClosed = r.db.Closed
			r.db.Policy.InviteOnly = q.Mode == "invite"
			if !r.db.Policy.InviteOnly {
				r.db.Policy.Codes = nil
			}
		}
		if r.save() != nil {
			r.db.Policy = before
			r.db.Closed = closed
			return failed
		}
		return msg
	}
	a, ok := r.db.Users[q.Target]
	if !ok || q.Target == h.owner {
		return denied
	}
	if q.Op == "addMember" || q.Op == "removeMember" {
		for _, s := range h.rooms {
			if s.id != q.Server {
				continue
			}
			s.mu.Lock()
			defer s.mu.Unlock()
			s.trackCalls(time.Now(), true)
			old, exists := s.db.Users[q.Target]
			m := old
			if q.Op == "removeMember" {
				if !exists {
					return denied
				}
				m.Admin = false
				m.Left = true
			} else {
				if !exists {
					now := time.Now().UnixMilli()
					m = account{Name: a.Name, Color: a.Color, UID: a.UID, Created: now, Read: now}
				}
				m.Left = false
				m.Banned = false
			}
			s.db.Users[q.Target] = m
			if s.save() != nil {
				if exists {
					s.db.Users[q.Target] = old
				} else {
					delete(s.db.Users, q.Target)
				}
				return failed
			}
			if m.Left {
				for c := range s.clients {
					if c.id == q.Target {
						c.send(wire(M{"op": "revoked"}))
						s.detach(c)
					}
				}
			}
			s.presence()
			return "Членство обновлено"
		}
		return denied
	}
	if q.Op == "reset" {
		if hash == "" {
			return denied
		}
		a.Hash = hash
	} else {
		a.Banned = q.Value
	}
	if a.Banned || q.Op == "reset" {
		a.Grants = nil
	}
	if r.updateAccount(q.Target, a) != nil {
		return failed
	}
	for p := range r.clients {
		if p.id == q.Target && !p.validGrant() {
			p.until.Store(0)
			for _, c := range p.children {
				c.mu.Lock()
				c.detach(c)
				c.mu.Unlock()
			}
			p.Close()
		}
	}
	return "Аккаунт обновлён"
}
