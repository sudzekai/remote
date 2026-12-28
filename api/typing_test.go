package main

import (
	"encoding/json"
	"testing"
)

func TestTyping(t *testing.T) {
	s := testSpace(t)
	one := &peer{space: s, id: "user", out: make(chan []byte, 2)}
	two := &peer{space: s, id: "peer", out: make(chan []byte, 2)}
	s.online = map[string]*peer{"user": one, "peer": two}
	for _, active := range []bool{true, false} {
		one.handle(wire(M{"op": "typing", "id": "fake", "text": "draft", "value": active}))
		if len(one.out) != 0 || len(two.out) != 1 {
			t.Fatal("recipients")
		}
		var m M
		if json.Unmarshal(<-two.out, &m) != nil || len(m) != 3 || m["op"] != "typing" || m["id"] != "user" || m["value"] != active {
			t.Fatal(m)
		}
	}
}
