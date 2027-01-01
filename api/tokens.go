package main

import (
	"crypto/rand"
	"crypto/sha256"
	"encoding/hex"
	"maps"
	"strings"
	"time"
)

const accessAge = 10 * time.Minute
const refreshAge = 30 * 24 * time.Hour
const invalidSession = "Сессия истекла или отозвана. Войдите снова."

type grant struct {
	MediaIdentity                 string `json:",omitempty"`
	Access, Refresh, Previous     string
	Created, Used, Until, Expires int64
	Browser                       bool
}
type tokenPair struct {
	Access   string `json:"access"`
	Refresh  string `json:"refresh,omitempty"`
	Lifetime int64  `json:"lifetime"`
}

func digestToken(t string) string {
	sum := sha256.Sum256([]byte(t))
	return hex.EncodeToString(sum[:])
}
func tokenID(t string) string {
	parts := strings.Split(t, "~")
	if len(parts) != 4 {
		return ""
	}
	return parts[2]
}
func (h *catalog) tokenRoom(t string) (*space, string) {
	parts := strings.Split(t, "~")
	if len(parts) != 4 || len(t) > 220 || parts[0] == "" || !valid.MatchString(parts[1]) {
		return nil, ""
	}
	if h.root != nil {
		if parts[0] != rootID {
			return nil, ""
		}
		return h.root, parts[1]
	}
	return h.lookup("", parts[0]), parts[1]
}

// All grant operations run under the room lock. Commit before returning credentials.
func (s *space) storeGrants(login string, grants map[string]grant) bool {
	u, ok := s.db.Users[login]
	if !ok || s.deleted || s.sql == nil {
		return false
	}
	u.Grants = grants
	if s.updateAccount(login, u) != nil {
		return false
	}
	for device := range s.clients {
		if device.id != login {
			continue
		}
		if _, ok := grants[device.sid]; !ok && device.until.Load() != 0 {
			device.until.Store(0)
			for _, c := range device.children {
				c.mu.Lock()
				c.detach(c)
				c.mu.Unlock()
			}
			if device.sid != "" {
				device.SetReadDeadline(time.Now())
			}
		}
	}
	return true
}
func (s *space) revokeGrant(login, id string) bool {
	gs := maps.Clone(s.db.Users[login].Grants)
	if _, ok := gs[id]; !ok {
		return false
	}
	delete(gs, id)
	return s.storeGrants(login, gs)
}
func (s *space) access(login, t string, browser bool) (grant, bool) {
	u := s.db.Users[login]
	g, ok := u.Grants[tokenID(t)]
	return g, ok && !s.deleted && !u.Banned && g.Browser == browser && g.Until > time.Now().UnixMilli() && g.Access == digestToken(t)
}
func (s *space) issue(login, refresh string, browser bool) (tokenPair, bool) {
	u, exists := s.db.Users[login]
	if !exists || s.deleted || u.Banned {
		return tokenPair{}, false
	}
	now := time.Now()
	gs := maps.Clone(u.Grants)
	if gs == nil {
		gs = map[string]grant{}
	}
	for k, v := range gs {
		if v.Expires <= now.UnixMilli() {
			delete(gs, k)
		}
	}
	id := newID()
	g := grant{Created: now.UnixMilli(), Browser: browser}
	if refresh != "" {
		id = tokenID(refresh)
		var ok bool
		g, ok = gs[id]
		if !ok || g.Browser != browser {
			return tokenPair{}, false
		}
		hash := digestToken(refresh)
		if g.Refresh != hash {
			if g.Previous == hash && s.revokeGrant(login, id) {
				if p := s.online[login]; p != nil && p.sid == id {
					p.Close()
				}
			}
			return tokenPair{}, false
		}
		g.Previous = g.Refresh
	} else if len(gs) >= 12 {
		oldest := ""
		for key, v := range gs {
			if oldest == "" || v.Used < gs[oldest].Used {
				oldest = key
			}
		}
		delete(gs, oldest)
	}
	prefix := s.id + "~" + login + "~" + id + "~"
	pair := tokenPair{Access: prefix + rand.Text(), Refresh: prefix + rand.Text(), Lifetime: int64(accessAge / time.Second)}
	g.Access = digestToken(pair.Access)
	g.Refresh = digestToken(pair.Refresh)
	g.Used = now.UnixMilli()
	g.Until = now.Add(accessAge).UnixMilli()
	g.Expires = now.Add(refreshAge).UnixMilli()
	gs[id] = g
	if !s.storeGrants(login, gs) {
		return tokenPair{}, false
	}
	return pair, true
}
func (p *peer) validGrant() bool {
	if p.parent != nil {
		return p.parent.until.Load() > time.Now().UnixMilli()
	}
	g, ok := p.db.Users[p.id].Grants[p.sid]
	return ok && g.Until > time.Now().UnixMilli()
}
func (p *peer) armExpiry() {
	if p.expiry != nil {
		p.expiry.Stop()
	}
	g := p.db.Users[p.id].Grants[p.sid]
	p.until.Store(g.Until)
	p.expiry = time.AfterFunc(time.Until(time.UnixMilli(g.Until)), func() {
		p.mu.Lock()
		defer p.mu.Unlock()
		if (p.online[p.id] == p || p.clients[p]) && !p.validGrant() {
			p.Close()
		}
	})
}
func (p *peer) sessionAction(q request) bool {
	switch q.Op {
	case "refresh":
		if p.browser || p.sid == "" || tokenID(q.Refresh) != p.sid {
			return true
		}
		pair, ok := p.issue(p.id, q.Refresh, false)
		if !ok {
			p.Close()
			return true
		}
		p.armExpiry()
		p.send(wire(M{"op": "tokens", "tokens": pair}))
	case "logout", "sessions", "revoke":
		if q.Op == "logout" {
			if !p.revokeGrant(p.id, p.sid) {
				p.result("logout", "Не удалось завершить сеанс", false)
				return true
			}
			p.send(wire(M{"op": "signedOut"}))
			p.send(nil)
			return true
		}
		if q.Op == "revoke" && q.Target != p.sid && !p.revokeGrant(p.id, q.Target) {
			p.result("revoke", "Сессия не найдена или недоступна", false)
		}
		rows := []M{}
		for id, g := range p.db.Users[p.id].Grants {
			if g.Expires > time.Now().UnixMilli() {
				rows = append(rows, M{"id": id, "browser": g.Browser, "current": id == p.sid, "used": g.Used, "created": g.Created, "expires": g.Expires})
			}
		}
		p.send(wire(M{"op": "sessions", "items": rows}))
	default:
		return false
	}
	return true
}
