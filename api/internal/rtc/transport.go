package rtc

import (
	"errors"
	"net"
	"time"

	"github.com/pion/ice/v4"
	"github.com/pion/interceptor"
	"github.com/pion/rtcp"
	w "github.com/pion/webrtc/v4"
)

const Kinds = "ASVC"

func Video(k byte) bool { return k == 'V' || k == 'C' }
func codec(k byte) w.RTPCodecCapability {
	if Video(k) {
		return w.RTPCodecCapability{MimeType: w.MimeTypeH264, ClockRate: 90000, SDPFmtpLine: "level-asymmetry-allowed=1;packetization-mode=1;profile-level-id=42e033", RTCPFeedback: []w.RTCPFeedback{{Type: "nack", Parameter: "pli"}}}
	}
	return w.RTPCodecCapability{MimeType: w.MimeTypeOpus, ClockRate: 48000, Channels: 2, SDPFmtpLine: "minptime=10;useinbandfec=1"}
}

// One ICE-lite UDP listener for the entire server. No STUN or TURN dependency.
func API(mux ice.UDPMux, publicIP string, loopback bool) (*w.API, error) {
	var se w.SettingEngine
	se.SetNetworkTypes([]w.NetworkType{w.NetworkTypeUDP4})
	se.SetICEMulticastDNSMode(ice.MulticastDNSModeDisabled)
	se.SetIncludeLoopbackCandidate(loopback)
	se.SetICETimeouts(6*time.Second, 16*time.Second, 2*time.Second)
	if mux != nil {
		se.SetLite(true)
		se.SetICEUDPMux(mux)
		if publicIP != "" {
			if net.ParseIP(publicIP).To4() == nil {
				return nil, errors.New("invalid rtc-public-ip")
			}
			if err := se.SetICEAddressRewriteRules(w.ICEAddressRewriteRule{External: []string{publicIP}, AsCandidateType: w.ICECandidateTypeHost, Mode: w.ICEAddressRewriteAppend}); err != nil {
				return nil, err
			}
		}
	}
	var m w.MediaEngine
	if err := m.RegisterCodec(w.RTPCodecParameters{RTPCodecCapability: codec('A'), PayloadType: 111}, w.RTPCodecTypeAudio); err != nil {
		return nil, err
	}
	if err := m.RegisterCodec(w.RTPCodecParameters{RTPCodecCapability: codec('V'), PayloadType: 102}, w.RTPCodecTypeVideo); err != nil {
		return nil, err
	}
	var r interceptor.Registry
	if err := w.ConfigureRTCPReports(&r); err != nil {
		return nil, err
	}
	return w.NewAPI(w.WithSettingEngine(se), w.WithMediaEngine(&m), w.WithInterceptorRegistry(&r)), nil
}

func local(pc *w.PeerConnection, offer bool) (w.SessionDescription, error) {
	var d w.SessionDescription
	var err error
	if offer {
		d, err = pc.CreateOffer(nil)
	} else {
		d, err = pc.CreateAnswer(nil)
	}
	if err != nil {
		return d, err
	}
	ready := w.GatheringCompletePromise(pc)
	if err = pc.SetLocalDescription(d); err != nil {
		return d, err
	}
	select {
	case <-ready:
	case <-time.After(5 * time.Second):
		return d, errors.New("ICE gathering timeout")
	}
	if pc.LocalDescription() == nil {
		return d, errors.New("no SDP")
	}
	return *pc.LocalDescription(), nil
}

// Drain RTCP for each sender. Never inspect media payloads for adaptation.
func reports(sender *w.RTPSender, notify func(bool, uint8)) {
	for {
		packets, _, err := sender.ReadRTCP()
		if err != nil {
			return
		}
		for _, p := range packets {
			switch msg := p.(type) {
			case *rtcp.PictureLossIndication, *rtcp.FullIntraRequest:
				notify(true, 0)
			case *rtcp.ReceiverReport:
				for _, r := range msg.Reports {
					notify(false, r.FractionLost)
				}
			}
		}
	}
}
