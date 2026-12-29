package rtc

import (
	"errors"
	"strings"
	"sync"
	"sync/atomic"
	"time"

	"github.com/pion/rtp"
	w "github.com/pion/webrtc/v4"
	"golang.org/x/time/rate"
)

// Source identity is always assigned by the authenticated room, never by SDP.
type Source struct {
	Track             *w.TrackLocalStaticRTP
	enabled, reading  atomic.Bool
	capMbps           atomic.Int32
	lastKey, lastSlow atomic.Int64
	feedback          func(byte, bool)
	kind              byte
}

func (s *Source) Enable(enabled bool, mbps int) {
	s.capMbps.Store(int32(min(20, max(1, mbps))))
	s.enabled.Store(enabled)
}
func (s *Source) request(key bool, loss uint8) {
	if !Video(s.kind) || (!key && loss < 6) {
		return
	}
	stamp, interval := &s.lastSlow, int64(1300)
	if key {
		stamp, interval = &s.lastKey, 600
	}
	now := time.Now().UnixMilli()
	old := stamp.Load()
	if now-old >= interval && stamp.CompareAndSwap(old, now) {
		s.feedback(s.kind, key)
	}
}

type Session struct {
	Browser   bool
	api       *w.API
	Sources   map[byte]*Source
	outbound  atomic.Pointer[map[*Source]bool]
	activity  atomic.Int64
	signal    func(w.SessionDescription)
	failed    func()
	changes   chan struct{}
	answers   chan string
	done      chan struct{}
	closeOnce sync.Once
}

func NewSession(api *w.API, id string, signal func(w.SessionDescription), feedback func(byte, bool), failed func()) (*Session, error) {
	s := &Session{api: api, signal: signal, failed: failed, Sources: map[byte]*Source{}, changes: make(chan struct{}, 1), answers: make(chan string, 1), done: make(chan struct{})}
	for _, k := range []byte(Kinds) {
		track, err := w.NewTrackLocalStaticRTP(codec(k), string(k)+id, "room-"+id)
		if err != nil {
			return nil, err
		}
		s.Sources[k] = &Source{Track: track, kind: k, feedback: feedback}
	}
	return s, nil
}
func (s *Session) LastActive() time.Time { return time.UnixMilli(s.activity.Load()) }
func (s *Session) Close() {
	s.closeOnce.Do(func() {
		for _, source := range s.Sources {
			source.enabled.Store(false)
		}
		close(s.done)
	})
}
func (s *Session) Subscribe(want map[*Source]bool) {
	s.outbound.Store(&want)
	select {
	case s.changes <- struct{}{}:
	default:
	}
}
func (s *Session) Answer(sdp string) {
	select {
	case s.answers <- sdp:
	default:
	}
}
func (s *Session) forward(t *w.TrackRemote, _ *w.RTPReceiver) {
	var k byte
	if s.Browser {
		k = 'A'
		if t.Kind() == w.RTPCodecTypeVideo {
			k = 'C'
		}
	} else {
		if len(t.ID()) != 1 {
			return
		}
		k = t.ID()[0]
	}
	src := s.Sources[k]
	if src == nil || !strings.EqualFold(t.Codec().MimeType, codec(k).MimeType) || !src.reading.CompareAndSwap(false, true) {
		return
	}
	defer src.reading.Store(false)
	// Enforce a per-publisher byte budget without reconstructing frames.
	limit := rate.NewLimiter(32000, 8000)
	var mbps int32
	var pkt rtp.Packet
	var buf [1600]byte
	var nextActivity time.Time
	for {
		n, _, err := t.Read(buf[:])
		if err != nil {
			return
		}
		if !src.enabled.Load() {
			continue
		}
		now := time.Now()
		if cap := src.capMbps.Load(); Video(k) && cap != mbps {
			mbps = cap
			bytes := int(mbps) * 125000
			limit = rate.NewLimiter(rate.Limit(bytes), bytes/2)
		}
		if !limit.AllowN(now, n) {
			src.request(false, 255)
			continue
		}
		if pkt.Unmarshal(buf[:n]) != nil {
			continue
		}
		if now.After(nextActivity) {
			s.activity.Store(now.UnixMilli())
			nextActivity = now.Add(time.Second)
		}
		// Pion rewrites SSRC and PT per subscriber; no codec or sample builder here.
		_ = src.Track.WriteRTP(&pkt)
	}
}
func (s *Session) Run(offer string) {
	err := s.run(offer)
	select {
	case <-s.done:
		return
	default:
	}
	if err != nil {
		s.failed()
	}
}
func (s *Session) run(offer string) error {
	if n := strings.Count(offer, "\nm="); (!s.Browser && n != 4) || (s.Browser && (n < 1 || n > 2 || strings.Count(offer, "\nm=audio ") != 1 || strings.Contains(offer, "m=application"))) {
		return errors.New("invalid uplink")
	}
	pc, err := s.api.NewPeerConnection(w.Configuration{})
	if err != nil {
		return err
	}
	defer pc.Close()
	connected := make(chan struct{}, 1)
	lost := make(chan struct{}, 1)
	pc.OnConnectionStateChange(func(state w.PeerConnectionState) {
		switch state {
		case w.PeerConnectionStateConnected:
			select {
			case connected <- struct{}{}:
			default:
			}
		case w.PeerConnectionStateFailed:
			select {
			case lost <- struct{}{}:
			default:
			}
		}
	})
	pc.OnTrack(s.forward)
	if err = pc.SetRemoteDescription(w.SessionDescription{Type: w.SDPTypeOffer, SDP: offer}); err != nil {
		return err
	}
	answer, err := local(pc, false)
	if err != nil {
		return err
	}
	s.signal(answer)
	timeout := time.NewTimer(18 * time.Second)
	defer timeout.Stop()
	select {
	case <-s.done:
		return nil
	case <-timeout.C:
		return errors.New("timeout")
	case <-lost:
		return errors.New("ICE failed")
	case <-connected:
	}
	timeout.Stop()
	active := map[*Source]*w.RTPSender{}
	for {
		select {
		case <-s.done:
			return nil
		case <-lost:
			return errors.New("ICE lost")
		case <-s.changes:
		}
		wanted := *s.outbound.Load()
		changed := false
		for source, sender := range active {
			if !wanted[source] {
				if err = pc.RemoveTrack(sender); err != nil {
					return err
				}
				delete(active, source)
				changed = true
			}
		}
		var added []*Source
		for source := range wanted {
			if active[source] != nil {
				continue
			}
			sender, err := pc.AddTrack(source.Track)
			if err != nil {
				return err
			}
			active[source] = sender
			go reports(sender, source.request)
			changed = true
			added = append(added, source)
		}
		if !changed {
			continue
		}
		d, err := local(pc, true)
		if err != nil {
			return err
		}
		s.signal(d)
		timeout.Reset(12 * time.Second)
		select {
		case <-s.done:
			return nil
		case <-lost:
			return errors.New("ICE lost")
		case <-timeout.C:
			return errors.New("negotiation timeout")
		case data := <-s.answers:
			timeout.Stop()
			if err = pc.SetRemoteDescription(w.SessionDescription{Type: w.SDPTypeAnswer, SDP: data}); err != nil {
				return err
			}
			for _, source := range added {
				source.request(true, 0)
			}
		}
	}
}
