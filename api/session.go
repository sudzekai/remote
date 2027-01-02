package main

import (
	"bufio"
	"encoding/json"
	"fmt"
	"net"
	"net/http"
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

func (s *space) scoped(b []byte) []byte {
	if len(b) <= 1 {
		return b
	}
	return append([]byte(`{"serverId":"`+s.id+`",`), b[1:]...)
}
func (p *peer) send(b []byte) {
	if p.parent != nil {
		b = p.space.scoped(b)
	}
	p.enqueue(b)
}
func (p *peer) enqueue(b []byte) {
	select {
	case p.out <- b:
	default:
		p.Close()
	}
}
func (s *space) broadcast(b []byte) {
	if s.clients != nil {
		var scoped []byte
		for p := range s.clients {
			if p.parent == nil {
				p.enqueue(b)
				continue
			}
			if scoped == nil {
				scoped = s.scoped(b)
			}
			p.enqueue(scoped)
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
	if !h.upgrades.add(c) {
		return
	}
	defer h.upgrades.done(c)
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
	p := &peer{browser: browser, space: s, mediaAPI: h.mediaAPI, Conn: c, id: q.Login}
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
	s.mu.Unlock()
	h.connectAPI(p, scan, pair)
}
