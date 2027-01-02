package main

import (
	"bufio"
	"encoding/hex"
	"encoding/json"
	"fmt"
	"net"
	"net/http"
	"net/http/httptest"
	"remote/internal/rtc"
	"strings"
	"sync"
	"testing"
	"time"
)

func signedVoice(t *testing.T, s *space, id string) []byte {
	s.mu.Lock()
	sid := s.online[id].sid
	s.mu.Unlock()
	tag, _ := hex.DecodeString(sid)
	g, e := rtc.NewGroup(s.id, id, make([]byte, 32), tag)
	if e != nil {
		t.Fatal(e)
	}
	return g.Announcement()
}
func TestRoom(t *testing.T) {
	h := unifiedFixture(t)
	s := h.resolve("")
	var handlers sync.WaitGroup
	server := httptest.NewServer(http.HandlerFunc(func(w http.ResponseWriter, r *http.Request) {
		handlers.Add(1)
		defer handlers.Done()
		h.room(w, r)
	}))
	defer handlers.Wait()
	defer server.Close()
	type client struct {
		net.Conn
		r *bufio.Reader
	}
	connect := func(id, name string) client {
		c, e := net.Dial("tcp", strings.TrimPrefix(server.URL, "http://"))
		if e != nil {
			t.Fatal(e)
		}
		c.SetDeadline(time.Now().Add(10 * time.Second))
		r := bufio.NewReader(c)
		fmt.Fprint(c, "GET /room HTTP/1.1\r\nHost: localhost\r\nX-Remote-Version: "+release+"\r\nUpgrade: remote-v1\r\nConnection: Upgrade\r\n\r\n")
		if _, e = http.ReadResponse(r, nil); e != nil {
			t.Fatal(e)
		}
		if name != "" {
			c.Write(wire(M{"op": "register", "login": id, "name": name, "password": "test-only-password"}))
		} else {
			c.Write(wire(M{"op": "login", "login": id, "password": "previous"}))
		}
		return client{c, r}
	}
	expect := func(c client, op string) M {
		for i := 0; i < 64; i++ {
			b, e := c.r.ReadBytes('\n')
			if e != nil {
				t.Fatalf("%s: %v", op, e)
			}
			if string(b) == op+"\n" {
				return nil
			}
			var m M
			json.Unmarshal(b, &m)
			if m["op"] == op {
				return m
			}
		}
		t.Fatalf("missing %s", op)
		return nil
	}
	a := connect(*admin, "")
	defer a.Close()
	if welcome := expect(a, "welcome"); welcome["creator"] != true || welcome["tokens"] == nil || welcome["fileToken"] != nil {
		t.Fatal("role")
	}
	a.Write(wire(M{"op": "view", "serverId": s.id}))
	expect(a, "snapshot")
	b := connect("user", "")
	defer b.Close()
	expect(b, "welcome")
	b.Write(wire(M{"op": "view", "serverId": s.id}))
	members := expect(b, "people")
	if len(members["list"].([]any)) != 1 || len(members["offlineMembers"].([]any)) != 1 {
		t.Fatal("online membership")
	}
	dup := connect("guest2", "user")
	defer dup.Close()
	expect(dup, "error")
	b.Write(wire(M{"op": "rename", "serverId": s.id, "name": "Invalid"}))
	b.Write(wire(M{"serverId": s.id, "op": "voice", "value": true, "public": signedVoice(t, s, "user"), "session": "guest"}))
	voiceState := expect(b, "people")
	if len(voiceState["list"].([]any)) != 1 || len(voiceState["offlineMembers"].([]any)) != 1 || voiceState["list"].([]any)[0].(map[string]any)["voice"] != true {
		t.Fatal("voice membership")
	}
	if voiceState["name"] != "Room" {
		t.Fatal("role bypass")
	}
	a.Write(wire(M{"serverId": s.id, "op": "voice", "value": true, "public": signedVoice(t, s, *admin), "session": "owner"}))
	a.Write(wire(M{"op": "share", "serverId": s.id, "value": true}))
	expect(b, "people")
	expect(b, "people")
	b.Write(wire(M{"serverId": s.id, "op": "watch", "live": []string{"V" + *admin}}))
	expect(b, "watching")
	if expect(a, "demand")["screen"] != true {
		t.Fatal("missing screen subscription")
	}
	b.Write(wire(M{"op": "chat", "serverId": s.id, "text": "Hello"}))
	original := expect(a, "chat")
	if original["text"] != "Hello" {
		t.Fatal("chat")
	}
	a.Write(wire(M{"serverId": s.id, "op": "chat", "text": "Reply", "reply": original["mid"]}))
	if result := expect(a, "chat"); result["reply"] == nil || result["reply"] != original["mid"] {
		t.Fatal("missing reply")
	}
	a.Write(wire(M{"serverId": s.id, "op": "chat", "text": "Gone", "reply": "unknown"}))
	if expect(a, "chat")["reply"] != nil {
		t.Fatal("invalid reply")
	}
	a.Write(wire(M{"op": "ban", "serverId": s.id, "target": "user"}))
	expect(b, "revoked")
	b.Write(wire(M{"op": "ping"}))
	expect(b, "pong")
	for i := 0; i < 8; i++ {
		state := expect(a, "people")
		if len(state["list"].([]any)) == 1 && state["list"].([]any)[0].(M)["id"] == *admin {
			_, hasOffline := state["offline"]
			_, hasStream := state["stream"]
			if hasOffline || hasStream || len(state["offlineMembers"].([]any)) != 1 {
				t.Fatal("banned member visible")
			}
			return
		}
	}
	t.Fatal("missing disconnect update")
}

func TestVersionGate(t *testing.T) {
	base := release[:strings.LastIndexByte(release, '.')]
	if !compatible(base+".99") || !compatible(release) {
		t.Fatal("patch mismatch")
	}
	for _, bad := range []string{"", "2.10.0", "2.10.1", "2.10.2", "2.11.0", "2.12.0", "999999.0.0", strings.Split(release, ".")[0] + ".999999.0", base, base + ".01", release + "-dev"} {
		r := httptest.NewRequest("GET", "/room", nil)
		r.Header.Set("Upgrade", "remote-v1")
		r.Header.Set("X-Remote-Version", bad)
		w := httptest.NewRecorder()
		(&catalog{}).room(w, r)
		if w.Code != 409 || w.Header().Get("X-Remote-Version") != release {
			t.Fatalf("accepted %q", bad)
		}
	}
}
