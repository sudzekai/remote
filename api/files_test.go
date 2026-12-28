package main

import (
	"bytes"
	"encoding/base64"
	"encoding/json"
	"strings"
	"testing"
)

func TestFiles(t *testing.T) {
	s := testSpace(t)
	p := &peer{space: s, id: "user", out: make(chan []byte, 20)}
	s.db = state{Users: map[string]account{"user": {Name: "User"}}}
	s.online = map[string]*peer{"user": p}
	p.handle(wire(M{"op": "putFile", "size": fileLimit + 1, "name": "file"}))
	if !bytes.Contains(<-p.out, []byte("fileError")) {
		t.Fatal("limit")
	}
	p.handle(wire(M{"op": "putFile", "size": piece + 2, "name": "файл.mp4"}))
	for _, data := range []string{strings.Repeat("x", piece), "ok"} {
		if !bytes.Contains(<-p.out, []byte("fileNext")) {
			t.Fatal("ack")
		}
		p.handle([]byte("U" + base64.StdEncoding.EncodeToString([]byte(data))))
	}
	var m M
	json.Unmarshal(<-p.out, &m)
	<-p.out
	if m["filename"] != "файл.mp4" {
		t.Fatal(m)
	}
	p.handle(wire(M{"op": "getFile", "target": m["file"]}))
	<-p.out
	p.handle([]byte("D"))
	if !bytes.Contains(<-p.out, []byte("b2s=")) {
		t.Fatal("download")
	}
	p.handle(wire(M{"op": "getFile", "target": "../state.json"}))
	if !bytes.Contains(<-p.out, []byte("fileError")) {
		t.Fatal("path")
	}
}
