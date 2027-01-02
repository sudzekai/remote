package main

import "encoding/json"

type M = map[string]any
type request struct {
	Before, After, Around, Since, Query, Sender string
	Seq                                         int
	Ack                                         bool
	ChatName, VoiceName                         string
	Alerts, ChannelAlerts                       int
	BannerColor                                 int
	Uses                                        int
	Public                                      []byte
	Epoch                                       string
	Boxes                                       map[string][]byte
	Automatic                                   bool
	Access, Refresh                             string
	Type, SDP, Session                          string
	Reply                                       string
	Rotation                                    rotation
	Live, Stills                                []string
	Video                                       videoLimits
	Deaf                                        bool
	Storage                                     storageLimits
	Files                                       []string
	Mode, Code, Feature                         string
	Seconds                                     int64
	Color                                       int
	Server, ServerID                            string

	Op, Login, Password, Name, Text, Target string
	Value                                   bool
}

func wire(m M) []byte { b, _ := json.Marshal(m); return append(b, '\n') }
