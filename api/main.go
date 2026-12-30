package main

import (
	"bufio"
	"encoding/json"
	"flag"
	"fmt"
	w "github.com/pion/webrtc/v4"
	"golang.org/x/crypto/bcrypt"
	"log"
	"net"
	"net/http"
	"os"
	"os/signal"
	"regexp"
	"remote/internal/rtc"
	"sort"
	"strings"
	"syscall"

	"time"
)

type M = map[string]any
type account struct {
	VoiceMS, Messages int64
	Limits            map[string]int64
	Color             int
	Created, LastSeen int64
	Name, Hash        string
	Banned            bool
	Admin             bool
}
type state struct {
	Policy  registrationPolicy
	Name    string
	Closed  bool
	Users   map[string]account
	History []M
}
type request struct {
	Type, SDP, Session  string
	Reply               string
	Rotation            rotation
	Live, Stills        []string
	Video               videoLimits
	Deaf                bool
	Storage             storageLimits
	Files               []string
	Mode, Code, Feature string
	Seconds             int64
	Color               int
	Server, ServerID    string

	Size                                    int64
	Op, Login, Password, Name, Text, Target string
	Value                                   bool
}
type peer struct {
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
	transfer transfer
	net.Conn
	out            chan []byte
	id             string
	voice, mute    bool
	screen, camera bool
	changed        time.Time
}

var (
	admin    = flag.String("admin", "remote_owner", "server creator login")
	title    = flag.String("name", "Remote", "initial server name")
	listen   = flag.String("listen", "127.0.0.1:8782", "HTTP bind")
	engine   = flag.String("db", "sqlite", "sqlite or mysql")
	filename = flag.String("sqlite", "remote.db", "SQLite database filename")
	mysqlDSN = flag.String("mysql", "", "MySQL DSN, alternatively REMOTE_MYSQL_DSN")
	valid    = regexp.MustCompile("^[a-z0-9_.-]{3,32}$")
	slots    = make(chan struct{}, 4)
)

func main() {
	udp := flag.String("rtc-listen", "0.0.0.0:8785", "WebRTC UDP4 listen address")
	public := flag.String("rtc-public-ip", os.Getenv("REMOTE_RTC_PUBLIC_IP"), "additional public IPv4 when behind NAT")
	flag.Parse()
	conn, err := net.ListenPacket("udp4", *udp)
	if err != nil {
		log.Fatal(err)
	}
	muxUDP := w.NewICEUDPMux(nil, conn)
	defer muxUDP.Close()
	api, err := rtc.API(muxUDP, *public, false)
	if err != nil {
		log.Fatal(err)
	}
	log.Printf("WebRTC SFU UDP %s", conn.LocalAddr())
	if !valid.MatchString(*admin) || !validName(*title) {
		log.Fatal("invalid configuration")
	}
	dsn := *filename
	if *engine == "mysql" {
		dsn = *mysqlDSN
		if dsn == "" {
			dsn = os.Getenv("REMOTE_MYSQL_DSN")
		}
	}
	if e := events.init(); e != nil {
		log.Fatal("Журнал недоступен")
	}
	go events.maintain()
	go monitor()
	events.record("system", "", "", "start", release)
	h, e := openStore(*engine, dsn)
	if e != nil {
		events.record("error", "", "", "storage", "ошибка инициализации")
		log.Fatal(e)
	}
	defer h.sql.Close()
	h.mediaAPI = api
	for _, s := range h.rooms {
		s.indexFiles()
	}
	go h.expire()
	go h.idleLoop()
	quit := make(chan os.Signal, 1)
	signal.Notify(quit, os.Interrupt, syscall.SIGTERM)
	go func() {
		<-quit
		h.mu.RLock()
		stopped := time.Now()
		for _, s := range h.rooms {
			s.mu.Lock()
			s.trackCalls(stopped, true)
			s.mu.Unlock()
		}
		h.mu.RUnlock()
		os.Exit(0)
	}()
	mux := http.NewServeMux()
	mux.HandleFunc("/", func(w http.ResponseWriter, r *http.Request) {
		if r.URL.Path != "/" {
			http.NotFound(w, r)
			return
		}
		w.Header().Set("Content-Type", "application/json")
		json.NewEncoder(w).Encode(M{"service": "Remote", "release": release, "version": 2})
	})
	mux.HandleFunc("/room", h.room)
	h.webRoutes(mux)
	log.Fatal((&http.Server{Addr: *listen, Handler: mux, ReadHeaderTimeout: 5 * time.Second, IdleTimeout: 30 * time.Second}).ListenAndServe())
}
func wire(m M) []byte { b, _ := json.Marshal(m); return append(b, '\n') }
func (p *peer) send(b []byte) {
	select {
	case p.out <- b:
	default:
		p.Close()
	}
}
func (s *space) broadcast(b []byte) {
	for _, p := range s.online {
		p.send(b)
	}
}
func (s *space) isAdmin(id string) bool { return id == *admin || s.db.Users[id].Admin }
func (s *space) member(id string) M {
	u := s.db.Users[id]
	return M{"id": id, "voiceMs": s.voiceTotal(id, time.Now()), "messages": u.Messages, "colorIndex": u.Color, "created": u.Created, "lastSeen": u.LastSeen, "name": u.Name, "admin": s.isAdmin(id), "creator": id == *admin}
}
func (s *space) presence() {
	now := time.Now()
	s.trackCalls(now, false)
	s.demand()
	// Legacy clients show the first active screen.
	if current := s.online[s.stream]; current == nil || !current.screen {
		s.stream = ""
		for id, p := range s.online {
			if p.screen && (s.stream == "" || id < s.stream) {
				s.stream = id
			}
		}
	}
	list := []M{}
	offline := []string{}
	away := []M{}
	banned := []string{}
	for login, u := range s.db.Users {
		if u.Banned {
			banned = append(banned, login)
			continue
		}
		if s.online[login] == nil {
			offline = append(offline, u.Name)
			m := s.member(login)
			m["away"] = true
			away = append(away, m)
		}
	}
	sort.Slice(offline, func(i, j int) bool { return strings.ToLower(offline[i]) < strings.ToLower(offline[j]) })
	for id, p := range s.online {
		if s.db.Users[id].Banned {
			continue
		}
		m := s.member(id)
		m["voice"] = p.voice
		m["screen"] = p.screen
		m["camera"] = p.camera
		m["mute"] = p.mute
		m["deaf"] = p.deaf
		list = append(list, m)
	}
	sort.Slice(list, func(i, j int) bool {
		return strings.ToLower(list[i]["name"].(string)) < strings.ToLower(list[j]["name"].(string))
	})
	sort.Slice(away, func(i, j int) bool {
		return strings.ToLower(away[i]["name"].(string)) < strings.ToLower(away[j]["name"].(string))
	})
	sort.Strings(banned)
	s.broadcast(wire(M{"op": "people", "stats": s.callSnapshot(now), "video": s.videoConfig(), "mode": s.mode(), "list": list, "offline": offline, "offlineMembers": away, "stream": s.stream, "name": s.db.Name, "closed": s.db.Closed}))
	for id, a := range s.online {
		a.send(wire(M{"op": "limits", "items": s.limitView(id), "now": time.Now().UnixMilli()}))
		if !a.browser && s.isAdmin(id) {
			a.send(wire(M{"op": "bans", "list": banned}))
		}
	}
}
func (s *space) auth(q request, verified *string) string {
	select {
	case slots <- struct{}{}:
		defer func() { <-slots }()
	default:
		return "Сервер занят"
	}
	if !valid.MatchString(q.Login) || len(q.Password) < 8 || len(q.Password) > 72 {
		return "Логин 3–32 (a-z, 0-9, _.-), пароль 8–72 байта"
	}
	s.mu.Lock()
	u, found := s.db.Users[q.Login]
	if u.Banned {
		s.mu.Unlock()
		return "Доступ закрыт"
	}
	if q.Op == "register" {
		if s.deleted || s.db.Closed {
			s.mu.Unlock()
			return "Регистрация закрыта"
		}
		if s.db.Policy.InviteOnly && s.db.Policy.Codes[codeKey(q.Code)] <= time.Now().UnixMilli() {
			s.mu.Unlock()
			return "Приглашение недействительно или истекло"
		}
	}
	s.mu.Unlock()
	if q.Op == "register" {
		q.Name = strings.TrimSpace(q.Name)
		if len([]rune(q.Name)) < 2 || len([]rune(q.Name)) > 32 || strings.ContainsAny(q.Name, "\r\n\t") {
			return "Имя от 2 до 32 символов"
		}
		if found {
			return "Логин занят"
		}
		h, e := bcrypt.GenerateFromPassword([]byte(q.Password), 11)
		if e != nil {
			return "Ошибка регистрации"
		}
		s.mu.Lock()
		defer s.mu.Unlock()
		if s.deleted || s.db.Closed {
			return "Регистрация закрыта"
		}
		if msg := s.register(q, string(h), false); msg != "" {
			return msg
		}
		*verified = string(h)
	} else if q.Op != "login" || !found || bcrypt.CompareHashAndPassword([]byte(u.Hash), []byte(q.Password)) != nil {
		return "Неверный логин или пароль"
	} else {
		*verified = u.Hash
	}
	return ""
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
	s := h.lookup(q.Server, q.ServerID)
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
	if msg := s.auth(q, &verified); msg != "" {
		fail(msg)
		return
	}
	h.joinRoom(c, scan, s, q, verified, false)
}

type roomReader interface {
	Scan() bool
	Bytes() []byte
}

func (h *catalog) joinRoom(c net.Conn, scan roomReader, s *space, q request, verified string, browser bool) {
	fail := func(t string) { c.Write(wire(M{"op": "error", "text": t})) }
	p := &peer{browser: browser, space: s, mediaAPI: h.mediaAPI, Conn: c, out: make(chan []byte, 64), id: q.Login}
	s.mu.Lock()
	if s.deleted || s.db.Users[p.id].Banned || verified != "" && verified != s.db.Users[p.id].Hash {
		s.mu.Unlock()
		fail("Доступ закрыт")
		return
	}
	if old := s.online[p.id]; old != nil {
		if socket, ok := old.Conn.(*webSocket); ok {
			socket.replaced()
		} else {
			old.Close()
		}
		if s.stream == p.id {
			s.stream = ""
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
	token := p.fileToken()
	if token != "" {
		defer fileSessions.Delete(token)
	}
	p.send(wire(M{"op": "welcome", "fileToken": token, "serverId": s.id, "id": p.id, "admin": s.isAdmin(p.id), "creator": p.id == *admin, "storage": s.limits(), "history": s.db.History, "name": s.db.Name}))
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
			if s.stream == p.id {
				s.stream = ""
			}
			s.presence()
		}
		p.stopMedia()
		p.transfer.clear()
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
		if s.deleted || s.online[p.id] != p || s.db.Users[p.id].Banned {
			s.mu.Unlock()
			return
		}
		p.handle(b)
		s.mu.Unlock()
	}
}
func (p *peer) handle(b []byte) {
	s := p.space
	if s.db.Users[p.id].Banned {
		return
	}

	if b[0] == 'U' || b[0] == 'D' {
		p.chunk(b)
		return
	}
	if b[0] != '{' {
		return
	}
	var q request
	if len(b) > 270000 || json.Unmarshal(b, &q) != nil {
		return
	}
	if p.browser {
		switch q.Op {
		case "nickname", "color", "avatar", "userBanner", "getBanner", "password", "ping", "voice", "mute", "deaf", "rtc", "camera", "chat", "typing", "putFile", "getFile", "cancelFile":
		case "watch":
			for _, k := range q.Live {
				if !strings.HasPrefix(k, "C") {
					return
				}
			}
			q.Stills = nil
		default:
			return
		}
	}
	auditAction(q, s.id, p.id)
	if p.moderate(q) {
		return
	}
	switch q.Op {
	case "putFile", "getFile":
		p.startFile(q)
		return
	case "cancelFile":
		p.transfer.clear()
		return
	case "password":
		p.password(q)
		return
	case "color":
		p.setColor(q.Color)
		return
	case "nickname":
		p.nickname(q.Name)
		return
	case "getBanner":
		if u, ok := s.db.Users[q.Target]; ok && !u.Banned && valid.MatchString(q.Target) {
			p.send(s.imageEvent(q.Target, "userBanner"))
		}
		return
	case "avatar", "userBanner":
		p.image(q.Op, q.Text)
		return
	case "typing":
		if p.restricted("text") {
			return
		}
		// Only relay the authenticated identity and flag, never any draft or client-supplied name.
		event := wire(M{"op": "typing", "id": p.id, "value": q.Value})
		for _, other := range s.online {
			if other != p {
				other.send(event)
			}
		}
		return
	case "rtc":
		p.signalMedia(q)
		return
	case "stillDone":
		for _, id := range q.Stills {
			delete(p.once, id)
		}
		s.demand()
		return
	case "watch":
		p.watch(q)
		p.send(wire(M{"op": "watching"}))
		return
	case "deaf":
		p.deaf = q.Value
	case "ping":
		p.send(wire(M{"op": "pong"}))
		return
	case "voice":
		p.deaf = q.Deaf
		p.activeAt = time.Now()
		p.voice = q.Value && !p.restricted("voice")
		if !p.voice {
			p.camera = false
			p.screen = false
		}
		if !p.voice && s.stream == p.id {
			s.stream = ""
		}
	case "mute":
		p.mute = q.Value
	case "share":

		p.activeAt = time.Now()
		p.screen = q.Value && p.voice && !p.restricted("screen")
	case "camera":

		p.activeAt = time.Now()
		p.camera = q.Value && p.voice && !p.restricted("camera")
	case "chat":
		t := strings.TrimSpace(q.Text)
		if p.restricted("text") || (len(t) == 0 && len(q.Files) == 0) || len([]rune(t)) > 2000 {
			if len(q.Files) > 0 {
				p.send(wire(M{"op": "batch", "ok": false}))
			}
			return
		}
		m := M{"op": "chat", "name": s.db.Users[p.id].Name, "id": p.id, "text": t, "time": time.Now().UnixMilli()}
		// Keep only the reference so removed messages disappear from quotes too.
		if q.Reply != "" {
			for _, original := range s.db.History {
				if original["mid"] == q.Reply {
					m["reply"] = q.Reply
					break
				}
			}
		}
		p.activeAt = time.Now()
		if len(q.Files) > 0 {
			p.send(wire(M{"op": "batch", "ok": p.publishFiles(m, q.Files)}))
		} else {
			p.post(m)
		}
		return
	default:
		if !s.isAdmin(p.id) {
			return
		}
		switch q.Op {
		case "kick", "ban", "unban":
			u, ok := s.db.Users[q.Target]
			if !ok || q.Target == *admin || q.Target == p.id || (u.Admin && p.id != *admin) {
				return
			}
			if q.Op != "kick" {
				previous := u
				u.Banned = q.Op == "ban"
				if u.Banned {
					u.Admin = false
				}
				s.db.Users[q.Target] = u
				if s.save() != nil {
					s.db.Users[q.Target] = previous
					events.record("error", s.id, p.id, "moderation", "ошибка записи")
					return
				}
			}
			if t := s.online[q.Target]; t != nil && q.Op != "unban" {
				delete(s.online, q.Target)
				t.voice = false
				t.screen = false
				t.camera = false
				t.transfer.clear()
				s.visit(q.Target)
				t.Close()
			}
		default:
			return
		}

	}
	s.presence()
}
