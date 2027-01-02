package main

import (
	"encoding/json"
	"fmt"
	"golang.org/x/crypto/bcrypt"
	"os"
	"strings"
	"testing"
	"time"
)

func unifiedFixture(t *testing.T) *catalog {
	t.Helper()
	fixture(t)
	old := *admin
	t.Cleanup(func() { *admin = old })
	h, e := openStore("sqlite", "rooms.db")
	if e != nil {
		t.Fatal(e)
	}
	defer h.sql.Close()
	second, _ := h.manage(request{Op: "create", Name: "Other", Password: "different-password"})
	a, b := h.resolve(""), h.resolve("Other")
	u := a.db.Users["user"]
	u.Created = 400
	u.Messages = 19
	u.VoiceMS = 72
	a.db.Users["user"] = u
	v := b.db.Users[old]
	v.Created = 0
	b.db.Users[old] = v
	v.Created = 123
	v.Name = "Secondary"
	v.Messages = 7
	v.VoiceMS = 38
	v.Banned = true
	b.db.Users["user"] = v
	if a.save() != nil || b.save() != nil {
		t.Fatal("save")
	}
	plan := migrationPlan{Owner: old, Confirmed: true, OwnerHistory: "member", Members: []mapping{
		{"legacy", old, "sudzekai", true}, {second, old, "sudzekai", false}, {"legacy", "user", "user", true},
	}}
	if h.migrate(plan) == nil {
		t.Fatal("accepted missing mapping")
	}
	plan.Members = append(plan.Members, mapping{second, "user", "user", true})
	if h.migrate(plan) == nil {
		t.Fatal("accepted ambiguous merge")
	}
	plan.Members[3].Primary = false
	if err := os.Mkdir("avatars", 0700); err != nil {
		t.Fatal(err)
	}
	if err := os.WriteFile("avatars/user.jpg", []byte("profile"), 0600); err != nil {
		t.Fatal(err)
	}
	if err := h.migrate(plan); err != nil {
		t.Fatal(err)
	}
	*admin = "admin"
	target, err := openStore("sqlite", "rooms.db")
	if err != nil {
		t.Fatal(err)
	}
	t.Cleanup(func() { target.sql.Close() })
	if target.migrate(plan) != nil {
		t.Fatal("retry")
	}
	if data, err := os.ReadFile("accounts/avatars/user.jpg"); err != nil || string(data) != "profile" {
		t.Fatal("avatar")
	}
	return target
}
func TestUnifiedMigration(t *testing.T) {
	h := unifiedFixture(t)
	a, b := h.resolve(""), h.resolve("Other")
	u := h.root.db.Users["user"]
	if u.Created != 123 || u.Name != "User" || u.Banned || u.Admin || bcrypt.CompareHashAndPassword([]byte(u.Hash), []byte("previous")) != nil {
		t.Fatal("profile")
	}
	if !b.db.Users["user"].Banned || a.db.Users["user"].Created != 400 || a.db.Users["user"].Messages != 19 || b.db.Users["user"].VoiceMS != 38 || a.db.History[0]["id"] != "user" {
		t.Fatal("local data")
	}
	if h.root.db.Users["sudzekai"].Created != 0 {
		t.Fatal("invented registration date")
	}
	if !a.isAdmin("sudzekai") || !b.isAdmin("sudzekai") || h.root.db.Users["admin"].Hash != h.hash {
		t.Fatal("privileges")
	}
	var n int
	if h.sql.QueryRow("SELECT COUNT(*) FROM remote_members WHERE login='admin'").Scan(&n) != nil || n != 0 {
		t.Fatal("creator membership")
	}
	var data []byte
	if h.sql.QueryRow("SELECT profile FROM remote_members WHERE login='user'").Scan(&data) != nil || strings.Contains(string(data), u.Hash) {
		t.Fatal("local password")
	}
}
func TestUnifiedAccess(t *testing.T) {
	h := unifiedFixture(t)
	s, b := h.resolve(""), h.resolve("Other")
	login := func(id string) *peer {
		pair, ok := h.root.issue(id, "", false)
		if !ok {
			t.Fatal("token")
		}
		p := &peer{id: id, space: h.root, sid: tokenID(pair.Access), out: make(chan []byte, 512), children: map[string]*peer{}}
		p.until.Store(h.root.db.Users[id].Grants[p.sid].Until)
		h.root.attach(p)
		h.subscribeRooms(p)
		return p
	}
	first, second, owner := login("user"), login("user"), login("admin")
	if len(first.children) != 1 || len(owner.children) != 2 {
		t.Fatal("access")
	}
	act := func(p *peer, q request) {
		if !h.route(p, q, wireRequest(q)) {
			t.Fatal("disconnected")
		}
	}
	act(first, request{Op: "chat", Text: "denied", ServerID: b.id})
	act(first, request{Op: "join", ServerID: b.id})
	if len(b.db.History) > 0 || first.children[b.id] != nil {
		t.Fatal("local ban bypass")
	}
	act(first, request{Op: "chat", Text: "ok", ServerID: s.id})
	if len(s.db.History) != 2 || len(second.out) == 0 {
		t.Fatal("multicast")
	}
	act(first, request{Op: "read", ServerID: s.id})
	if len(second.out) < 2 {
		t.Fatal("read not synced")
	}
	act(first, request{Op: "leave", ServerID: s.id})
	if len(first.children)+len(second.children) != 0 || !s.db.Users["user"].Left {
		t.Fatal("still connected")
	}
	act(owner, request{Op: "invite", Seconds: 300, ServerID: s.id, Uses: 1})
	var code string
	for len(owner.out) > 0 {
		var m M
		json.Unmarshal(<-owner.out, &m)
		if m["op"] == "invite" {
			code = m["code"].(string)
		}
	}
	if code == "" {
		t.Fatal("invitation")
	}
	act(first, request{Op: "join", Code: code})
	if len(first.children) != 1 || len(second.children) != 1 || s.db.Users["user"].Created != 400 || s.db.Users["user"].Messages != 20 {
		t.Fatal("rejoin")
	}
	act(first, request{Op: "leave", ServerID: s.id})
	act(first, request{Op: "join", Code: code})
	if first.children[s.id] != nil {
		t.Fatal("reused invitation")
	}
	before := h.directory(first)["profile"].(M)["messages"]
	h.manage(request{Op: "remove", Server: s.id, Name: s.db.Name})
	if h.resolve("") != nil || before != h.directory(first)["profile"].(M)["messages"] {
		t.Fatal("lost totals")
	}
}
func wireRequest(q request) []byte { b, _ := json.Marshal(q); return b }
func TestFreshDirectory(t *testing.T) {
	t.Chdir(t.TempDir())
	if err := os.WriteFile("admin-password", []byte("only-for-test-setup"), 0600); err != nil {
		t.Fatal(err)
	}
	h, err := openStore("sqlite", "db")
	if err != nil {
		t.Fatal(err)
	}
	defer h.sql.Close()
	if h.root == nil || h.owner != "admin" || h.root.mode() != "closed" {
		t.Fatal("setup")
	}
	h.manage(request{Op: "registration", Mode: "invite"})
	_, code := h.manage(request{Op: "rootInvite"})
	var hash string
	q := request{Op: "register", Name: "Test account", Login: "tester", Password: "for-tests", Code: code}
	if msg := h.root.auth(q, &hash); msg != "" {
		t.Fatal(msg)
	}
	q.Login = "second"
	if h.root.auth(q, &hash) == "" {
		t.Fatal("invite reuse")
	}
	h.manage(request{Op: "registration", Mode: "open"})
	q.Login = "admin"
	if h.root.auth(q, &hash) == "" {
		t.Fatal("reserved login")
	}
	id, _ := h.manage(request{Op: "create", Name: "Private", Mode: "closed"})
	if id == "" {
		t.Fatal("create")
	}
	h.manage(request{Op: "addMember", Server: id, Target: "tester"})
	if !h.lookup("", id).eligible("tester") {
		t.Fatal("missing member")
	}
	h.manage(request{Op: "globalBan", Target: "tester", Value: true})
	if _, ok := h.root.issue("tester", "", false); ok {
		t.Fatal("global ban")
	}
}

func TestLargeDirectory(t *testing.T) {
	h := &catalog{root: globalSpace(nil), rooms: map[string]*space{}}
	for n := 0; n < 100; n++ {
		s := newSpace(nil, newID(), state{Name: newID(), Users: map[string]account{}})
		h.rooms[s.id] = s
		for i := 0; i < 500; i++ {
			id := fmt.Sprintf("user%03d", i)
			s.db.Users[id] = account{Name: id, Read: 1000}
		}
		for i := 0; i < 150; i++ {
			s.db.History = append(s.db.History, M{"time": int64(i), "text": "history-only"})
		}
	}
	started := time.Now()
	for i := 0; i < 500; i++ {
		p := &peer{id: fmt.Sprintf("user%03d", i), children: map[string]*peer{}}
		view := h.directory(p)
		if len(p.children) != 0 || len(view["rooms"].([]M)) != 100 || strings.Contains(string(wire(view)), "history-only") {
			t.Fatal("directory")
		}
	}
	t.Log("500 sessions, 100 rooms, 50000 memberships", time.Since(started))
}
func TestCreatorHistory(t *testing.T) {
	fixture(t)
	h, err := openStore("sqlite", "old.db")
	if err != nil {
		t.Fatal(err)
	}
	s := h.resolve("")
	u := s.db.Users[*admin]
	u.Messages = 3
	u.VoiceMS = 234
	s.db.Users[*admin] = u
	s.db.History = append(s.db.History, M{"id": *admin, "name": "Old", "text": "creator", "mid": "old-mid"})
	if s.save() != nil {
		t.Fatal("save")
	}
	h.sql.Close()
	if e := writePlan("sqlite", "old.db", "mapping.json"); e != nil {
		t.Fatal(e)
	}
	data, e := os.ReadFile("mapping.json")
	if e != nil {
		t.Fatal(e)
	}
	var plan migrationPlan
	if json.Unmarshal(data, &plan) != nil || plan.Confirmed || len(plan.Members) != 2 || strings.Contains(string(data), u.Hash) {
		t.Fatal("plan")
	}
	for i, row := range plan.Members {
		if row.Account != "" || row.Primary {
			t.Fatal("automatic mapping")
		}
		plan.Members[i].Primary = true
		plan.Members[i].Account = row.Login
		if row.Login == *admin {
			plan.Members[i].Account = "sudzekai"
		}
	}
	plan.OwnerHistory = "creator"
	plan.Confirmed = true
	data, _ = json.Marshal(plan)
	if os.WriteFile("confirmed.json", data, 0600) != nil {
		t.Fatal("plan")
	}
	for i := 0; i < 2; i++ {
		if e = runMigration("sqlite", "old.db", "confirmed.json"); e != nil {
			t.Fatal(e)
		}
	}
	migrated, e := openStore("sqlite", "old.db")
	if e != nil {
		t.Fatal(e)
	}
	defer migrated.sql.Close()
	msg := migrated.resolve("").db.History[1]
	if msg["id"] != "admin" || msg["name"] != creatorName || msg["mid"] != "old-mid" || migrated.root.db.Users["admin"].Messages != 3 || migrated.resolve("").db.Users["sudzekai"].Messages != 0 {
		t.Fatal("creator history")
	}
}
