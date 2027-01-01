package main

import (
	"encoding/json"
	"net/http"
	"net/http/httptest"
	"os"
	"strings"
	"testing"
	"time"
)

func TestAttachmentBatch(t *testing.T) {
	s := testSpace(t)
	p := &peer{space: s, id: "user", out: make(chan []byte, 64)}
	s.db.History = nil
	s.online = map[string]*peer{"user": p}
	s.db.Policy.Storage = storageLimits{1, 8, 7, 150}
	mux := http.NewServeMux()
	testCatalog(s).webRoutes(mux)
	pair, ok := s.issue("user", "", false)
	if !ok {
		t.Fatal("session")
	}
	token := pair.Access
	p.sid = tokenID(token)
	req := func(method, id, data string, code int) string {
		r := httptest.NewRequest(method, "https://localhost/web/files/"+id, strings.NewReader(data))
		r.Header.Set("Authorization", "Bearer "+token)
		r.Header.Set("X-File-Name", "x.txt")
		if method == "GET" {
			r.Header.Set("Range", "bytes=1-2")
		}
		w := httptest.NewRecorder()
		mux.ServeHTTP(w, r)
		if w.Code != code {
			t.Fatalf("%s: %d want %d %q", method, w.Code, code, w.Body.String())
		}
		return w.Body.String()
	}
	keys := []string{newID(), newID(), newID(), newID(), newID()}
	req("PUT", newID(), strings.Repeat("x", 1048577), 413)
	for _, k := range keys {
		req("PUT", k, "abcd", 201)
	}
	if len(s.db.History) != 0 || s.reserved() != 20 {
		t.Fatal("draft leaked")
	}
	req("PUT", newID(), "abcd", 409)
	req("GET", p.drafts[keys[0]].meta["file"].(string), "", 404)
	req("DELETE", keys[4], "", 204)
	if p.publishFiles(M{}, keys) || p.publishFiles(M{}, []string{keys[1], keys[1]}) {
		t.Fatal("invalid batch")
	}
	p.handle(wire(M{"op": "chat", "files": keys[:4], "text": "caption"}))
	if len(s.db.History) != 1 || len(p.drafts) != 0 || s.used() != 4 {
		t.Fatal("commit", len(s.db.History), len(p.drafts), s.used())
	}
	var m M
	if json.Unmarshal(wire(s.db.History[0]), &m) != nil || len(entries(m)) != 4 || m["text"] != "caption" {
		t.Fatal("history")
	}
	id := entries(m)[2]["file"].(string)
	if req("GET", id, "", 206) != "bc" {
		t.Fatal("range")
	}
	s.clean(s.limits(), []string{id}, time.Now())
	if entries(s.db.History[0])[2]["removed"] != true || s.used() != 4 || s.db.History[0]["text"] != "caption" {
		t.Fatal("partial removal")
	}
	req("GET", id, "", 404)
	req("PUT", keys[0], "abcd", 201)
	path := p.root + "files/" + p.drafts[keys[0]].meta["file"].(string) + ".part"
	p.discardExpired(time.Now().Add(2 * time.Hour))
	if _, err := os.Stat(path); !os.IsNotExist(err) || len(p.drafts) != 0 {
		t.Fatal("expiry")
	}
	s.revokeGrant(p.id, p.sid)
	req("GET", id, "", 401)
}
