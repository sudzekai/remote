package main

import (
	"crypto/sha256"
	"fmt"
	"net/http/httptest"
	"os"
	"strconv"
	"strings"
	"testing"
	"time"
)

func TestResumeAndDedup(t *testing.T) {
	s := testSpace(t)
	s.db.History = nil
	p := &peer{space: s, id: "user", out: make(chan []byte, 64)}
	s.online = map[string]*peer{"user": p}
	pair, ok := s.issue("user", "", false)
	if !ok {
		t.Fatal("grant")
	}
	p.sid = tokenID(pair.Access)
	key := newID()
	put := func(name, chunk string, offset, code, want int) {
		r := httptest.NewRequest("PUT", "/", strings.NewReader(chunk))
		r.Header.Set("X-File-Name", name)
		r.Header.Set("X-Upload-Length", "6")
		r.Header.Set("X-Upload-Digest", fmt.Sprintf("%x", sha256.Sum256([]byte("abcdef"))))
		r.Header.Set("X-Upload-Offset", strconv.Itoa(offset))
		w := httptest.NewRecorder()
		p.serveFile(w, r, key)
		if w.Code != code || want >= 0 && w.Header().Get("X-Upload-Offset") != strconv.Itoa(want) {
			t.Fatalf("status %d offset %s", w.Code, w.Header().Get("X-Upload-Offset"))
		}
	}
	put("a.txt", "abc", 0, 204, 3)
	p.discardExpired(time.Time{})
	put("a.txt", "", 0, 204, 3)
	put("a.txt", "abc", 0, 204, 3)
	put("a.txt", "def", 3, 201, 6)
	if !p.publishFiles(M{}, []string{key}) {
		t.Fatal("publish")
	}
	key = newID()
	put("b.txt", "abcdef", 0, 201, 6)
	if !p.publishFiles(M{}, []string{key}) || s.used() != 6 {
		t.Fatal("duplicate")
	}
	a, b := entries(s.db.History[0])[0], entries(s.db.History[1])[0]
	if a["file"] == b["file"] || a["filename"] == b["filename"] {
		t.Fatal("references")
	}
	dir := s.root + "files/"
	path := dir + b["file"].(string)
	if os.Remove(path) != nil || os.WriteFile(path, []byte("abcdef"), 0600) != nil || s.used() != 12 {
		t.Fatal("fixture")
	}
	s.indexFiles()
	s.indexFiles()
	if s.used() != 6 {
		t.Fatal("migration")
	}
	s.clean(s.limits(), []string{a["file"].(string)}, time.Now())
	if got, _ := os.ReadFile(path); string(got) != "abcdef" {
		t.Fatal("lost reference")
	}
	s.clean(s.limits(), []string{b["file"].(string)}, time.Now())
	if _, e := os.Stat(path); !os.IsNotExist(e) {
		t.Fatal("leak")
	}
	key = newID()
	put("bad", "xxxxxx", 0, 422, -1)
	key = newID()
	put("pending", "ab", 0, 204, 2)
	s.expireUploads(time.Now().Add(25 * time.Hour))
	if s.reserved() != 0 {
		t.Fatal("stale upload")
	}
}
