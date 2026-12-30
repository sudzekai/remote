package rtc

import (
	"errors"
	"strings"
	"sync/atomic"
	"time"

	"github.com/pion/rtcp"
	"github.com/pion/rtp/codecs"
	w "github.com/pion/webrtc/v4"
	"github.com/pion/webrtc/v4/pkg/media"
	"github.com/pion/webrtc/v4/pkg/media/samplebuilder"
)

// Client is linked only into the local Windows transport helper.
type Client struct {
	pc      *w.PeerConnection
	tracks  map[byte]*w.TrackLocalStaticSample
	receive func(string, []byte)
	ready   atomic.Bool
	last    [256]time.Time
}

func NewClient(api *w.API, receive func(string, []byte), state func(string), feedback func(byte, bool, uint8)) (*Client, error) {
	pc, err := api.NewPeerConnection(w.Configuration{})
	if err != nil {
		return nil, err
	}
	c := &Client{pc: pc, tracks: map[byte]*w.TrackLocalStaticSample{}, receive: receive}
	pc.OnTrack(c.read)
	pc.OnConnectionStateChange(func(s w.PeerConnectionState) {
		c.ready.Store(s == w.PeerConnectionStateConnected)
		state(s.String())
	})
	for _, k := range []byte(Kinds) {
		track, err := w.NewTrackLocalStaticSample(codec(k), string(k), "publish")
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
		var last uint16
		first := true
		for {
			p, _, e := t.ReadRTP()
			if e != nil {
				return
			}
			if !first && int16(p.SequenceNumber-last) <= 0 {
				continue
			}
			last = p.SequenceNumber
			first = false
			c.receive(id, p.Payload)
		}
	}
	builder := samplebuilder.New(2048, &codecs.H264Packet{}, 90000, samplebuilder.WithMaxTimeDelay(95*time.Millisecond))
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
			if len(sample.Data) > 0 && len(sample.Data) < 4<<20 {
				c.receive(id, sample.Data)
			}
		}
	}
}
