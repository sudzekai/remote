package main

import (
	"bufio"
	"bytes"
	"encoding/base64"
	"encoding/json"
	"golang.org/x/crypto/bcrypt"
	"image"
	"image/jpeg"
	"net"
	"net/http"
	"net/http/httptest"
	"os"
	"path/filepath"
	"strings"
	"sync"
	"testing"
	"time"
)

func fixture(t *testing.T) {
	t.Helper()
	t.Chdir(t.TempDir())
	h, _ := bcrypt.GenerateFromPassword([]byte("previous"), 4)
	old := state{Name: "Room", Users: map[string]account{*admin: {Name: "Owner", Hash: string(h)}, "user": {Name: "User", Hash: string(h), Admin: true}}, History: []M{{"id": "user", "text": "old"}}}
	b, _ := json.Marshal(old)
	if e := os.WriteFile("state.json", b, 0600); e != nil {
		t.Fatal(e)
	}
}
func testSpace(t *testing.T) *space {
	fixture(t)
	h, e := openStore("sqlite", "test.db")
	if e != nil {
		t.Fatal(e)
	}
	t.Cleanup(func() { h.sql.Close() })
	return h.resolve("")
}
func testCatalog(s *space) *catalog {
	return &catalog{sql: s.sql, owner: *admin, rooms: map[string]*space{key(s.db.Name): s}}
}
func TestMigration(t *testing.T) {
	for _, engine := range []string{"sqlite", "mysql"} {
		t.Run(engine, func(t *testing.T) {
			dsn := "test.db"
			if engine == "mysql" {
				dsn = os.Getenv("REMOTE_TEST_MYSQL")
				if dsn == "" {
					t.Skip("requires clean disposable MySQL test database")
				}
			}
			fixture(t)
			open := func() *catalog {
				h, e := openStore(engine, dsn)
				if e != nil {
					t.Fatal(e)
				}
				return h
			}
			h := open()
			s := h.resolve(" ROOM ")
			if s == nil || s.db.History[0]["text"] != "old" || !s.db.Users["user"].Admin {
				t.Fatal("migration")
			}
			id, _ := h.manage(request{Op: "create", Name: "Другой", Password: "new-password", Value: true})
			second := h.resolve("другой")
			if id == "" || second == nil || !second.db.Closed || len(second.db.Users) != 1 || len(second.db.History) != 0 {
				t.Fatal("create")
			}
			if _, msg := h.manage(request{Op: "configure", Server: id, Name: "rOoM"}); msg != "Это имя уже занято" {
				t.Fatal("duplicate")
			}
			h.manage(request{Op: "configure", Server: id, Name: "Новое имя"})
			if h.lookup("Другой", id) != second || h.lookup("Новое имя", "missing") != nil {
				t.Fatal("stable identity")
			}
			h.manage(request{Op: "configure", Server: id, Name: "Другой"})
			second.db.Closed = false
			var verified string
			if msg := second.auth(request{Op: "register", Login: "user", Name: "User", Password: "separate-password"}, &verified); msg != "" {
				t.Fatal(msg)
			}
			if second.db.Users["user"].Admin || second.db.Users["user"].Hash == s.db.Users["user"].Hash {
				t.Fatal("isolation")
			}
			p := &peer{space: s, id: "user", out: make(chan []byte, 20), voice: true}
			s.online[p.id] = p
			other := &peer{space: second, id: "user", out: make(chan []byte, 20), voice: true}
			second.online[p.id] = other
			pair, issued := second.issue(other.id, "", false)
			if !issued {
				t.Fatal("second session")
			}
			other.sid = tokenID(pair.Access)
			for _, op := range []string{"closed", "clear", "rename", "setAdmin", "remove"} {
				p.handle(wire(M{"op": op, "value": true, "name": "bad"}))
			}
			if s.db.Closed || len(s.db.History) != 1 || s.db.Name != "Room" {
				t.Fatal("moderator management")
			}
			p.handle([]byte("Aaaaa"))
			p.handle(wire(M{"op": "chat", "text": "isolated"}))
			if len(other.out) > 0 || len(second.db.History) > 0 {
				t.Fatal("cross-room traffic")
			}
			secondID := "123456789012345678901234567890ab"
			os.MkdirAll("files", 0700)
			os.WriteFile(filepath.Join("files", secondID), []byte("private"), 0600)
			second.db.History = []M{{"file": secondID}}
			response := httptest.NewRecorder()
			other.serveFile(response, httptest.NewRequest("GET", "/", nil), secondID)
			if response.Code != http.StatusNotFound {
				t.Fatal("cross-room download")
			}
			var jpg bytes.Buffer
			if jpeg.Encode(&jpg, image.NewRGBA(image.Rect(0, 0, 50, 24)), nil) != nil {
				t.Fatal("encode")
			}
			data := base64.StdEncoding.EncodeToString(jpg.Bytes())
			if s.db.Users["user"].Created != 0 || s.db.Users["user"].Color < 1 || s.db.Users["user"].Color > 10 || second.db.Users["user"].Created == 0 {
				t.Fatal("profile migration")
			}
			old := second.db.Users["user"].Color
			other.handle(wire(M{"op": "color", "color": 11}))
			if second.db.Users["user"].Color != old {
				t.Fatal("invalid color")
			}
			other.handle(wire(M{"op": "color", "color": 4, "target": *admin}))
			second.visit("user")
			if second.db.Users["user"].Color != 4 || second.db.Users["user"].LastSeen == 0 {
				t.Fatal("save profile")
			}
			p.handle(wire(M{"op": "appearance", "target": "icon", "text": data}))
			if s.brand.Icon != "" {
				t.Fatal("moderator changed brand")
			}
			h.manage(request{Op: "appearance", Server: id, Target: "banner", Text: "bad"})
			if second.brand.Banner != "" {
				t.Fatal("invalid image accepted")
			}
			for _, target := range []string{"icon", "banner"} {
				h.manage(request{Op: "appearance", Server: id, Target: target, Text: data})
			}
			h.manage(request{Op: "configure", Server: id, Name: "Renamed", Mode: "invite"})
			issuer := actor(second, *admin)
			code := invitation(t, issuer)
			command(issuer, request{Op: "limit", Target: "user", Feature: "text", Seconds: -1})
			h.sql.Close()
			h = open()
			defer h.sql.Close()
			if h.resolve("Другой") != nil || h.resolve("renamed").id != id || len(h.resolve("").db.History) != 2 {
				t.Fatal("persistence")
			}
			second = h.resolve("renamed")
			if second.mode() != "invite" || second.db.Policy.Codes[codeKey(code)] == 0 || second.db.Users["user"].Limits["text"] != -1 || h.resolve("").db.Users["user"].Limits["text"] != 0 {
				t.Fatal("moderation persistence")
			}
			if msg := second.auth(request{Op: "register", Login: "new-user", Name: "New Guest", Code: code, Password: "new-password"}, &verified); msg != "" {
				t.Fatal(msg)
			}
			if second.brand.Banner != data || second.brand.Icon != data || h.resolve("").brand.Icon != "" || second.db.Users["user"].Color != 4 || second.db.Users["user"].LastSeen == 0 {
				t.Fatal("profile persistence")
			}
			h.manage(request{Op: "appearance", Server: id, Target: "icon"})
			if second.brand.Icon != "" || second.brand.Banner != data {
				t.Fatal("remove icon")
			}
			h.manage(request{Op: "remove", Server: id, Name: "Renamed"})
			if h.resolve("renamed") != nil || h.resolve("") == nil {
				t.Fatal("delete")
			}
			if _, e := os.Stat("state.json"); e != nil {
				t.Fatal(e)
			}
		})
	}
}

func TestIndependentAdmin(t *testing.T) {
	fixture(t)
	h, e := openStore("sqlite", "test.db")
	if e != nil {
		t.Fatal(e)
	}
	defer h.sql.Close()
	var running sync.WaitGroup
	api := httptest.NewServer(http.HandlerFunc(func(w http.ResponseWriter, req *http.Request) {
		running.Add(1)
		defer running.Done()
		h.room(w, req)
	}))
	defer running.Wait()
	defer api.Close()
	connect := func(op, user, expect string) net.Conn {
		c, e := net.DialTimeout("tcp", api.Listener.Addr().String(), time.Second)
		if e != nil {
			t.Fatal(e)
		}
		c.SetDeadline(time.Now().Add(4 * time.Second))
		c.Write([]byte("GET /room HTTP/1.1\r\nHost: localhost\r\nX-Remote-Version: " + release + "\r\nUpgrade: remote-v1\r\nConnection: Upgrade\r\n\r\n"))
		scan := bufio.NewScanner(c)
		if !scan.Scan() || !strings.Contains(scan.Text(), " 101 ") {
			t.Fatal("upgrade")
		}
		for scan.Scan() && scan.Text() != "" {
		}
		c.Write(wire(M{"op": op, "login": user, "password": "previous"}))
		var result M
		if !scan.Scan() || json.Unmarshal(scan.Bytes(), &result) != nil || result["op"] != expect {
			t.Fatalf("expected %s", expect)
		}
		return c
	}
	connect("adminLogin", "user", "error").Close()
	client := connect("login", *admin, "welcome")
	defer client.Close()
	panel := connect("adminLogin", *admin, "catalog")
	defer panel.Close()
	panel.Write(wire(M{"op": "list", "server": "legacy"}))
	var res struct{ Rooms []struct{ Online int } }
	if json.NewDecoder(panel).Decode(&res) != nil || len(res.Rooms) != 1 || res.Rooms[0].Online != 1 {
		t.Fatal("client displaced")
	}
	for _, op := range []string{"metrics", "logs"} {
		panel.Write(wire(M{"op": op}))
		var m M
		if json.NewDecoder(panel).Decode(&m) != nil || m["op"] != "diagnostics" {
			t.Fatal("admin diagnostics", op)
		}
	}
	saveIncident(incident{Failure: "test"})
	panel.Write(wire(M{"op": "reports"}))
	var answer struct{ Reports []struct{ ID string } }
	if json.NewDecoder(panel).Decode(&answer) != nil || len(answer.Reports) != 1 {
		t.Fatal("missing reports")
	}
	id := answer.Reports[0].ID
	client.Write(wire(M{"op": "reports"}))
	client.Write(wire(M{"op": "deleteReport", "target": id}))
	client.Write(wire(M{"op": "logs"}))
	client.Write(wire(M{"op": "ping"}))
	scan := bufio.NewScanner(client)
	pong := false
	for scan.Scan() {
		var m M
		json.Unmarshal(scan.Bytes(), &m)
		if m["op"] == "diagnostics" {
			t.Fatal("diagnostics bypass")
		}
		if m["op"] == "pong" {
			pong = true
			break
		}
	}
	if !pong {
		t.Fatal("missing pong")
	}
	if len(reports("", true)) != 1 {
		t.Fatal("client removed report")
	}
	panel.Write(wire(M{"op": "deleteReport", "target": id}))
	if json.NewDecoder(panel).Decode(&answer) != nil || len(answer.Reports) != 0 {
		t.Fatal("delete report")
	}
}
