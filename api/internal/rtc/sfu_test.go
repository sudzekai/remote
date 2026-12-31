package rtc

import (
	"bytes"
	"fmt"
	w "github.com/pion/webrtc/v4"
	"net"
	"strings"
	"testing"
	"time"
)

type packet struct {
	id      string
	payload []byte
}
type endpoint struct {
	group      *Group
	c          *Client
	s          *Session
	received   chan packet
	negotiated chan bool
}

func pair(t *testing.T, server *w.API, id string) *endpoint {
	t.Helper()
	clientAPI, e := API(nil, "", true)
	if e != nil {
		t.Fatal(e)
	}
	p := &endpoint{received: make(chan packet, 256), negotiated: make(chan bool, 8)}
	state := make(chan string, 16)
	p.group, e = NewGroup("room", id, make([]byte, 16))
	if e != nil {
		t.Fatal(e)
	}
	p.c, e = NewClient(p.group, clientAPI, func(id string, b []byte) { p.received <- packet{id, bytes.Clone(b)} }, func(s string) { state <- s }, func(byte, bool, uint8) {})
	if e != nil {
		t.Fatal(e)
	}
	p.s, e = NewSession(server, id, func(desc w.SessionDescription) {
		answer, err := p.c.Remote(desc)
		if err != nil {
			t.Error(err)
			return
		}
		if answer != nil {
			p.s.Answer(answer.SDP)
			p.negotiated <- true
		}
	}, func(byte, bool) {}, func() { t.Error("SFU failed", id) })
	if e != nil {
		t.Fatal(e)
	}
	t.Cleanup(func() { p.s.Close(); p.c.Close() })
	offer, e := p.c.Offer()
	if e != nil {
		t.Fatal(e)
	}
	go p.s.Run(offer.SDP)
	timer := time.After(5 * time.Second)
	for {
		select {
		case v := <-state:
			if v == "connected" {
				return p
			}
		case <-timer:
			t.Fatal("ICE timeout", id)
		}
	}
}
func (p *endpoint) subscribe(t *testing.T, sources ...*Source) {
	t.Helper()
	want := map[*Source]bool{}
	for _, s := range sources {
		want[s] = true
	}
	p.s.Subscribe(want)
	select {
	case <-p.negotiated:
	case <-time.After(3 * time.Second):
		t.Fatal("subscription timeout")
	}
	time.Sleep(120 * time.Millisecond)
}
func TestSFU(t *testing.T) {
	c, err := net.ListenPacket("udp4", "127.0.0.1:0")
	if err != nil {
		t.Fatal(err)
	}
	mux := w.NewICEUDPMux(nil, c)
	t.Cleanup(func() { mux.Close() })
	api, err := API(mux, "", true)
	if err != nil {
		t.Fatal(err)
	}
	a, b, other := pair(t, api, "alice"), pair(t, api, "bob"), pair(t, api, "other")
	members := map[string][]byte{"alice": a.group.Announcement(), "bob": b.group.Announcement()}
	epoch := strings.Repeat("a", 32)
	ab, okA := a.group.Rotate(epoch, members)
	ba, okB := b.group.Rotate(epoch, members)
	if !okA || !okB || !a.group.Accept(epoch, "bob", ba["alice"]) || !b.group.Accept(epoch, "alice", ab["bob"]) {
		t.Fatal("group")
	}
	for _, s := range a.s.Sources {
		s.Enable(true, 20)
	}
	v := a.s.Sources
	b.subscribe(t, v['A'], v['V'], v['S'], v['C'])
	audio := []byte{0xf8, 0xff, 0xfe}
	video := append([]byte{0, 0, 0, 1, 0x65}, bytes.Repeat([]byte{0x41}, 24000)...)
	send := func() {
		for _, kind := range []byte(Kinds) {
			data := audio
			if Video(kind) {
				data = video
			}
			if e := a.c.Send(kind, data); e != nil {
				t.Fatal(e)
			}
		}
	}
	seen := map[string]bool{}
	for range 20 {
		send()
		time.Sleep(20 * time.Millisecond)
		for len(b.received) > 0 {
			got := <-b.received
			expected := audio
			if Video(got.id[0]) {
				expected = video
			}
			if !bytes.Equal(got.payload, expected) || !strings.HasSuffix(got.id, "alice") {
				t.Fatal("payload/identity mismatch", got.id, len(got.payload))
			}
			seen[got.id] = true
		}
		if len(seen) == 4 {
			break
		}
	}
	if len(seen) != 4 || len(other.received) != 0 {
		t.Fatal("routing", seen, len(other.received))
	}
	b.subscribe(t, v['A'])
	for len(b.received) > 0 {
		<-b.received
	}
	send()
	time.Sleep(100 * time.Millisecond)
	if len(b.received) != 1 || (<-b.received).id != "Aalice" {
		t.Fatal("unsubscribe")
	}
	v['A'].Enable(false, 20)
	send()
	time.Sleep(70 * time.Millisecond)
	if len(b.received) != 0 {
		t.Fatal("muted audio forwarded")
	}
	b.subscribe(t, v['A'], v['V'])
	for range 8 {
		send()
		time.Sleep(20 * time.Millisecond)
	}
	if len(b.received) == 0 || (<-b.received).id != "Valice" {
		t.Fatal("resubscribe")
	}
	for _, p := range []*endpoint{a, b, other} {
		stats := p.c.pc.GetStats()
		ok := false
		for _, r := range stats {
			if s, is := r.(w.ICECandidateStats); is && s.Type == w.StatsTypeRemoteCandidate && int(s.Port) == c.LocalAddr().(*net.UDPAddr).Port {
				ok = true
			}
		}
		if !ok {
			t.Fatal(fmt.Sprint("missing server candidate ", c.LocalAddr()))
		}
	}
}
