package main

import (
	"bytes"
	"encoding/json"
	"net"
	"os"
	"testing"
	"time"
)

func testDevice(t *testing.T, h *catalog, id string) *peer {
	t.Helper()
	pair, ok := h.root.issue(id, "", false)
	if !ok {
		t.Fatal("session")
	}
	p := &peer{id: id, space: h.root, sid: tokenID(pair.Access), out: make(chan []byte, 512), children: map[string]*peer{}}
	p.until.Store(h.root.db.Users[id].Grants[p.sid].Until)
	h.root.attach(p)
	h.subscribeRooms(p)
	return p
}
func TestIndependentRoomWait(t *testing.T) {
	h := unifiedFixture(t)
	s := h.resolve("")
	p := testDevice(t, h, "user")
	other := testDevice(t, h, "admin")
	s.mu.Lock()
	finished := make(chan bool, 1)
	locked := true
	defer func() {
		if locked {
			s.mu.Unlock()
			<-finished
		}
	}()
	q := request{Op: "view", ServerID: s.id}
	go func() { finished <- h.route(p, q, wireRequest(q)) }()
	deadline := time.Now().Add(2 * time.Second)
	for {
		if h.root.mu.TryLock() {
			waiting := p.viewing == s.id
			h.root.mu.Unlock()
			if waiting {
				break
			}
		}
		if time.Now().After(deadline) {
			t.Fatal("view blocked account directory")
		}
		time.Sleep(time.Millisecond)
	}
	ping := request{Op: "ping"}
	if !h.route(other, ping, wireRequest(ping)) || len(other.out) != 1 || !bytes.Contains(<-other.out, []byte("pong")) {
		t.Fatal("unrelated device stalled")
	}
	p.until.Store(0)
	s.mu.Unlock()
	locked = false
	<-finished
	if len(p.out) != 0 || p.children[s.id].visibleRoom {
		t.Fatal("sent snapshot after revocation")
	}
}
func TestRoomWrites(t *testing.T) {
	h := unifiedFixture(t)
	s := h.resolve("")
	owner := testDevice(t, h, "admin")
	user := testDevice(t, h, "user")
	for i := 0; i < 499; i++ {
		s.db.History = append(s.db.History, M{"mid": newID(), "text": "hello", "id": "user"})
	}
	if err := s.save(); err != nil {
		t.Fatal(err)
	}
	changes := func() int {
		var n int
		if err := h.sql.QueryRow("SELECT total_changes()").Scan(&n); err != nil {
			t.Fatal(err)
		}
		return n
	}
	style := request{Op: "style", ServerID: s.id, Name: s.db.Name, Color: 5}
	start := changes()
	h.route(owner, style, wireRequest(style))
	diff := changes() - start
	t.Log("SQLite rows changed for 500 messages:", diff)
	if diff != 3 || s.db.Policy.Color != 5 {
		t.Fatal("unexpected settings write", diff)
	}
	role := request{Op: "role", Target: "user", ServerID: s.id, Value: false}
	h.route(owner, role, wireRequest(role))
	style.Color = 8
	h.route(user, style, wireRequest(style))
	if s.db.Policy.Color != 5 {
		t.Fatal("revoked role")
	}
	nickname := request{Op: "nickname", Name: "New name"}
	start = changes()
	h.route(user, nickname, wireRequest(nickname))
	if changes()-start != 1 {
		t.Fatal("profile rewrite")
	}
	again, err := openStore("sqlite", "rooms.db")
	if err != nil {
		t.Fatal(err)
	}
	defer again.sql.Close()
	persisted := again.resolve("")
	if persisted.db.Users["user"].Admin || persisted.db.Policy.Color != 5 || len(persisted.db.History) != 500 || again.root.db.Users["user"].Name != "New name" {
		t.Fatal("inconsistent persisted state")
	}
	if _, err = h.sql.Exec("CREATE TRIGGER reject_settings BEFORE INSERT ON remote_registration BEGIN SELECT RAISE(FAIL,'test'); END"); err != nil {
		t.Fatal(err)
	}
	style.Name = "Failed"
	h.route(owner, style, wireRequest(style))
	var name string
	if h.sql.QueryRow("SELECT display_name FROM remote_servers WHERE id=?", s.id).Scan(&name) != nil || name != "Room" || s.db.Name != name || h.resolve("Failed") != nil {
		t.Fatal("settings rollback")
	}
}
func TestAvatarRevision(t *testing.T) {
	s := unifiedFixture(t).resolve("")
	a, b := s.cachedAvatar("user"), s.cachedAvatar("user")
	var event M
	if len(a) == 0 || &a[0] != &b[0] || json.Unmarshal(a, &event) != nil || event["serverId"] != s.id {
		t.Fatal("avatar cache")
	}
	path := "accounts/avatars/user.jpg"
	if err := os.WriteFile(path+".tmp", []byte("changed"), 0600); err != nil {
		t.Fatal(err)
	}
	if err := os.Rename(path+".tmp", path); err != nil {
		t.Fatal(err)
	}
	if bytes.Equal(a, s.cachedAvatar("user")) {
		t.Fatal("stale avatar")
	}
	if err := os.Remove(path); err != nil || s.cachedAvatar("user") != nil {
		t.Fatal("deleted avatar")
	}
}
func TestDrainConnections(t *testing.T) {
	var set connectionSet
	client, server := net.Pipe()
	defer client.Close()
	if !set.add(server) {
		t.Fatal("rejected")
	}
	go func() { defer set.done(server); server.Read(make([]byte, 1)) }()
	done := make(chan struct{})
	go func() { set.stop(); close(done) }()
	select {
	case <-done:
	case <-time.After(time.Second):
		t.Fatal("connection not drained")
	}
	if set.add(client) {
		t.Fatal("accepted after stop")
	}
}
