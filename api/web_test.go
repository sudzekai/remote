package main

import (
	"net/http"
	"net/http/httptest"
	"strings"
	"testing"
	"time"

	"github.com/gorilla/websocket"
)

func TestWebSession(t *testing.T) {
	h := unifiedFixture(t)
	s := h.resolve("")
	target := s.db.Users["sudzekai"]
	target.Admin = false
	s.db.Users["sudzekai"] = target
	if !s.isAdmin("user") {
		t.Fatal("missing test moderator")
	}
	mux := http.NewServeMux()
	h.webRoutes(mux)
	server := httptest.NewTLSServer(mux)
	defer server.Close()
	client := server.Client()
	var cookie *http.Cookie
	call := func(method, origin string, want int) *http.Response {
		t.Helper()
		req, _ := http.NewRequest(method, server.URL+"/web/session", strings.NewReader(`{"op":"login","login":"user","password":"previous"}`))
		if cookie != nil {
			req.AddCookie(cookie)
		}
		req.Header.Set("Origin", origin)
		res, err := client.Do(req)
		if err != nil {
			t.Fatal(err)
		}
		res.Body.Close()
		if res.StatusCode != want {
			t.Fatalf("%s status %d, want %d", method, res.StatusCode, want)
		}
		return res
	}
	call("POST", "https://elsewhere.invalid", 403)
	call("PUT", server.URL, 401)
	res := call("POST", server.URL, 204)
	cookie = res.Cookies()[0]
	if !cookie.Secure || !cookie.HttpOnly || cookie.SameSite != http.SameSiteStrictMode || cookie.Path != "/web/" || cookie.MaxAge <= 0 || strings.Contains(cookie.Value, "previous") {
		t.Fatal("session cookie")
	}
	call("PUT", server.URL, 204)
	d := websocket.Dialer{TLSClientConfig: client.Transport.(*http.Transport).TLSClientConfig}
	headers := http.Header{"Origin": []string{server.URL}, "Cookie": []string{cookie.Name + "=" + cookie.Value}}
	c, _, e := d.Dial("wss"+server.URL[5:]+"/web/socket", headers)
	if e != nil {
		t.Fatal(e)
	}
	defer c.Close()
	c.SetReadDeadline(time.Now().Add(4 * time.Second))
	var m M
	if c.ReadJSON(&m) != nil || m["op"] != "welcome" || m["id"] != "user" {
		t.Fatal("welcome")
	}
	c.WriteJSON(M{"serverId": s.id, "op": "view"})
	c.WriteJSON(M{"serverId": s.id, "op": "voice", "value": true})
	c.WriteJSON(M{"serverId": s.id, "op": "share", "value": true})
	for _, op := range []string{"role", "ban", "kick", "style"} {
		c.WriteJSON(M{"serverId": s.id, "op": op, "target": "sudzekai", "value": true, "name": "Changed"})
	}
	c.WriteJSON(M{"serverId": s.id, "op": "chat", "text": "browser"})
	for {
		var next M
		if e := c.ReadJSON(&next); e != nil {
			t.Fatal(e)
		}
		if next["op"] == "bans" {
			t.Fatal("admin response")
		}
		if next["op"] == "chat" {
			break
		}
	}
	s.mu.Lock()
	blocked := !s.online["user"].voice && !s.online["user"].screen && !s.db.Users["sudzekai"].Banned && !s.db.Users["sudzekai"].Left && !s.db.Users["sudzekai"].Admin && s.db.Name == "Room"
	s.mu.Unlock()
	if !blocked {
		t.Fatal("unprotected call or admin privileges")
	}
	call("DELETE", server.URL, 204)
	call("PUT", server.URL, 401)
	if _, _, e = c.ReadMessage(); e == nil {
		t.Fatal("socket survived logout")
	}
}
