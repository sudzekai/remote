package main

import (
	"os"
	"testing"
	"time"
)

func TestQuota(t *testing.T) {
	s := testSpace(t)
	h := testCatalog(s)
	l := storageLimits{1, 2, 7, 3}
	h.manage(request{Op: "storage", Server: s.id, Storage: l})
	if s.limits() != l || s.fits(1048577) {
		t.Fatal("limits")
	}
	id := newID()
	os.MkdirAll("files", 0700)
	os.WriteFile("files/"+id, []byte("hello"), 0600)
	s.db.History = append(s.db.History, M{"file": id, "time": time.Now().Add(-8 * 24 * time.Hour).UnixMilli(), "text": "caption", "size": 5})
	s.indexFiles()
	if len(s.db.History[1]["digest"].(string)) != 64 || s.used() != 5 {
		t.Fatal("index")
	}
	s.online["u"] = &peer{drafts: map[string]*stagedFile{"u": {meta: M{"size": 1 << 20}}}}
	if s.fits(1 << 20) {
		t.Fatal("reserve")
	}
	delete(s.online, "u")
	s.clean(l, nil, time.Now())
	if s.used() != 5 {
		t.Fatal("migration grace")
	}
	s.clean(l, nil, time.Now().Add(8*24*time.Hour))
	if s.db.History[1]["removed"] != true || s.db.History[1]["text"] != "caption" || s.used() != 0 {
		t.Fatal("expiry")
	}
	if _, err := os.Stat("files/" + id); !os.IsNotExist(err) {
		t.Fatal("disk")
	}
	s.db.History = []M{{"file": "a"}, {"file": "b"}, {"file": "c"}}
	h.manage(request{Op: "eraseFiles", Server: s.id, Files: []string{"a", "c"}})
	if s.db.History[1]["file"] != "b" || s.db.History[0]["removed"] != true || s.db.History[2]["removed"] != true {
		t.Fatal("selection")
	}
	l.Depth = 1
	s.clean(l, nil, time.Now())
	if len(s.db.History) != 1 {
		t.Fatal("trim")
	}
}
