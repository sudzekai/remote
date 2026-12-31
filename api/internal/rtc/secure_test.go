package rtc

import (
	"bytes"
	"crypto/rand"
	"strings"
	"testing"
)

func establish(t testing.TB, epoch string, groups ...*Group) {
	t.Helper()
	members := map[string][]byte{}
	for _, g := range groups {
		members[g.self] = g.Announcement()
	}
	envelopes := map[string]map[string][]byte{}
	for _, g := range groups {
		boxes, ok := g.Rotate(epoch, members)
		if !ok {
			t.Fatal("roster")
		}
		envelopes[g.self] = boxes
	}
	for _, g := range groups {
		for id, boxes := range envelopes {
			if id == g.self {
				continue
			}
			if !g.Accept(epoch, id, boxes[g.self]) || g.Accept(epoch, id, boxes[g.self]) {
				t.Fatal("envelope or duplicate")
			}
		}
		if !g.Ready() {
			t.Fatal("not ready")
		}
	}
}
func TestEncryptedMedia(t *testing.T) {
	code := make([]byte, 16)
	rand.Read(code)
	a, _ := NewGroup("room", "alice", code)
	b, _ := NewGroup("room", "bob", code)
	c, _ := NewGroup("room", "carol", code)
	if a.seal('A', []byte{1}) != nil {
		t.Fatal("unkeyed")
	}
	establish(t, strings.Repeat("a", 32), a, b, c)
	frame := bytes.Repeat([]byte{0, 0, 0, 1, 0x65, 1, 2, 3}, 8192)
	for _, k := range []byte(Kinds) {
		packet := a.seal(k, frame)
		id := string(k) + "alice"
		if bytes.Contains(packet, frame[:32]) || b.open(id, frame) != nil || b.open(string(k)+"carol", packet) != nil {
			t.Fatal("plaintext or identity")
		}
		broken := bytes.Clone(packet)
		broken[20] ^= 1
		if b.open(id, broken) != nil || !bytes.Equal(b.open(id, packet), frame) || b.open(id, packet) != nil {
			t.Fatal("authentication or replay")
		}
		if !bytes.Equal(c.open(id, packet), frame) {
			t.Fatal("third peer")
		}
	}
	old := a.seal('V', frame)
	establish(t, strings.Repeat("b", 32), a, b)
	for range 3 {
		a.seal('V', frame)
	}
	after := a.seal('V', frame)
	if b.open("Valice", old) != nil || c.open("Valice", after) != nil || !bytes.Equal(b.open("Valice", after), frame) {
		t.Fatal("leave")
	}
	// Removal must hold even for a recipient that retains the preceding key.
	if !bytes.Equal(c.open("Valice", old), frame) {
		t.Fatal("prior key missing")
	}
	fake, _ := NewGroup("room", "bob", make([]byte, 16))
	if _, ok := a.Rotate(strings.Repeat("c", 32), map[string][]byte{"alice": a.Announcement(), "bob": fake.Announcement()}); ok || a.Ready() || a.seal('A', frame) != nil {
		t.Fatal("bad invitation")
	}
}

func BenchmarkEncryptedMedia(b *testing.B) {
	a, _ := NewGroup("room", "alice", make([]byte, 16))
	c, _ := NewGroup("room", "bob", make([]byte, 16))
	establish(b, strings.Repeat("d", 32), a, c)
	for name, n := range map[string]int{"opus": 160, "screen": 65536} {
		b.Run(name, func(b *testing.B) {
			frame := make([]byte, n)
			for b.Loop() {
				if c.open("Valice", a.seal('V', frame)) == nil {
					b.Fatal("frame")
				}
			}
		})
	}
}
