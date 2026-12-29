// The only local interface is the pair of anonymous pipes owned by Remote.exe.
// Each packet starts with a big-endian size. No media goes through JSON.
package main

import (
	"bufio"
	"encoding/binary"
	"encoding/json"
	w "github.com/pion/webrtc/v4"
	"io"
	"os"
	"remote/internal/rtc"
	"sync"
)

var out = bufio.NewWriterSize(os.Stdout, 32768)
var mu sync.Mutex

func write(prefix string, data []byte) {
	mu.Lock()
	defer mu.Unlock()
	var hdr [4]byte
	binary.BigEndian.PutUint32(hdr[:], uint32(len(prefix)+len(data)))
	out.Write(hdr[:])
	out.WriteString(prefix)
	out.Write(data)
	if out.Flush() != nil {
		os.Exit(1)
	}
}
func control(v any) { b, _ := json.Marshal(v); write("J", b) }
func main() {
	api, err := rtc.API(nil, "", false)
	if err != nil {
		os.Exit(1)
	}
	c, err := rtc.NewClient(api, func(id string, b []byte) { write(id[1:]+"|"+id[:1], b) },
		func(state string) { control(map[string]any{"state": state}) },
		func(k byte, key bool, loss uint8) {
			control(map[string]any{"kind": string(k), "key": key, "loss": loss})
		})
	if err != nil {
		os.Exit(1)
	}
	defer c.Close()
	offer, err := c.Offer()
	if err != nil {
		os.Exit(1)
	}
	control(offer)
	in := bufio.NewReaderSize(os.Stdin, 32768)
	var buf []byte
	for {
		var hdr [4]byte
		if _, err = io.ReadFull(in, hdr[:]); err != nil {
			return
		}
		n := binary.BigEndian.Uint32(hdr[:])
		if n < 2 || n > 4<<20 {
			return
		}
		if cap(buf) < int(n) {
			buf = make([]byte, n)
		}
		b := buf[:n]
		if _, err = io.ReadFull(in, b); err != nil {
			return
		}
		if b[0] == 'J' {
			var d w.SessionDescription
			if json.Unmarshal(b[1:], &d) != nil {
				return
			}
			answer, err := c.Remote(d)
			if err != nil {
				return
			}
			if answer != nil {
				control(answer)
			}
		} else if c.Send(b[0], b[1:]) != nil {
			control(map[string]any{"kind": string(b[0]), "loss": 255})
		}
	}
}
