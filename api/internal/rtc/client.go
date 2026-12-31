package rtc

import (
	"errors"
	"strings"
	"sync/atomic"
	"time"

	"github.com/pion/rtcp"
	"github.com/pion/rtp"
	w "github.com/pion/webrtc/v4"
	"github.com/pion/webrtc/v4/pkg/media"
	"github.com/pion/webrtc/v4/pkg/media/samplebuilder"
)

// Client is linked only into the local Windows transport helper.
type Client struct {
	group   *Group
	pc      *w.PeerConnection
	tracks  map[byte]*w.TrackLocalStaticSample
	receive func(string, []byte)
	ready   atomic.Bool
	last    [256]time.Time
}

func NewClient(group *Group, api *w.API, receive func(string, []byte), state func(string), feedback func(byte, bool, uint8)) (*Client, error) {
	pc, err := api.NewPeerConnection(w.Configuration{})
	if err != nil {
		return nil, err
	}
	c := &Client{group: group, pc: pc, tracks: map[byte]*w.TrackLocalStaticSample{}, receive: receive}
	pc.OnTrack(c.read)
	pc.OnConnectionStateChange(func(s w.PeerConnectionState) {
		c.ready.Store(s == w.PeerConnectionStateConnected)
		state(s.String())
	})
	for _, k := range []byte(Kinds) {
		track, err := w.NewTrackLocalStaticSample(codec(k), string(k), "publish", w.WithPayloader(func(w.RTPCodecCapability) (rtp.Payloader, error) { return fragments{}, nil }))
		if err != nil {
			pc.Close()
			return nil, err
		}
		tx, err := pc.AddTransceiverFromTrack(track, w.RTPTransceiverInit{Direction: w.RTPTransceiverDirectionSendonly})
		if err != nil {
			pc.Close()
			return nil, err
		}
		c.tracks[k] = track
		go reports(tx.Sender(), func(key bool, loss uint8) {
			if Video(k) {
				feedback(k, key, loss)
			}
		})
	}
	return c, nil
}
func (c *Client) Close()                               { c.pc.Close() }
func (c *Client) Offer() (w.SessionDescription, error) { return local(c.pc, true) }
func (c *Client) Remote(desc w.SessionDescription) (*w.SessionDescription, error) {
	if !strings.Contains(desc.SDP, "a=ice-lite") {
		return nil, errors.New("expected SFU")
	}
	if err := c.pc.SetRemoteDescription(desc); err != nil {
		return nil, err
	}
	if desc.Type == w.SDPTypeOffer {
		d, err := local(c.pc, false)
		return &d, err
	}
	return nil, nil
}
func (c *Client) Send(k byte, b []byte) error {
	if !c.ready.Load() || c.tracks[k] == nil || len(b) == 0 {
		return nil
	}
	b = c.group.seal(k, b)
	if len(b) == 0 {
		return nil
	}
	dur := 20 * time.Millisecond
	if Video(k) {
		now := time.Now()
		dur = now.Sub(c.last[k])
		if dur > time.Second || dur < time.Millisecond {
			dur = 16 * time.Millisecond
		}
		c.last[k] = now
	}
	return c.tracks[k].WriteSample(media.Sample{Data: b, Duration: dur})
}
func (c *Client) read(t *w.TrackRemote, _ *w.RTPReceiver) {
	id := t.ID()
	if len(id) < 2 || len(id) > 33 || !strings.ContainsRune(Kinds, rune(id[0])) || strings.ContainsAny(id, "|\r\n") {
		return
	}
	if !Video(id[0]) {
		// Deliver completed Opus packets immediately, even during silence.
		var frame []byte
		var next uint16
		for {
			p, _, e := t.ReadRTP()
			if e != nil {
				return
			}
			data, err := (fragments{}).Unmarshal(p.Payload)
			if err != nil {
				frame = nil
				continue
			}
			if p.Payload[0] == 1 {
				frame = data
			} else if frame != nil && next == p.SequenceNumber && len(frame)+len(data) <= 8192 {
				frame = append(frame, data...)
			} else {
				frame = nil
			}
			next = p.SequenceNumber + 1
			if p.Marker {
				if plain := c.group.open(id, frame); len(plain) > 0 {
					c.receive(id, plain)
				}
				frame = nil
			}
		}
	}
	builder := samplebuilder.New(4096, fragments{}, 90000, samplebuilder.WithMaxTimeDelay(95*time.Millisecond))
	var lastPLI time.Time
	for {
		p, _, e := t.ReadRTP()
		if e != nil {
			return
		}
		builder.Push(p)
		for sample := builder.Pop(); sample != nil; sample = builder.Pop() {
			if sample.PrevDroppedPackets > 0 && time.Since(lastPLI) >= 600*time.Millisecond {
				lastPLI = time.Now()
				_ = c.pc.WriteRTCP([]rtcp.Packet{&rtcp.PictureLossIndication{MediaSSRC: uint32(t.SSRC())}})
			}
			if len(sample.Data) < (4<<20)+24 {
				if plain := c.group.open(id, sample.Data); len(plain) > 0 {
					c.receive(id, plain)
				}
			}
		}
	}
}

// Encrypted frames have no parseable NAL units. Preserve RTP timing,
// marker bits and RTCP feedback, with one public byte marking the start.
type fragments struct{}

func (fragments) Payload(mtu uint16, data []byte) [][]byte {
	if mtu < 2 {
		return nil
	}
	var parts [][]byte
	for len(data) > 0 {
		n := min(int(mtu)-1, len(data))
		part := make([]byte, n+1)
		if len(parts) == 0 {
			part[0] = 1
		}
		copy(part[1:], data[:n])
		parts = append(parts, part)
		data = data[n:]
	}
	return parts
}
func (fragments) IsPartitionHead(p []byte) bool              { return len(p) > 1 && p[0] == 1 }
func (fragments) IsPartitionTail(marker bool, _ []byte) bool { return marker }
func (fragments) Unmarshal(p []byte) ([]byte, error) {
	if len(p) < 2 || p[0] > 1 {
		return nil, errors.New("invalid media fragment")
	}
	return p[1:], nil
}
