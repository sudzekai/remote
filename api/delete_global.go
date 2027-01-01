package main

import (
	"golang.org/x/crypto/bcrypt"
	"maps"
	"os"
	"time"
)

// Called with the catalog read lock and directory lock. Keep authentication
// outside the directory lock and recheck the account and session before commit.
func (h *catalog) deleteSelf(p *peer, password string) bool {
	r := h.root
	u := r.db.Users[p.id]
	if p.id == h.owner || len(password) < 8 || len(password) > 72 {
		return false
	}
	select {
	case slots <- struct{}{}:
	default:
		return false
	}
	r.mu.Unlock()
	ok := bcrypt.CompareHashAndPassword([]byte(u.Hash), []byte(password)) == nil
	r.mu.Lock()
	<-slots
	a := r.db.Users[p.id]
	if !ok || a.UID != u.UID || a.Hash != u.Hash || a.Banned || !p.validGrant() {
		return false
	}
	copies := map[*space]state{}
	removed := map[*space][]M{}
	for _, s := range h.rooms {
		s.mu.Lock()
		defer s.mu.Unlock()
		if _, ok := s.db.Users[p.id]; !ok {
			continue
		}
		s.trackCalls(time.Now(), true)
		next := s.db
		next.Users = maps.Clone(next.Users)
		delete(next.Users, p.id)
		next.History = nil
		for _, m := range s.db.History {
			if m["id"] == p.id {
				removed[s] = append(removed[s], m)
			} else {
				next.History = append(next.History, m)
			}
		}
		copies[s] = next
	}
	tx, e := h.sql.Begin()
	if e != nil {
		return false
	}
	defer tx.Rollback()
	if _, e = tx.Exec("DELETE FROM remote_accounts WHERE uid=?", a.UID); e != nil {
		return false
	}
	for s, next := range copies {
		tmp := newSpace(h.sql, s.id, next)
		tmp.unified = true
		if tmp.persist(tx, false) != nil {
			return false
		}
	}
	if tx.Commit() != nil {
		return false
	}
	delete(r.db.Users, p.id)
	for device := range r.clients {
		if device.id != p.id {
			continue
		}
		device.until.Store(0)
		for _, c := range device.children {
			c.detach(c)
		}
		device.send(wire(M{"op": "accountDeleted"}))
		device.send(nil)
	}
	for s, next := range copies {
		s.db = next
		for _, m := range removed[s] {
			s.eraseFile(m)
		}
		s.broadcast(wire(M{"op": "userDeleted", "id": p.id}))
		s.presence()
	}
	for _, dir := range []string{"avatars/", "banners/"} {
		os.Remove(r.root + dir + p.id + ".jpg")
	}
	events.record("user", rootID, p.id, "deleteSelf", "удаление аккаунта")
	return true
}
