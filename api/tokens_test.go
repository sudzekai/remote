package main

import (
	"encoding/json"
	w "github.com/pion/webrtc/v4"
	"net"
	"net/http"
	"net/http/httptest"
	"net/url"
	"os"
	"os/exec"
	"path/filepath"
	"remote/internal/rtc"
	"strings"
	"testing"
)

func TestSessionRotation(t *testing.T) {
	s := testSpace(t)
	first, ok := s.issue("user", "", false)
	if !ok {
		t.Fatal("issue")
	}
	if _, ok = s.access("user", first.Access, true); ok {
		t.Fatal("wrong client")
	}
	h, e := openStore("sqlite", "test.db")
	if e != nil {
		t.Fatal(e)
	}
	defer h.sql.Close()
	s = h.resolve("")
	if _, ok = s.access("user", first.Access, false); !ok {
		t.Fatal("restart")
	}
	g := s.db.Users["user"].Grants[tokenID(first.Access)]
	g.Until = 0
	s.db.Users["user"].Grants[tokenID(first.Access)] = g
	if _, ok = s.access("user", first.Access, false); ok {
		t.Fatal("expired")
	}
	second, ok := s.issue("user", first.Refresh, false)
	if !ok || first.Refresh == second.Refresh || first.Access == second.Access {
		t.Fatal("rotation")
	}
	if _, ok = s.issue("user", first.Refresh, false); ok {
		t.Fatal("replay")
	}
	if _, ok = s.access("user", second.Access, false); ok {
		t.Fatal("replay not revoked")
	}
	if _, ok = s.issue("user", second.Refresh, false); ok {
		t.Fatal("revoked refresh")
	}
}
func TestSessionManagement(t *testing.T) {
	s := testSpace(t)
	s.mu.Lock()
	defer s.mu.Unlock()
	a, _ := s.issue("user", "", false)
	b, _ := s.issue("user", "", true)
	p := &peer{id: "user", space: s, sid: tokenID(a.Access), out: make(chan []byte, 20)}
	s.online[p.id] = p
	p.sessionAction(request{Op: "sessions"})
	var rows struct{ Items []M }
	data := <-p.out
	if json.Unmarshal(data, &rows) != nil || len(rows.Items) != 2 || strings.Contains(string(data), a.Refresh) {
		t.Fatal("session list")
	}
	p.sessionAction(request{Op: "revoke", Target: tokenID(b.Access)})
	if _, ok := s.issue("user", b.Refresh, true); ok || !p.validGrant() {
		t.Fatal("targeted revoke")
	}
	p.sessionAction(request{Op: "logout"})
	if p.validGrant() {
		t.Fatal("logout")
	}
	a, _ = s.issue("user", "", false)
	p.sid = tokenID(a.Access)
	s.issue("user", "", true)
	p.password(request{Text: "previous", Password: "changed!"})
	if len(s.db.Users[p.id].Grants) != 0 {
		t.Fatal("password change")
	}
	delete(s.online, p.id)
	s.issue("user", "", true)
	owner := &peer{id: *admin, space: s}
	if !owner.manageMember(request{Op: "ban", Target: p.id}) || len(s.db.Users[p.id].Grants) != 0 {
		t.Fatal("ban")
	}
}

func TestLoopbackClient(t *testing.T) {
	exe, script := os.Getenv("REMOTE_UI_TEST"), os.Getenv("REMOTE_BROWSER_TEST")
	if exe == "" && script == "" {
		t.Skip("optional Windows or browser client")
	}
	s := testSpace(t)
	h := testCatalog(s)
	socket, err := net.ListenPacket("udp4", "0.0.0.0:0")
	if err != nil {
		t.Fatal(err)
	}
	udp := w.NewICEUDPMux(nil, socket)
	defer udp.Close()
	h.mediaAPI, err = rtc.API(udp, "", true)
	if err != nil {
		t.Fatal(err)
	}
	mux := http.NewServeMux()
	h.webRoutes(mux)
	mux.HandleFunc("/room", h.room)
	srv := httptest.NewTLSServer(mux)
	defer srv.Close()
	address, _ := url.Parse(srv.URL)
	if exe != "" {
		cert := filepath.Join(t.TempDir(), "local.der")
		if err := os.WriteFile(cert, srv.Certificate().Raw, 0600); err != nil {
			t.Fatal(err)
		}
		cmd := exec.Command(exe)
		cmd.Env = append(os.Environ(), "REMOTE_TEST_PORT="+address.Port(), "REMOTE_TEST_CERT="+cert)
		if out, e := cmd.CombinedOutput(); e != nil {
			t.Fatalf("Windows %v %s", e, out)
		}
	}
	if script != "" {
		if out, e := exec.Command("node", script, srv.URL+"/web/", *admin).CombinedOutput(); e != nil {
			t.Fatalf("Browser %v %s", e, out)
		}
	}
	s.mu.Lock()
	defer s.mu.Unlock()
	if len(s.db.Users["user"].Grants) != 0 {
		t.Fatal("grant remains after logout")
	}
}
