package main

import (
	"fmt"
	"remote/internal/rtc"
	"testing"
)

func BenchmarkSubscriptions(b *testing.B) {
	s := &space{online: make(map[string]*peer)}
	viewer := &peer{space: s, voice: true, live: map[string]bool{}}
	for i := 0; i < 64; i++ {
		id := fmt.Sprintf("user%d", i)
		session, err := rtc.NewSession(nil, id, nil, nil, nil)
		if err != nil {
			b.Fatal(err)
		}
		defer session.Close()
		s.online[id] = &peer{id: id, space: s, voice: true, screen: true, camera: true, media: session}
		viewer.live["V"+id] = true
		viewer.live["C"+id] = true
	}
	b.ReportAllocs()
	b.ResetTimer()
	b.RunParallel(func(pb *testing.PB) {
		for pb.Next() {
			if len(viewer.subscriptions()) != 256 {
				b.Error("missing subscriptions")
				return
			}
		}
	})
}
