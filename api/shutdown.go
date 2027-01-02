package main

import (
	"context"
	"net"
	"net/http"
	"sync"
	"time"
)

// HTTP shutdown does not wait for hijacked connections.
type connectionSet struct {
	mu     sync.Mutex
	closed bool
	live   map[net.Conn]struct{}
	wg     sync.WaitGroup
}

func (s *connectionSet) add(c net.Conn) bool {
	s.mu.Lock()
	defer s.mu.Unlock()
	if s.closed {
		return false
	}
	if s.live == nil {
		s.live = map[net.Conn]struct{}{}
	}
	s.live[c] = struct{}{}
	s.wg.Add(1)
	return true
}
func (s *connectionSet) done(c net.Conn) {
	s.mu.Lock()
	delete(s.live, c)
	s.mu.Unlock()
	s.wg.Done()
}
func (s *connectionSet) stop() {
	s.mu.Lock()
	s.closed = true
	for c := range s.live {
		c.Close()
	}
	s.mu.Unlock()
	s.wg.Wait()
}

func (h *catalog) serve(ctx context.Context, server *http.Server) error {
	maintenance, cancel := context.WithCancel(ctx)
	defer cancel()
	var workers sync.WaitGroup
	workers.Go(func() { h.expire(maintenance.Done()) })
	workers.Go(func() { h.idleLoop(maintenance.Done()) })
	result := make(chan error, 1)
	go func() { result <- server.ListenAndServe() }()
	var err error
	select {
	case <-ctx.Done():
	case err = <-result:
	}
	cancel()
	deadline, finish := context.WithTimeout(context.Background(), 15*time.Second)
	defer finish()
	drained := make(chan struct{})
	go func() {
		defer close(drained)
		h.upgrades.stop()
		workers.Wait()
		h.mu.RLock()
		defer h.mu.RUnlock()
		for _, s := range h.rooms {
			s.mu.Lock()
			s.trackCalls(time.Now(), true)
			s.mu.Unlock()
		}
	}()
	if e := server.Shutdown(deadline); e != nil {
		server.Close()
		return e
	}
	select {
	case <-drained:
		return err
	case <-deadline.Done():
		return deadline.Err()
	}
}
