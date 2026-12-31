package main

import (
	"encoding/json"
	"net/http/httptest"
	"os"
	"strings"
	"testing"
	"time"
)

func actor(s *space, id string) *peer {
	p := &peer{space: s, id: id, out: make(chan []byte, 512)}
	s.online[id] = p
	return p
}
func command(p *peer, q request) {
	p.mu.Lock()
	defer p.mu.Unlock()
	b, _ := json.Marshal(q)
	p.handle(b)
}
func invitation(t *testing.T, p *peer) string {
	t.Helper()
	command(p, request{Op: "invite", Seconds: 600})
	for len(p.out) > 0 {
		var msg M
		json.Unmarshal(<-p.out, &msg)
		if msg["op"] == "invite" {
			return msg["code"].(string)
		}
	}
	t.Fatal("no code")
	return ""
}
func TestRegistration(t *testing.T) {
	s := testSpace(t)
	h := testCatalog(s)
	mod := actor(s, "user")
	h.manage(request{Op: "configure", Name: "Room", Server: s.id, Mode: "invite"})
	code := invitation(t, mod)
	if _, found := s.db.Policy.Codes[code]; found {
		t.Fatal("raw code stored")
	}
	q := request{Op: "register", Login: "guest", Name: "Guest", Password: "new-password", Code: code}
	var verified string
	expired := invitation(t, mod)
	s.db.Policy.Codes[codeKey(expired)] = time.Now().UnixMilli() - 1
	q.Code = expired
	if s.auth(q, &verified) == "" {
		t.Fatal("expired")
	}
	q.Code = code
	q.Name = "Owner"
	if s.auth(q, &verified) == "" {
		t.Fatal("duplicate profile")
	}
	q.Name = "Guest"
	if msg := s.auth(q, &verified); msg != "" {
		t.Fatal(msg)
	}
	q.Login = "second"
	q.Name = "Second"
	if s.auth(q, &verified) == "" {
		t.Fatal("replayed code")
	}
	guest := actor(s, "guest")
	command(guest, request{Op: "invite", Seconds: 60})
	if len(s.db.Policy.Codes) != 1 {
		t.Fatal("unauthorized invite")
	}
	h.manage(request{Op: "configure", Name: "Room", Server: s.id, Mode: "closed"})
	if s.auth(q, &verified) == "" {
		t.Fatal("closed")
	}
	q.Op = "createAccount"
	command(guest, q)
	if _, ok := s.db.Users["second"]; ok {
		t.Fatal("created without permission")
	}
	command(mod, q)
	if s.db.Users["second"].Hash == "" || s.db.Users["second"].Admin {
		t.Fatal("staff creation")
	}
	h.manage(request{Op: "configure", Name: "Room", Server: s.id, Mode: "open"})
	q.Login = "third"
	q.Name = "Third"
	command(mod, q)
	if _, ok := s.db.Users["third"]; ok {
		t.Fatal("wrong mode")
	}
	q.Op = "register"
	if msg := s.auth(q, &verified); msg != "" {
		t.Fatal(msg)
	}
}
func TestRestrictionsAndRemoval(t *testing.T) {
	s := testSpace(t)
	mod := actor(s, "user")
	owner := actor(s, *admin)
	guest := actor(s, "guest")
	s.db.Users["guest"] = newAccount("Guest", s.db.Users["user"].Hash)
	if err := s.save(); err != nil {
		t.Fatal(err)
	}
	guest.voice = true
	guest.camera = true
	guest.screen = true
	limit := func(feature string, n int64) {
		command(mod, request{Op: "limit", Target: "guest", Feature: feature, Seconds: n})
	}
	command(guest, request{Op: "limit", Target: "user", Feature: "voice", Seconds: -1})
	if mod.restricted("voice") {
		t.Fatal("unauthorized")
	}
	for _, key := range []string{"screen", "camera", "text", "voice"} {
		limit(key, -1)
		if !guest.restricted(key) {
			t.Fatal(key)
		}
		if key == "screen" && (!guest.camera || guest.screen) {
			t.Fatal("screen scope")
		}
		if key == "camera" && (!guest.voice || guest.camera) {
			t.Fatal("camera scope")
		}
	}
	command(guest, request{Op: "voice", Value: true, Public: make([]byte, 64), Call: make([]byte, 32), Session: "guest"})
	command(guest, request{Op: "camera", Value: true})
	command(guest, request{Op: "share", Value: true})
	command(guest, request{Op: "chat", Text: "blocked"})
	upload := httptest.NewRequest("PUT", "/", strings.NewReader("ab"))
	upload.Header.Set("X-File-Name", "x")
	response := httptest.NewRecorder()
	pair, issued := s.issue(guest.id, "", false)
	if !issued {
		t.Fatal("guest session")
	}
	guest.sid = tokenID(pair.Access)
	guest.serveFile(response, upload, newID())
	if guest.voice || guest.screen || guest.camera || response.Code != 403 || len(guest.drafts) != 0 || len(s.db.History) != 1 {
		t.Fatal("restriction bypass")
	}
	limit("text", 0)
	limit("voice", 60)
	if !guest.restricted("voice") {
		t.Fatal("temporary")
	}
	s.db.Users["guest"].Limits["voice"] = time.Now().UnixMilli() - 1
	command(guest, request{Op: "voice", Value: true, Public: make([]byte, 64), Call: make([]byte, 32), Session: "guest"})
	if !guest.voice || guest.restricted("text") {
		t.Fatal("expired")
	}
	command(guest, request{Op: "chat", Text: "own"})
	old := s.db.History[0]["mid"].(string)
	own := s.db.History[1]["mid"].(string)
	command(guest, request{Op: "deleteMessage", Target: old})
	if len(s.db.History) != 2 {
		t.Fatal("deleted other")
	}
	command(guest, request{Op: "deleteMessage", Target: own})
	if len(s.db.History) != 1 {
		t.Fatal("delete own")
	}
	id := strings.Repeat("a", 32)
	os.MkdirAll("files", 0700)
	os.WriteFile("files/"+id, []byte("x"), 0600)
	guest.post(M{"op": "chat", "file": id, "id": "guest"})
	command(mod, request{Op: "deleteMessage", Target: s.db.History[1]["mid"].(string)})
	if _, e := os.Stat("files/" + id); !os.IsNotExist(e) {
		t.Fatal("attachment retained")
	}
	command(mod, request{Op: "deleteAccount", Target: *admin})
	command(owner, request{Op: "deleteAccount", Target: "user"})
	command(guest, request{Op: "deleteSelf", Password: "incorrect"})
	if len(s.db.Users) != 3 {
		t.Fatal("protected account")
	}
	command(guest, request{Op: "deleteSelf", Password: "previous"})
	if _, ok := s.db.Users["guest"]; ok {
		t.Fatal("delete self")
	}
	s.db.Users["another"] = newAccount("Another", "test")
	s.save()
	command(mod, request{Op: "deleteAccount", Target: "another"})
	if len(s.db.Users) != 2 {
		t.Fatal("staff delete")
	}
}
