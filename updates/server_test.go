//go:build server && !client

package main

import (
	"crypto/ed25519"
	"encoding/base64"
	"encoding/json"
	"net/http/httptest"
	"os"
	"path/filepath"
	"strings"
	"testing"
)

func TestHistory(t *testing.T) {
	list, err := changes([]byte("## 2.7.7\n### Кто говорит\n- item\n## 2.7.6\n- old"))
	if err != nil || len(list) != 2 || list[0].Title != "Кто говорит" || list[1].Title != "" {
		t.Fatal("release titles", err)
	}
	for _, s := range []string{"", "## 1.0.0", "## invalid\n- a", "## 1.0.0\n- text\n## 2.0.0\n- later", "## 1.0.0\n- a\n## 1.0.0\n- b"} {
		if _, e := changes([]byte(s)); e == nil {
			t.Fatal(s)
		}
	}
}
func TestSite(t *testing.T) {
	key := public
	defer func() { public = key }()
	pub, priv, e := ed25519.GenerateKey(nil)
	if e != nil {
		t.Fatal(e)
	}
	public = base64.StdEncoding.EncodeToString(pub)
	root := t.TempDir()
	v := "2.7.5"
	dir := filepath.Join(root, v)
	if e = os.Mkdir(dir, 0700); e != nil {
		t.Fatal(e)
	}
	write := func(name, data string) {
		if err := os.WriteFile(filepath.Join(dir, name), []byte(data), 0600); err != nil {
			t.Fatal(err)
		}
	}
	write(bundle, "archive")
	write(armBundle, "linux")
	signed, e := digest(filepath.Join(dir, bundle))
	if e != nil {
		t.Fatal(e)
	}
	signed.Version = v
	arm, err := digest(filepath.Join(dir, armBundle))
	if err != nil {
		t.Fatal(err)
	}
	signed.Linux = &LinuxArchive{Size: arm.Size, Hash: arm.Hash}
	signed.Linux.Signature = base64.StdEncoding.EncodeToString(ed25519.Sign(priv, signed.Linux.message(v)))
	signed.Notes = "## " + v + "\n\n- <img src=x>"
	write("CHANGELOG.md", signed.Notes+"\n\n## 1.0.0\n- start")
	signed.Signature = base64.StdEncoding.EncodeToString(ed25519.Sign(priv, signed.message()))
	raw, _ := json.Marshal(signed)
	write("latest.json", string(raw))
	old := filepath.Join(root, "1.0.0")
	if err := os.Mkdir(old, 0700); err != nil {
		t.Fatal(err)
	}
	for file, data := range map[string]string{bundle: "legacy", bundle + ".modified": "", armBundle: ""} {
		if err := os.WriteFile(filepath.Join(old, file), []byte(data), 0600); err != nil {
			t.Fatal(err)
		}
	}
	h, e := serveUpdates(root, v)
	if e != nil {
		t.Fatal(e)
	}
	for path, status := range map[string]int{
		api + "windows-x64/1.0.0": 200, api + "linux-arm64/1.0.0": 404,
		"/": 200, "/static/remote.svg": 200, api + "latest": 200, api + "versions": 200, api + "windows-x64/" + v: 206, api + "linux-arm64/" + v: 200, api + "linux-arm64/3.0.0": 404, api + "windows-x64/invalid": 404, api + "other/" + v: 404, "/static/index.html": 404, "/api/updates/v1/": 404} {
		r := httptest.NewRequest("GET", path, nil)
		if status == 206 {
			r.Header.Set("Range", "bytes=0-2")
		}
		w := httptest.NewRecorder()
		h.ServeHTTP(w, r)
		if path == "/" || path == api+"versions" {
			body := w.Body.String()
			if !strings.Contains(body, api+"windows-x64/1.0.0") || strings.Contains(body, api+"linux-arm64/1.0.0") {
				t.Fatal("archive links", path)
			}
			if path == "/" && !strings.Contains(body, "Изменённый архив клиента") {
				t.Fatal("missing archive notice")
			}
		}
		if path == api+"windows-x64/1.0.0" && w.Body.String() != "legacy" {
			t.Fatal("wrong version")
		}
		if w.Code != status || status == 206 && w.Body.String() != "arc" || path == "/" && strings.Contains(w.Body.String(), "<img src=x>") {
			t.Fatal(path, w.Code)
		}
	}
	w := httptest.NewRecorder()
	h.ServeHTTP(w, httptest.NewRequest("POST", api+"latest", nil))
	if w.Code != 405 {
		t.Fatal("unexpected write endpoint")
	}
	write(armBundle, "other")
	if _, e := serveUpdates(root, v); e == nil {
		t.Fatal("modified Linux archive")
	}
	write(armBundle, "linux")
	wrong := signed
	wrong.Version = "2.7.6"
	if wrong.checkLinux(filepath.Join(dir, armBundle)) == nil {
		t.Fatal("wrong Linux version")
	}
	wrong = signed
	wrong.Linux = nil
	if wrong.checkLinux(filepath.Join(dir, armBundle)) == nil {
		t.Fatal("unsigned Linux archive")
	}
	write(bundle, "modified")
	if _, e := serveUpdates(root, v); e == nil {
		t.Fatal("modified file")
	}
}
