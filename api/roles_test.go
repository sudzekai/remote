package main

import (
	"encoding/json"
	"testing"
)

func TestRoles(t *testing.T) {
	s := testSpace(t)
	s.db = state{Users: map[string]account{*admin: {Name: "Owner"}, "mod": {Name: "Moderator"}, "guest": {Name: "Guest"}, "second": {Name: "Second", Admin: true}}}
	owner := &peer{space: s, id: *admin, out: make(chan []byte, 64)}
	mod := &peer{space: s, id: "mod", out: make(chan []byte, 64)}
	s.online = map[string]*peer{*admin: owner, "mod": mod}
	action := func(p *peer, op, id string, value bool) { p.handle(wire(M{"op": op, "target": id, "value": value})) }
	action(mod, "setAdmin", "mod", true)
	if s.isAdmin("mod") {
		t.Fatal("self promote")
	}
	action(owner, "setAdmin", "mod", true)
	if s.isAdmin("mod") {
		t.Fatal("management via user connection")
	}
	h := testCatalog(s)
	h.manage(request{Op: "setAdmin", Server: s.id, Target: "mod", Value: true})
	if !s.isAdmin("mod") {
		t.Fatal("promote")
	}
	action(mod, "setAdmin", "guest", true)
	action(mod, "setAdmin", "second", false)
	action(mod, "ban", *admin, true)
	action(mod, "ban", "second", true)
	if s.isAdmin("guest") || !s.isAdmin("second") || s.db.Users[*admin].Banned || s.db.Users["second"].Banned {
		t.Fatal("role hierarchy")
	}
	action(mod, "ban", "guest", true)
	var b []byte
	var saved account
	if e := s.sql.QueryRow("SELECT profile FROM remote_members WHERE server_id=? AND login=?", s.id, "guest").Scan(&b); e != nil || json.Unmarshal(b, &saved) != nil || !saved.Banned {
		t.Fatal("persist")
	}
	var verified string
	if s.auth(request{Op: "login", Login: "guest", Password: "test-only-password"}, &verified) != "Доступ закрыт" {
		t.Fatal("banned login")
	}
	blocked := &peer{space: s, id: "guest"}
	blocked.handle(wire(M{"op": "voice", "value": true}))
	if blocked.voice {
		t.Fatal("banned voice")
	}
	found := false
	for len(mod.out) > 0 {
		var u struct {
			Op   string
			List []string
		}
		json.Unmarshal(<-mod.out, &u)
		if u.Op == "bans" && len(u.List) == 1 && u.List[0] == "guest" {
			found = true
		}
	}
	if !found {
		t.Fatal("ban list")
	}
	action(mod, "unban", "guest", true)
	if s.db.Users["guest"].Banned {
		t.Fatal("unban")
	}
	h.manage(request{Op: "setAdmin", Server: s.id, Target: "mod", Value: false})
	action(mod, "ban", "guest", true)
	if s.isAdmin("mod") || s.db.Users["guest"].Banned {
		t.Fatal("demote")
	}
}
