package main

import (
	"embed"
	"encoding/json"
	"io/fs"
	"net"
	"net/http"
	"strings"
	"time"

	"github.com/gorilla/websocket"
)

//go:embed web
var browserFiles embed.FS

const cookieName = "__Secure-RemoteWeb"
const refreshCookie = "__Secure-RemoteRefresh"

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

	mux.HandleFunc("/web/files/", func(w http.ResponseWriter, r *http.Request) {
		var p *peer
		t, bearer := strings.CutPrefix(r.Header.Get("Authorization"), "Bearer ")
		if !bearer {
			if c, e := r.Cookie(cookieName); e == nil {
				t = c.Value
			}
			if origin := r.Header.Get("Origin"); (r.Method != "GET" && r.Method != "HEAD" || origin != "") && origin != "https://"+r.Host {
				http.Error(w, "Origin", 403)
				return
			}
		}
		if h.root != nil {
			p = h.filePeer(t, r.Header.Get("X-Remote-Server"))
		} else if room, login := h.tokenRoom(t); room != nil {
			room.mu.Lock()
			if _, ok := room.access(login, t, !bearer); ok {
				if live := room.online[login]; live != nil && live.sid == tokenID(t) {
					p = live
				}
			}
			room.mu.Unlock()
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
		cookie := func(name string) string {
			if c, e := r.Cookie(name); e == nil {
				return c.Value
			}
			return ""
		}
		access, refresh := cookie(cookieName), cookie(refreshCookie)
		setPair := func(pair tokenPair) {
			set := func(name, path, value string, ttl time.Duration) {
				age := int(ttl.Seconds())
				if value == "" {
					age = -1
				}
				http.SetCookie(w, &http.Cookie{Name: name, Value: value, Path: path, HttpOnly: true, Secure: true, SameSite: http.SameSiteStrictMode, MaxAge: age})
			}
			set(cookieName, "/web/", pair.Access, accessAge)
			set(refreshCookie, "/web/session", pair.Refresh, refreshAge)
		}
		room, login := h.tokenRoom(access)
		if path == "session" {
			if r.Method == "DELETE" {
				if refresh != "" {
					room, login = h.tokenRoom(refresh)
				}
				if room != nil {
					room.mu.Lock()
					id := tokenID(access)
					if refresh != "" {
						id = tokenID(refresh)
					}
					g, exists := room.db.Users[login].Grants[id]
					if exists && g.Browser && (g.Refresh == digestToken(refresh) || g.Access == digestToken(access)) {
						if !room.revokeGrant(login, id) {
							room.mu.Unlock()
							http.Error(w, "Ошибка выхода", 500)
							return
						}
						if p := room.online[login]; p != nil && p.sid == id {
							p.Close()
						}
					}
					room.mu.Unlock()
				}
				setPair(tokenPair{})
				w.WriteHeader(204)
				return
			}
			if r.Method == "POST" {
				var q request
				if json.NewDecoder(http.MaxBytesReader(w, r.Body, 4096)).Decode(&q) != nil || (q.Op != "login" && q.Op != "register") {
					http.Error(w, "Проверьте данные", 400)
					return
				}
				q.Login = strings.ToLower(strings.TrimSpace(q.Login))
				room = h.root
				if room == nil {
					room = h.resolve(strings.TrimSpace(q.Server))
				}
				if room == nil {
					http.Error(w, "Укажите имя сервера", 404)
					return
				}
				var hash string
				if msg := room.auth(q, &hash); msg != "" {
					http.Error(w, msg, 401)
					return
				}
				room.mu.Lock()
				defer room.mu.Unlock()
				if room.db.Users[q.Login].Hash != hash {
					http.Error(w, invalidSession, 401)
					return
				}
				pair, ok := room.issue(q.Login, "", true)
				if !ok {
					http.Error(w, "Сервер занят", 503)
					return
				}
				setPair(pair)
				w.WriteHeader(204)
				return
			}
			if r.Method != "PUT" {
				http.Error(w, "Method", 405)
				return
			}
			if room != nil {
				room.mu.Lock()
				g, ok := room.access(login, access, true)
				room.mu.Unlock()
				if ok && g.Until > time.Now().Add(2*time.Minute).UnixMilli() {
					w.WriteHeader(204)
					return
				}
			}
			room, login = h.tokenRoom(refresh)
			if room != nil && refresh != "" {
				room.mu.Lock()
				defer room.mu.Unlock()
				if pair, ok := room.issue(login, refresh, true); ok {
					if p := room.online[login]; p != nil && p.sid == tokenID(refresh) {
						p.armExpiry()
					}
					setPair(pair)
					w.WriteHeader(204)
					return
				}
			}
			http.Error(w, invalidSession, 401)
			return
		}
		if room == nil {
			http.Error(w, invalidSession, 401)
			return
		}
		room.mu.Lock()
		_, valid := room.access(login, access, true)
		room.mu.Unlock()
		if !valid {
			http.Error(w, invalidSession, 401)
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
		h.joinRoom(c, c, room, request{Op: "resume", Login: login, Access: access, Automatic: r.URL.Query().Get("auto") == "1"}, "", true)
	})
}
