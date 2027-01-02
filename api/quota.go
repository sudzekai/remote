package main

import (
	"fmt"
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
	seen := map[string][]os.FileInfo{}
	for _, m := range s.db.History {
		for _, f := range entries(m) {
			id, _ := f["file"].(string)
			digest, _ := f["digest"].(string)
			if fileKey.MatchString(id) && digest != "" {
				if info, e := os.Stat(s.root + "files/" + id); e == nil {
					duplicate := false
					for _, prev := range seen[digest] {
						if os.SameFile(prev, info) {
							duplicate = true
							break
						}
					}
					if duplicate {
						continue
					}
					seen[digest] = append(seen[digest], info)
					total += info.Size()
					continue
				}
			}
			total += number(f["size"])
		}
	}
	return total
}
func (s *space) fits(n int64) bool {
	l := s.limits()
	if n > int64(l.MaxMB)<<20 {
		return false
	}
	return n+s.reserved()+s.used() <= int64(l.QuotaMB)<<20
}
func (s *space) reserved() int64 {
	var n int64
	counted := map[*stagedFile]bool{}
	for _, u := range s.uploads {
		counted[u.file] = true
		n += number(u.file.meta["size"])
	}
	for _, p := range s.listeners() {
		for _, d := range p.drafts {
			if !counted[d] {
				n += number(d.meta["size"])
			}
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
	page := historyPage(next, request{})
	page["op"] = "reloadChat"
	page["storage"] = l
	event := wire(page)
	for _, p := range s.listeners() {
		if p.parent == nil || p.visibleRoom {
			p.send(event)
		}
	}
	return "Хранилище обновлено"
}
func (h *catalog) expire(stop <-chan struct{}) {
	for {
		h.mu.RLock()
		for _, s := range h.rooms {
			s.mu.Lock()
			for _, p := range s.listeners() {
				p.discardExpired(time.Now())
			}
			s.expireUploads(time.Now())
			s.clean(s.limits(), nil, time.Now())
			s.mu.Unlock()
		}
		h.mu.RUnlock()
		select {
		case <-stop:
			return
		case <-time.After(time.Hour):
		}
	}
}

// Verify stored files and fill missing digests before accepting connections.
func (s *space) indexFiles() {
	if files, e := os.ReadDir(s.root + "files"); e == nil {
		for _, f := range files {
			n := f.Name()
			if len(n) == 37 && n[32:] == ".part" && fileKey.MatchString(n[:32]) {
				os.Remove(s.root + "files/" + n)
			}
		}
	}
	s.compactFiles()
}
