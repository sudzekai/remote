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
	s := testSpace(t)
	h := testCatalog(s)
	s.db = state{Name: "Room", Users: map[string]account{}}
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
		c.Write(wire(M{"op": "register", "login": id, "name": name, "password": "test-only-password"}))
		return client{c, r}
	}
	expect := func(c client, op string) M {
		for i := 0; i < 20; i++ {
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
	a := connect(*admin, "Owner")
	defer a.Close()
	if welcome := expect(a, "welcome"); welcome["admin"] != true || welcome["tokens"] == nil || welcome["fileToken"] != nil {
		t.Fatal("role")
	}
	b := connect("guest", "Guest")
	defer b.Close()
	expect(b, "welcome")
	members := expect(b, "people")
	if len(members["list"].([]any)) != 2 || len(members["offlineMembers"].([]any)) != 0 {
		t.Fatal("online membership")
	}
	dup := connect("guest2", "guest")
	defer dup.Close()
	expect(dup, "error")
	fmt.Fprintln(b, `{"op":"rename","name":"Invalid"}`)
	b.Write(wire(M{"op": "voice", "value": true, "public": signedVoice(t, s, "guest"), "session": "guest"}))
	voiceState := expect(b, "people")
	if len(voiceState["list"].([]any)) != 2 || len(voiceState["offlineMembers"].([]any)) != 0 || voiceState["list"].([]any)[0].(map[string]any)["voice"] != true {
		t.Fatal("voice membership")
	}
	if voiceState["name"] != "Room" {
		t.Fatal("role bypass")
	}
	a.Write(wire(M{"op": "voice", "value": true, "public": signedVoice(t, s, *admin), "session": "owner"}))
	fmt.Fprintln(a, `{"op":"share","value":true}`)
	expect(b, "people")
	expect(b, "people")
	b.Write(wire(M{"op": "watch", "live": []string{"V" + *admin}}))
	expect(b, "watching")
	fmt.Fprint(a, "VKHAAAAAWdCwB7aAoC/5cBEAAADAAQAAAMAyDxYuoAAAAABaM4PyAAAAAFlqg==\nSAAAA\nAAAAA\n")
	fmt.Fprintln(b, `{"op":"chat","text":"Hello"}`)
	original := expect(a, "chat")
	if original["text"] != "Hello" {
		t.Fatal("chat")
	}
	a.Write(wire(M{"op": "chat", "text": "Reply", "reply": original["mid"]}))
	if result := expect(a, "chat"); result["reply"] == nil || result["reply"] != original["mid"] {
		t.Fatal("missing reply")
	}
	a.Write(wire(M{"op": "chat", "text": "Gone", "reply": "unknown"}))
	if expect(a, "chat")["reply"] != nil {
		t.Fatal("invalid reply")
	}
	fmt.Fprintln(a, `{"op":"ban","target":"guest"}`)
	for {
		if _, err := b.r.ReadByte(); err != nil {
			if n, ok := err.(net.Error); ok && n.Timeout() {
				t.Fatal("ban expired")
			}
			break
		}
	}
	for i := 0; i < 8; i++ {
		state := expect(a, "people")
		if len(state["list"].([]any)) == 1 {
			_, hasOffline := state["offline"]
			_, hasStream := state["stream"]
			if hasOffline || hasStream || len(state["offlineMembers"].([]any)) != 0 {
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
