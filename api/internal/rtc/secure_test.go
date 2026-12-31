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
func endpointGroup(t testing.TB, id string) *Group {
	seed := make([]byte, 32)
	rand.Read(seed)
	tag := make([]byte, 16)
	rand.Read(tag)
	g, e := NewGroup("room", id, seed, tag)
	if e != nil {
		t.Fatal(e)
	}
	return g
}
func TestEncryptedMedia(t *testing.T) {
	a, b, c := endpointGroup(t, "alice"), endpointGroup(t, "bob"), endpointGroup(t, "carol")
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
	fake := endpointGroup(t, "bob")
	fake.announcement[10] ^= 1
	if ValidJoin("room", "other", b.Announcement()) || ValidJoin("else", "bob", b.Announcement()) {
		t.Fatal("identity context")
	}
	if _, ok := a.Rotate(strings.Repeat("c", 32), map[string][]byte{"alice": a.Announcement(), "bob": fake.Announcement()}); ok || a.Ready() || a.seal('A', frame) != nil {
		t.Fatal("bad signature")
	}
}

func BenchmarkEncryptedMedia(b *testing.B) {
	a, c := endpointGroup(b, "alice"), endpointGroup(b, "bob")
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
