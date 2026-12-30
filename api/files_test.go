package main

import (
	"net/http/httptest"
	"testing"
)

func TestControlChannelIgnoresRetiredTransfers(t *testing.T) {
	s := testSpace(t)
	p := actor(s, "user")
	before := len(s.db.History)
	for _, cmd := range []string{"putFile", "getFile", "cancelFile"} {
		p.handle(wire(M{"op": cmd, "size": 2, "name": "x"}))
	}
	p.handle([]byte("UYWI="))
	p.handle([]byte("D"))
	if len(p.out) != 0 || len(p.drafts) != 0 || len(s.db.History) != before {
		t.Fatal("obsolete file protocol active")
	}
}

func TestDownloadRequiresFileID(t *testing.T) {
	s := testSpace(t)
	p := actor(s, "user")
	response := httptest.NewRecorder()
	p.serveFile(response, httptest.NewRequest("GET", "/", nil), "../state.json")
	if response.Code != 404 {
		t.Fatal(response.Code)
	}
}
