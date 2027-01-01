package main

import (
	"bufio"
	"encoding/json"
	"fmt"
	"net"
	"net/http"
	"os"
	"strings"
	"sync/atomic"
	"time"

	w "github.com/pion/webrtc/v4"
	"remote/internal/rtc"
)

type peer struct {
	visibleRoom               bool
	parent                    *peer
	children                  map[string]*peer
	viewing                   string
	until                     atomic.Int64
	public                    []byte
	voiceSession              string
	keySent                   bool
	sid                       string
	expiry                    *time.Timer
	drafts                    map[string]*stagedFile
	transfers                 int
	live, once                map[string]bool
	browser                   bool
	sendScreen, sendCam, deaf bool
	media                     *rtc.Session
	mediaID                   string
	mediaAPI                  *w.API
	previewUntil              time.Time
	activeAt                  time.Time
	*space
	net.Conn
	out            chan []byte
	id             string
	voice, mute    bool
	screen, camera bool
	changed        time.Time
}

func (p *peer) send(b []byte) {
	if p.parent != nil && len(b) > 1 {
		b = append([]byte(`{"serverId":"`+p.space.id+`",`), b[1:]...)
	}
	select {
	case p.out <- b:
	default:
		p.Close()
	}
}
func (s *space) broadcast(b []byte) {
	if s.clients != nil {
		for p := range s.clients {
			p.send(b)
		}
		return
	}
	for _, p := range s.online {
		p.send(b)
	}
}
func (h *catalog) room(w http.ResponseWriter, r *http.Request) {
	if r.Header.Get("Upgrade") != "remote-v1" || r.Header.Get("Origin") != "" {
		http.Error(w, "Upgrade required", 426)
		return
	}
	w.Header().Set("X-Remote-Version", release)
	if !compatible(r.Header.Get("X-Remote-Version")) {
		http.Error(w, "Incompatible Remote version", http.StatusConflict)
		return
	}
	c, rw, e := w.(http.Hijacker).Hijack()
	if e != nil {
		return
	}
	defer c.Close()
	fmt.Fprintf(c, "HTTP/1.1 101 Switching Protocols\r\nConnection: Upgrade\r\nUpgrade: remote-v1\r\nX-Remote-Version: %s\r\n\r\n", release)
	c.SetDeadline(time.Now().Add(15 * time.Second))
	scan := bufio.NewScanner(rw.Reader)
	scan.Buffer(make([]byte, 4096), 4<<20)
	var q request
	if !scan.Scan() || len(scan.Bytes()) > 2048 || json.Unmarshal(scan.Bytes(), &q) != nil {
		return
	}
	q.Login = strings.ToLower(strings.TrimSpace(q.Login))
	fail := func(t string) {
		events.record("error", "", "", "connect", t)
		c.Write(wire(M{"op": "error", "text": t}))
	}
	if q.Op == "adminLogin" {
		h.control(c, scan, q)
		return
	}
	s := h.root
	if s == nil {
		s = h.lookup(q.Server, q.ServerID)
	}
	if s == nil {
		fail("Сервер не найден")
		return
	}
	if q.Op == "lookup" {
		s.mu.Lock()
		name, id, icon := s.db.Name, s.id, s.brand.Icon
		s.mu.Unlock()
		c.Write(wire(M{"op": "serverInfo", "icon": icon, "name": name, "serverId": id}))
		return
	}
	var verified string
	if q.Op != "resume" {
		if msg := s.auth(q, &verified); msg != "" {
			fail(msg)
			return
		}
	} else if !valid.MatchString(q.Login) || (q.Access == "" && q.Refresh == "") {
		fail(invalidSession)
		return
	}
	q.Password = ""
	h.joinRoom(c, scan, s, q, verified, false)
}

type roomReader interface {
	Scan() bool
	Bytes() []byte
}

func (h *catalog) joinRoom(c net.Conn, scan roomReader, s *space, q request, verified string, browser bool) {
	fail := func(t string) {
		c.Write(wire(M{"op": "error", "text": t, "expired": t == invalidSession || t == "Доступ закрыт"}))
	}
	p := &peer{browser: browser, space: s, mediaAPI: h.mediaAPI, Conn: c, out: make(chan []byte, 64), id: q.Login}
	s.mu.Lock()
	if s.deleted || s.db.Users[p.id].Banned || verified != "" && verified != s.db.Users[p.id].Hash {
		s.mu.Unlock()
		fail("Доступ закрыт")
		return
	}
	var pair tokenPair

	var ok bool
	if q.Op == "resume" {
		g, valid := s.access(p.id, q.Access, browser)
		id := tokenID(q.Access)
		if !valid {
			id = tokenID(q.Refresh)
		}
		if old := s.online[p.id]; h.root == nil && q.Automatic && old != nil && old.sid != id && (valid || !browser && q.Refresh != "" && s.db.Users[p.id].Grants[id].Refresh == digestToken(q.Refresh)) {
			s.mu.Unlock()
			fail("Аккаунт открыт на другом устройстве")
			return
		}
		if valid {
			pair = tokenPair{Access: q.Access, Lifetime: (g.Until - time.Now().UnixMilli()) / 1000}
			ok = true
		} else if !browser && q.Refresh != "" {
			pair, ok = s.issue(p.id, q.Refresh, false)
		}
	} else if verified != "" && !browser {
		pair, ok = s.issue(p.id, "", false)
	}
	if !ok {
		s.mu.Unlock()
		fail(invalidSession)
		return
	}
	p.sid = tokenID(pair.Access)
	if h.root != nil {
		s.mu.Unlock()
		h.connectAPI(p, scan, pair)
		return
	}
	p.armExpiry()
	if old := s.online[p.id]; old != nil {
		if socket, ok := old.Conn.(*webSocket); ok {
			socket.replaced()
		} else {
			old.Close()
		}
	}
	s.online[p.id] = p
	events.record("user", s.id, p.id, q.Op, "подключение")
	s.visit(p.id)
	go func() {
		for b := range p.out {
			if b == nil {
				c.Close()
				return
			}
			c.SetWriteDeadline(time.Now().Add(6 * time.Second))
			if _, e := c.Write(b); e != nil {
				c.Close()
				return
			}
		}
	}()
	welcome := M{"op": "welcome", "serverId": s.id, "id": p.id, "admin": s.isAdmin(p.id), "creator": p.id == *admin, "storage": s.limits(), "history": s.db.History, "name": s.db.Name}
	if !browser {
		welcome["tokens"] = pair
	}
	p.send(wire(welcome))
	p.send(s.brandEvent())
	s.presence()
	for id := range s.db.Users {
		if _, e := os.Stat(s.root + "avatars/" + id + ".jpg"); e == nil {
			p.send(s.imageEvent(id, "avatar"))
		}
	}
	s.mu.Unlock()
	defer func() {
		s.mu.Lock()
		defer s.mu.Unlock()
		if s.online[p.id] == p {
			delete(s.online, p.id)
			events.record("user", s.id, p.id, "disconnect", "выход")
			if !s.deleted {
				s.visit(p.id)
			}
			s.presence()
		}
		if p.expiry != nil {
			p.expiry.Stop()
		}
		p.stopMedia()
		p.discardExpired(time.Time{})
		close(p.out)
	}()
	window := time.Now()
	bytes, events, controls := 0, 0, 0
	for {
		c.SetReadDeadline(time.Now().Add(55 * time.Second))
		if !scan.Scan() {
			return
		}
		b := scan.Bytes()
		if len(b) == 0 {
			continue
		}
		if time.Since(window) >= time.Second {
			window = time.Now()
			bytes, events, controls = 0, 0, 0
		}
		bytes += len(b)
		events++
		if b[0] == '{' {
			controls++
		}
		if bytes > 16<<20 || events > 400 || controls > 20 {
			return
		}
		s.mu.Lock()
		if s.deleted || s.online[p.id] != p || s.db.Users[p.id].Banned || !p.validGrant() {
			s.mu.Unlock()
			return
		}
		p.handle(b)
		s.mu.Unlock()
	}
}
