package main

import (
	"golang.org/x/crypto/bcrypt"
	"testing"
)

func TestProfile(t *testing.T) {
	s := testSpace(t)
	s.mu.Lock()
	defer s.mu.Unlock()
	p := &peer{space: s, id: "user", out: make(chan []byte, 20)}
	h, _ := bcrypt.GenerateFromPassword([]byte("previous"), 4)
	s.db = state{Users: map[string]account{"user": {Hash: string(h)}, *admin: {Name: "Owner"}}}
	s.online = map[string]*peer{"user": p}
	p.nickname("owner")
	if s.db.Users["user"].Name != "" {
		t.Fatal("duplicate")
	}
	p.nickname("New")
	if s.db.Users["user"].Name != "New" {
		t.Fatal("rename")
	}
	p.password(request{Target: *admin, Password: "changed!"})
	if s.db.Users[*admin].Hash != "" {
		t.Fatal("permissions")
	}
	p.password(request{Text: "previous", Password: "changed!"})
	if bcrypt.CompareHashAndPassword([]byte(s.db.Users["user"].Hash), []byte("changed!")) != nil {
		t.Fatal("change")
	}
}
