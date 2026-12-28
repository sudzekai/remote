//go:build client

package main

import (
	"archive/zip"
	"crypto/ed25519"
	"encoding/base64"
	"encoding/json"
	"errors"
	"io"
	"net/http"
	"os"
	"path/filepath"
	"strings"
	"testing"
)

func TestPreserve(t *testing.T) {
	for _, fail := range []bool{false, true} {
		root, stage, backup := t.TempDir(), t.TempDir(), t.TempDir()
		write := func(d, p, s string) {
			if err := os.WriteFile(filepath.Join(d, p), []byte(s), 0600); err != nil {
				t.Fatal(err)
			}
		}
		os.Mkdir(filepath.Join(root, "Data"), 0700)
		write(root, "Data/Remote.ini", "preferences")
		write(root, "Data/Accounts.ini", "identity")
		write(root, "Remote.exe", "old")
		write(stage, "Remote.exe", "new")
		write(stage, "RemoteUpdate.exe", "helper")
		err := replace(root, stage, backup, func() error {
			if fail {
				return errors.New("launch failed")
			}
			return nil
		})
		if (err != nil) != fail {
			t.Fatal(err)
		}
		want := "new"
		if fail {
			want = "old"
		}
		for p, text := range map[string]string{"Data/Remote.ini": "preferences", "Data/Accounts.ini": "identity", "Remote.exe": want} {
			b, e := os.ReadFile(filepath.Join(root, p))
			if e != nil || string(b) != text {
				t.Fatal(p, e)
			}
		}
	}
}
func TestRejectData(t *testing.T) {
	for _, s := range []string{"Data/Remote.ini", "data/Accounts.ini", "../Remote.exe"} {
		f, _ := os.CreateTemp(t.TempDir(), "*.zip")
		w := zip.NewWriter(f)
		for _, p := range []string{"Remote.exe", "RemoteUpdate.exe", s} {
			z, _ := w.Create("Remote-Windows-x64/" + p)
			z.Write([]byte("test"))
		}
		w.Close()
		f.Close()
		if unpack(f.Name(), t.TempDir()) == nil {
			t.Fatal(s)
		}
	}
}
func TestVersions(t *testing.T) {
	if !newer("1.10.0", "1.9.9") || newer("1.1.0", "1.1.0") || newer("1.0.0", "2.0.0") || newer("../x", "1.0.0") {
		t.Fatal("version")
	}
	if _, err := decode([]byte("{\"version\":\"1.0.0\",\"size\":1}")); err == nil {
		t.Fatal("unsigned")
	}
}

type mockDistribution struct {
	paths    []string
	manifest string
}

func (m *mockDistribution) RoundTrip(req *http.Request) (*http.Response, error) {
	m.paths = append(m.paths, req.URL.String())
	body := m.manifest
	switch req.URL.String() {
	case "https://remote.sudzekai.ru/api/updates/v1/latest":
	case "https://remote.sudzekai.ru/api/updates/v1/windows-x64/2.7.5":
		body = "archive"
	default:
		return nil, errors.New("unexpected url")
	}
	return &http.Response{Header: make(http.Header), StatusCode: 200, Body: io.NopCloser(strings.NewReader(body))}, nil
}

func TestUpdateService(t *testing.T) {
	t.Chdir(t.TempDir())
	old, key := client.Transport, public
	defer func() { client.Transport = old; public = key }()
	pub, priv, err := ed25519.GenerateKey(nil)
	if err != nil {
		t.Fatal(err)
	}
	public = base64.StdEncoding.EncodeToString(pub)
	if err = os.WriteFile("original", []byte("archive"), 0600); err != nil {
		t.Fatal(err)
	}
	signed, err := digest("original")
	if err != nil {
		t.Fatal(err)
	}
	signed.Version = "2.7.5"
	signed.Signature = base64.StdEncoding.EncodeToString(ed25519.Sign(priv, signed.message()))
	raw, _ := json.Marshal(signed)
	mock := &mockDistribution{manifest: string(raw)}
	client.Transport = mock
	if err = run([]string{"RemoteUpdate", "prepare", "2.7.3", "2.7.5"}); err != nil || len(mock.paths) != 2 {
		t.Fatal(mock.paths, err)
	}
	if signed.check(bundle) != nil {
		t.Fatal("archive")
	}
	for _, bad := range []string{"{}", strings.Repeat("x", 8193), strings.Replace(string(raw), "2.7.5", "2.7.6", 1)} {
		mock.manifest = bad
		if _, err = latest(); err == nil {
			t.Fatal("accepted invalid manifest")
		}
	}
	if client.CheckRedirect(nil, nil) == nil {
		t.Fatal("redirect")
	}
}
