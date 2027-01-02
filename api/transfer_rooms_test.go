package main

import (
	"fmt"
	"net/http"
	"net/http/httptest"
	"net/url"
	"os"
	"os/exec"
	"path/filepath"
	"testing"
	"time"
)

func TestUploadAcrossRooms(t *testing.T) {
	exe := os.Getenv("REMOTE_UI_TEST")
	if exe == "" {
		t.Skip("requires Qt fixture")
	}
	for _, limit := range []int{8, 1} {
		t.Run(fmt.Sprintf("other-%d", limit), func(t *testing.T) {
			h := unifiedFixture(t)
			h.resolve("").db.Policy.Storage = storageLimits{8, 16, 7, 150}
			h.resolve("Other").db.Policy.Storage = storageLimits{limit, 16, 7, 150}
			mux := http.NewServeMux()
			h.webRoutes(mux)
			mux.HandleFunc("/room", h.room)
			srv := httptest.NewTLSServer(http.HandlerFunc(func(w http.ResponseWriter, r *http.Request) {
				if r.Method == "PUT" && r.Header.Get("X-Upload-Offset") == "2097152" {
					time.Sleep(240 * time.Millisecond)
				}
				mux.ServeHTTP(w, r)
			}))
			defer srv.Close()
			addr, _ := url.Parse(srv.URL)
			cert := filepath.Join(t.TempDir(), "local.der")
			if err := os.WriteFile(cert, srv.Certificate().Raw, 0600); err != nil {
				t.Fatal(err)
			}
			cmd := exec.Command(exe, "--transfer")
			cmd.Env = append(os.Environ(), "REMOTE_TEST_PORT="+addr.Port(), "REMOTE_TEST_CERT="+cert)
			out, err := cmd.CombinedOutput()
			t.Logf("Qt output: %s", out)
			if err != nil {
				t.Fatal(err)
			}
		})
	}
}
