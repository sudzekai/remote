package main

import (
	"crypto/rand"
	"crypto/sha256"
	"embed"
	"encoding/json"
	"io/fs"
	"net"
	"net/http"
	"strings"
	"sync"
	"time"

	"github.com/gorilla/websocket"
)

//go:embed web
var browserFiles embed.FS

const cookieName = "__Secure-RemoteWeb"
const sessionAge = 14 * 24 * time.Hour

type webLogin struct {
	room            *space
	login, verified string
	expiry          time.Time
	socket          *webSocket
}
type browserSessions struct {
	sync.Mutex
	entries map[[32]byte]*webLogin
}

func (b *browserSessions) revoke(key [32]byte) {
	if s := b.entries[key]; s != nil {
		delete(b.entries, key)
		if s.socket != nil {
			s.socket.Close()
		}
	}
}

type webSocket struct {
	net.Conn
	ws   *websocket.Conn
	data []byte
}

func (c *webSocket) replaced() {
	c.ws.WriteControl(websocket.CloseMessage, websocket.FormatCloseMessage(4001, "Another session"), time.Now().Add(150*time.Millisecond))
	c.Close()
}
func (c *webSocket) Scan() bool {
	kind, data, err := c.ws.ReadMessage()
	if err != nil || kind != websocket.TextMessage {
		return false
	}
	c.data = data
	return true
}
func (c *webSocket) Bytes() []byte { return c.data }
func (c *webSocket) Write(data []byte) (int, error) {
	if err := c.ws.WriteMessage(websocket.TextMessage, data); err != nil {
		return 0, err
	}
	return len(data), nil
}
func (c *webSocket) SetWriteDeadline(t time.Time) error { return c.ws.SetWriteDeadline(t) }
func (c *webSocket) SetReadDeadline(t time.Time) error  { return c.ws.SetReadDeadline(t) }

func (h *catalog) webRoutes(mux *http.ServeMux) {
	b := browserSessions{entries: make(map[[32]byte]*webLogin)}
	mux.HandleFunc("/web/files/", func(w http.ResponseWriter, r *http.Request) {
		var p *peer
		if t, ok := strings.CutPrefix(r.Header.Get("Authorization"), "Bearer "); ok {
			if x, found := fileSessions.Load(t); found {
				p = x.(*peer)
			}
		} else if c, e := r.Cookie(cookieName); e == nil {
			if origin := r.Header.Get("Origin"); (r.Method != "GET" && r.Method != "HEAD" || origin != "") && origin != "https://"+r.Host {
				http.Error(w, "Origin", 403)
				return
			}
			b.Lock()
			s := b.entries[sha256.Sum256([]byte(c.Value))]
			if s != nil && time.Now().Before(s.expiry) && s.socket != nil {
				s.room.mu.Lock()
				if x := s.room.online[s.login]; x != nil && x.Conn == s.socket && s.room.db.Users[s.login].Hash == s.verified {
					p = x
				}
				s.room.mu.Unlock()
			}
			b.Unlock()
		}
		if p == nil {
			http.Error(w, "Войдите снова", 401)
			return
		}
		p.serveFile(w, r, strings.TrimPrefix(r.URL.Path, "/web/files/"))
	})
	files, _ := fs.Sub(browserFiles, "web")
	static := http.StripPrefix("/web/", http.FileServer(http.FS(files)))
	mux.HandleFunc("/web/", func(w http.ResponseWriter, r *http.Request) {
		w.Header().Set("X-Content-Type-Options", "nosniff")
		w.Header().Set("Content-Security-Policy", "default-src 'self'; script-src 'self' 'wasm-unsafe-eval'; style-src 'self' 'unsafe-inline'; img-src 'self' data: blob:; media-src 'self' blob:; connect-src 'self' wss://"+r.Host+"; object-src 'none'; frame-ancestors 'none'; base-uri 'none'; form-action 'self'")
		w.Header().Set("Referrer-Policy", "no-referrer")
		w.Header().Set("Cache-Control", "no-cache")
		path := strings.TrimPrefix(r.URL.Path, "/web/")
		if path != "session" && path != "socket" {
			if path != "" && strings.HasSuffix(path, "/") {
				http.NotFound(w, r)
				return
			}
			static.ServeHTTP(w, r)
			return
		}
		w.Header().Set("Cache-Control", "no-store")
		if r.Header.Get("Origin") != "https://"+r.Host {
			http.Error(w, "Origin", 403)
			return
		}
		var token string
		if c, e := r.Cookie(cookieName); e == nil {
			token = c.Value
		}
		key := sha256.Sum256([]byte(token))
		setCookie := func(value string, age int) {
			http.SetCookie(w, &http.Cookie{Name: cookieName, Value: value, Path: "/web/", HttpOnly: true, Secure: true, SameSite: http.SameSiteStrictMode, MaxAge: age})
		}
		if path == "session" && r.Method != "PUT" {
			if r.Method == "DELETE" {
				b.Lock()
				b.revoke(key)
				b.Unlock()
				setCookie("", -1)
				w.WriteHeader(204)
				return
			}
			if r.Method != "POST" {
				http.Error(w, "POST required", 405)
				return
			}
			var q request
			if json.NewDecoder(http.MaxBytesReader(w, r.Body, 4096)).Decode(&q) != nil || (q.Op != "login" && q.Op != "register") {
				http.Error(w, "Проверьте данные", 400)
				return
			}
			q.Login = strings.ToLower(strings.TrimSpace(q.Login))
			room := h.resolve(strings.TrimSpace(q.Server))
			if room == nil {
				http.Error(w, "Укажите имя сервера", 404)
				return
			}
			var hash string
			if msg := room.auth(q, &hash); msg != "" {
				http.Error(w, msg, 401)
				return
			}
			b.Lock()
			defer b.Unlock()
			for k, v := range b.entries {
				if time.Now().After(v.expiry) || k == key || (v.room == room && v.login == q.Login) {
					b.revoke(k)
				}
			}
			if len(b.entries) >= 4096 {
				http.Error(w, "Сервер занят", 503)
				return
			}
			value := rand.Text()
			newKey := sha256.Sum256([]byte(value))
			time.AfterFunc(sessionAge, func() { b.Lock(); defer b.Unlock(); b.revoke(newKey) })
			b.entries[newKey] = &webLogin{room: room, login: q.Login, verified: hash, expiry: time.Now().Add(sessionAge)}
			setCookie(value, int(sessionAge.Seconds()))
			w.WriteHeader(204)
			return
		}
		b.Lock()
		s := b.entries[key]
		b.Unlock()
		if s == nil || time.Now().After(s.expiry) {
			http.Error(w, "Войдите снова", 401)
			return
		}
		s.room.mu.Lock()
		u := s.room.db.Users[s.login]
		valid := !s.room.deleted && !u.Banned && u.Hash == s.verified
		s.room.mu.Unlock()
		if !valid {
			http.Error(w, "Войдите снова", 401)
			return
		}
		if path == "session" {
			w.WriteHeader(204)
			return
		}
		up := websocket.Upgrader{HandshakeTimeout: 5 * time.Second}
		ws, err := up.Upgrade(w, r, nil)
		if err != nil {
			return
		}
		ws.SetReadLimit(270000)
		c := &webSocket{Conn: ws.UnderlyingConn(), ws: ws}
		defer c.Close()
		b.Lock()
		if b.entries[key] != s {
			b.Unlock()
			return
		}
		if s.socket != nil {
			s.socket.replaced()
		}
		s.socket = c
		b.Unlock()
		defer func() {
			b.Lock()
			if s.socket == c {
				s.socket = nil
			}
			b.Unlock()
		}()

		h.joinRoom(c, c, s.room, request{Op: "login", Login: s.login}, s.verified, true)
	})
}
