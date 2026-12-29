package main

import (
	"crypto/sha256"
	"encoding/hex"
	"fmt"
	"io"
	"maps"
	"os"
	"strconv"
	"time"
)

type storageLimits struct{ MaxMB, QuotaMB, Days, Depth int }

func (s *space) limits() storageLimits {
	l := s.db.Policy.Storage
	if l.Depth == 0 {
		return storageLimits{100, 2048, 7, 150}
	}
	return l
}
func number(v any) int64 { n, _ := strconv.ParseInt(fmt.Sprint(v), 10, 64); return n }
func (s *space) used() int64 {
	var total int64
	for _, m := range s.db.History {
		for _, f := range entries(m) {
			total += number(f["size"])
		}
	}
	return total
}
func (s *space) fits(n int64, except *peer) bool {
	l := s.limits()
	if n > int64(l.MaxMB)<<20 {
		return false
	}
	return n+s.reserved(except)+s.used() <= int64(l.QuotaMB)<<20
}
func (s *space) reserved(except *peer) int64 {
	var n int64
	for _, p := range s.online {
		for _, d := range p.drafts {
			n += number(d.meta["size"])
		}
		if p != except && p.transfer.upload {
			n += p.transfer.size
		}
	}
	return n
}
func (s *space) inventory() M {
	files := []M{}
	for _, m := range s.db.History {
		for _, a := range entries(m) {
			if a["file"] == nil {
				continue
			}
			f := M{}
			for _, k := range []string{"name", "id", "file", "filename", "size", "time", "digest"} {
				f[k] = a[k]
				if k == "name" || k == "id" || k == "time" {
					f[k] = m[k]
				}
			}
			files = append(files, f)
		}
	}
	return M{"limits": s.limits(), "used": s.used(), "files": files}
}
func (s *space) clean(l storageLimits, ids []string, now time.Time) string {
	if l.Depth < 1 || l.Depth > 500 || l.Days < 1 || l.Days > 3650 || l.MaxMB < 1 || l.MaxMB > 1024 || l.QuotaMB < l.MaxMB || l.QuotaMB > 1000000 {
		return "Проверьте ограничения хранилища"
	}
	prev := s.db.Policy.Storage
	history := s.db.History
	trim := max(0, len(history)-l.Depth)
	next := append([]M{}, history[trim:]...)
	remove := append([]M{}, history[:trim]...)
	selected := map[string]bool{}
	for _, id := range ids {
		selected[id] = true
	}
	cutoff := now.Add(-time.Hour * 24 * time.Duration(l.Days)).UnixMilli()
	for i, m := range next {
		if m["attachments"] != nil {
			stamp := number(m["time"])
			list := append([]M{}, entries(m)...)
			changed := false
			for j, a := range list {
				if id, _ := a["file"].(string); id != "" && (selected[id] || stamp > 0 && stamp <= cutoff) {
					remove = append(remove, a)
					list[j] = M{"removed": true, "kind": a["kind"]}
					changed = true
				}
			}
			if changed {
				x := maps.Clone(m)
				x["attachments"] = list
				next[i] = x
			}
			continue
		}
		id, _ := m["file"].(string)
		if id == "" {
			continue
		}
		stamp := max(number(m["time"]), number(m["imported"]))
		if !selected[id] && (stamp == 0 || stamp > cutoff) {
			continue
		}
		remove = append(remove, m)
		x := maps.Clone(m)
		for _, k := range []string{"file", "size", "filename", "thumb", "digest"} {
			delete(x, k)
		}
		x["removed"] = true
		next[i] = x
	}
	if prev == l && len(remove) == 0 {
		return "Нет изменений"
	}
	s.db.History = next
	s.db.Policy.Storage = l
	if s.save() != nil {
		s.db.History = history
		s.db.Policy.Storage = prev
		return "Ошибка сохранения"
	}
	for _, m := range remove {
		s.eraseFile(m)
	}
	for _, p := range s.online {
		if !p.transfer.upload && p.transfer.file != nil {
			for _, m := range remove {
				if m["file"] == p.transfer.id {
					p.fileError()
					break
				}
			}
		}
	}
	s.broadcast(wire(M{"op": "reloadChat", "history": next, "storage": l}))
	return "Хранилище обновлено"
}
func (h *catalog) expire() {
	for {
		h.mu.RLock()
		for _, s := range h.rooms {
			s.mu.Lock()
			for _, p := range s.online {
				p.discardExpired(time.Now())
			}
			s.clean(s.limits(), nil, time.Now())
			s.mu.Unlock()
		}
		h.mu.RUnlock()
		time.Sleep(time.Hour)
	}
}

// Fill digests once for legacy attachments, before accepting connections.
func (s *space) indexFiles() {
	if files, e := os.ReadDir(s.root + "files"); e == nil {
		for _, f := range files {
			n := f.Name()
			if len(n) == 37 && n[32:] == ".part" && fileKey.MatchString(n[:32]) {
				os.Remove(s.root + "files/" + n)
			}
		}
	}
	changed := false
	for _, m := range s.db.History {
		id, _ := m["file"].(string)
		if len(id) != 32 || m["digest"] != nil {
			continue
		}
		if _, err := hex.DecodeString(id); err != nil {
			continue
		}
		f, e := os.Open(s.root + "files/" + id)
		if e != nil {
			continue
		}
		hash := sha256.New()
		n, e := io.Copy(hash, f)
		f.Close()
		if e == nil {
			m["digest"] = hex.EncodeToString(hash.Sum(nil))
			m["size"] = n
			m["imported"] = time.Now().UnixMilli()
			changed = true
		}
	}
	if changed {
		s.save()
	}
}
