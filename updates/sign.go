//go:build !client && !server

package main

import (
	"crypto/ed25519"
	"encoding/base64"
	"encoding/json"
	"log"
	"os"
	"path/filepath"
	"strings"
)

func must(err error) {
	if err != nil {
		log.Fatal(err)
	}
}
func main() {
	a := os.Args
	if len(a) == 3 && a[1] == "keygen" {
		if strings.TrimSpace(public) != "GENERATE" {
			log.Fatal("key exists")
		}
		pub, key, err := ed25519.GenerateKey(nil)
		must(err)
		f, err := os.OpenFile(a[2], os.O_CREATE|os.O_EXCL|os.O_WRONLY, 0600)
		must(err)
		_, err = f.Write(key)
		must(err)
		must(f.Close())
		must(os.WriteFile("public.key", []byte(base64.StdEncoding.EncodeToString(pub)), 0644))
		return
	}
	if len(a) == 5 && a[1] == "check-linux" {
		data, err := os.ReadFile(a[3])
		must(err)
		r, err := decode(data)
		must(err)
		if r.Version != a[2] {
			log.Fatal("unexpected version")
		}
		must(r.checkLinux(a[4]))
		log.Print("Linux ARM64 verified ", r.Version)
		return
	}
	if len(a) == 5 && a[1] == "sign" {
		key, err := os.ReadFile(a[2])
		must(err)
		if len(key) != 64 {
			log.Fatal("key length")
		}
		r, err := digest(filepath.Join(a[4], bundle))
		must(err)
		r.Version = a[3]
		arm, err := digest(filepath.Join(a[4], armBundle))
		must(err)
		r.Linux = &LinuxArchive{Size: arm.Size, Hash: arm.Hash}
		r.Linux.Signature = base64.StdEncoding.EncodeToString(ed25519.Sign(key, r.Linux.message(r.Version)))
		notes, err := os.ReadFile("../CHANGELOG.md")
		must(err)
		r.Notes = strings.TrimSpace(strings.SplitN(strings.ReplaceAll(string(notes), "\r\n", "\n"), "\n## ", 2)[0])
		if !strings.HasPrefix(r.Notes, "## "+r.Version+"\n") || len(r.Notes) > 5000 {
			log.Fatal("invalid changelog")
		}
		r.Signature = base64.StdEncoding.EncodeToString(ed25519.Sign(key, r.message()))
		data, err := json.MarshalIndent(r, "", "  ")
		must(err)
		must(r.checkLinux(filepath.Join(a[4], armBundle)))
		_, err = decode(data)
		must(err)
		must(os.WriteFile(filepath.Join(a[4], "latest.json"), data, 0644))
		return
	}
	log.Fatal("sign KEY VERSION DIR | check-linux VERSION MANIFEST ARCHIVE | keygen KEY")
}
