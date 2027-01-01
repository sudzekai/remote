package main

import (
	"database/sql"
	"log"
	"time"
)

// All transitions are serialized by the room mutex. Only elapsed time is
// persisted, so downtime never becomes part of the next call.
type callStats struct {
	started, checkpoint time.Time
	total, messages     int64
	active              map[string]time.Time
	dirty               map[string]bool
}

func (s *space) writeMember(tx *sql.Tx, id string, u account) error {
	if s.unified && id == *admin {
		return nil
	}
	data, e := s.memberData(u)
	if e != nil {
		return e
	}
	_, e = tx.Exec("UPDATE remote_members SET profile=? WHERE server_id=? AND login=?", data, s.id, id)
	return e
}

func (s *space) loadStats() error {
	c := &s.calls
	err := s.sql.QueryRow("SELECT voice_ms,messages FROM remote_stats WHERE server_id=?", s.id).Scan(&c.total, &c.messages)
	if err != sql.ErrNoRows {
		return err
	}
	tx, err := s.sql.Begin()
	if err != nil {
		return err
	}
	defer tx.Rollback()
	for _, m := range s.db.History {
		id, _ := m["id"].(string)
		if u, ok := s.db.Users[id]; ok {
			u.Messages++
			s.db.Users[id] = u
		}
		c.messages++
	}
	for id, u := range s.db.Users {
		if u.Messages > 0 {
			if err = s.writeMember(tx, id, u); err != nil {
				return err
			}
		}
	}
	if _, err = tx.Exec("INSERT INTO remote_stats (server_id,voice_ms,messages) VALUES (?,0,?)", s.id, c.messages); err != nil {
		return err
	}
	return tx.Commit()
}

func elapsedMS(now, start time.Time) int64 {
	if start.IsZero() || now.Before(start) {
		return 0
	}
	return now.Sub(start).Milliseconds()
}
func (s *space) voiceTotal(id string, now time.Time) int64 {
	return s.db.Users[id].VoiceMS + elapsedMS(now, s.calls.active[id])
}
func (s *space) callSnapshot(now time.Time) M {
	c := &s.calls
	return M{"active": !c.started.IsZero(), "callMs": elapsedMS(now, c.started), "totalMs": c.total + elapsedMS(now, c.checkpoint), "messages": c.messages}
}

func (s *space) trackCalls(now time.Time, checkpoint bool) {
	if s.deleted {
		return
	}
	c := &s.calls
	if c.active == nil {
		c.active = map[string]time.Time{}
		c.dirty = map[string]bool{}
	}
	changed := false
	for id, start := range c.active {
		p := s.online[id]
		leaving := p == nil || !p.voice
		if !leaving && !checkpoint {
			continue
		}
		if u, ok := s.db.Users[id]; ok {
			u.VoiceMS += elapsedMS(now, start)
			s.db.Users[id] = u
			c.dirty[id] = true
		}
		if leaving {
			delete(c.active, id)
		} else {
			c.active[id] = now
		}
		changed = true
	}
	for id, p := range s.online {
		if p.voice && c.active[id].IsZero() {
			c.active[id] = now
		}
	}
	if len(c.active) > 0 && c.started.IsZero() {
		c.started = now
		c.checkpoint = now
	}
	if changed {
		c.total += elapsedMS(now, c.checkpoint)
		c.checkpoint = now
		if len(c.active) == 0 {
			c.started = time.Time{}
			c.checkpoint = time.Time{}
		}
	}
	if !changed && len(c.dirty) == 0 {
		return
	}
	if err := s.flushStats(); err != nil {
		log.Print("cannot save voice statistics")
		return
	}
	clear(c.dirty)
}
func (s *space) flushStats() error {
	tx, e := s.sql.Begin()
	if e != nil {
		return e
	}
	defer tx.Rollback()
	for id := range s.calls.dirty {
		if u, ok := s.db.Users[id]; ok {
			if e = s.writeMember(tx, id, u); e != nil {
				return e
			}
		}
	}
	if _, e = tx.Exec("UPDATE remote_stats SET voice_ms=? WHERE server_id=?", s.calls.total, s.id); e != nil {
		return e
	}
	return tx.Commit()
}
