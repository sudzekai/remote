//go:build server && !client

package main

import (
	"bytes"
	"embed"
	"encoding/json"
	"errors"
	"flag"
	"fmt"
	"html/template"
	"io/fs"
	"log"
	"net/http"
	"os"
	"path/filepath"
	"strings"
	"time"
)

//go:embed site/*
var assets embed.FS

const armBundle = "Remote-Linux-arm64.tar.gz"
const api = "/api/updates/v1/"

type download struct {
	URL      string `json:"url"`
	Size     int64  `json:"size"`
	Modified bool   `json:"modified"`
}

type change struct {
	Title   string    `json:"title,omitempty"`
	Windows *download `json:"windows,omitempty"`
	Linux   *download `json:"linux,omitempty"`
	Version string    `json:"version"`
	Notes   []string  `json:"notes"`
}
type pageData struct {
	Version, WindowsSize, LinuxSize string
	Versions                        []change
}

func changes(data []byte) ([]change, error) {
	list := []change{}
	for _, line := range strings.Split(string(data), "\n") {
		line = strings.TrimSpace(line)
		if line == "" {
			continue
		}
		if strings.HasPrefix(line, "## ") {
			v := strings.TrimPrefix(line, "## ")
			if !semver.MatchString(v) || len(list) > 0 && !newer(list[len(list)-1].Version, v) {
				return nil, errors.New("invalid version order")
			}
			list = append(list, change{Version: v})
		} else if strings.HasPrefix(line, "### ") && len(list) > 0 {
			last := &list[len(list)-1]
			if last.Title != "" || len(last.Notes) > 0 {
				return nil, errors.New("invalid release title")
			}
			last.Title = strings.TrimSpace(strings.TrimPrefix(line, "### "))
		} else if strings.HasPrefix(line, "- ") && len(list) > 0 {
			last := &list[len(list)-1]
			last.Notes = append(last.Notes, strings.TrimPrefix(line, "- "))
		} else {
			return nil, errors.New("invalid changelog line")
		}
	}
	if len(list) == 0 {
		return nil, errors.New("empty changelog")
	}
	for _, row := range list {
		if len(row.Notes) == 0 {
			return nil, errors.New("empty release notes")
		}
	}
	return list, nil
}
func respond(data []byte, kind string) http.HandlerFunc {
	return func(w http.ResponseWriter, r *http.Request) {
		w.Header().Set("Content-Type", kind)
		w.Header().Set("Cache-Control", "no-cache")
		http.ServeContent(w, r, "", time.Time{}, bytes.NewReader(data))
	}
}
func sizeMB(n int64) string {
	return strings.Replace(fmt.Sprintf("%.1f", float64(n)/1048576), ".", ",", 1)
}
func archive(root, version, platform, name string) *download {
	path := filepath.Join(root, version, name)
	info, err := os.Lstat(path)
	if err != nil || !info.Mode().IsRegular() || info.Size() == 0 {
		return nil
	}
	_, err = os.Stat(path + ".modified")
	return &download{api + platform + "/" + version, info.Size(), err == nil}
}

func serveUpdates(root, version string) (http.Handler, error) {
	if !semver.MatchString(version) {
		return nil, errors.New("invalid version")
	}
	dir := filepath.Join(root, version)
	raw, e := os.ReadFile(filepath.Join(dir, "latest.json"))
	if e != nil {
		return nil, e
	}
	manifest, e := decode(raw)
	if e != nil || version != manifest.Version || len(raw) > 8192 {
		return nil, errors.New("manifest verification failed")
	}
	if e = manifest.check(filepath.Join(dir, bundle)); e != nil {
		return nil, e
	}
	arm, e := digest(filepath.Join(dir, armBundle))
	if e != nil || arm.Size == 0 {
		return nil, errors.New("server archive missing")
	}
	notes, e := os.ReadFile(filepath.Join(dir, "CHANGELOG.md"))
	if e != nil {
		return nil, e
	}
	history, e := changes(notes)
	if e != nil {
		return nil, e
	}
	if history[0].Version != version || strings.TrimSpace(strings.SplitN(strings.ReplaceAll(string(notes), "\r\n", "\n"), "\n## ", 2)[0]) != manifest.Notes {
		return nil, errors.New("release notes mismatch")
	}
	available := make(map[string]bool)
	for i := range history {
		row := &history[i]
		row.Windows = archive(root, row.Version, "windows-x64", bundle)
		row.Linux = archive(root, row.Version, "linux-arm64", armBundle)
		for _, file := range []*download{row.Windows, row.Linux} {
			if file != nil {
				available[file.URL] = true
			}
		}
	}
	tmpl, e := template.ParseFS(assets, "site/index.html")
	if e != nil {
		return nil, e
	}
	var html bytes.Buffer
	if e = tmpl.Execute(&html, pageData{version, sizeMB(manifest.Size), sizeMB(arm.Size), history}); e != nil {
		return nil, e
	}
	versions, e := json.Marshal(history)
	if e != nil {
		return nil, e
	}
	mux := http.NewServeMux()
	mux.HandleFunc("GET /{$}", respond(html.Bytes(), "text/html; charset=utf-8"))
	mux.HandleFunc("GET "+api+"latest", respond(raw, "application/json"))
	mux.HandleFunc("GET "+api+"versions", respond(versions, "application/json"))
	static, _ := fs.Sub(assets, "site")
	mux.HandleFunc("GET /static/{name}", func(w http.ResponseWriter, r *http.Request) {
		name := r.PathValue("name")
		if !fs.ValidPath(name) || name == "." || name == "index.html" || strings.Contains(name, "/") {
			http.NotFound(w, r)
			return
		}
		http.ServeFileFS(w, r, static, name)
	})
	mux.HandleFunc("GET "+api+"{platform}/{version}", func(w http.ResponseWriter, r *http.Request) {
		v := r.PathValue("version")
		name := map[string]string{"windows-x64": bundle, "linux-arm64": armBundle}[r.PathValue("platform")]
		if name == "" || !semver.MatchString(v) || !available[api+r.PathValue("platform")+"/"+v] {
			http.NotFound(w, r)
			return
		}
		w.Header().Set("Content-Disposition", "attachment; filename="+name)
		w.Header().Set("Content-Type", "application/octet-stream")
		http.ServeFile(w, r, filepath.Join(root, v, name))
	})
	return http.HandlerFunc(func(w http.ResponseWriter, r *http.Request) {
		w.Header().Set("X-Content-Type-Options", "nosniff")
		w.Header().Set("Content-Security-Policy", "default-src 'self'; object-src 'none'; base-uri 'none'; frame-ancestors 'none'; form-action 'none'")
		w.Header().Set("Referrer-Policy", "no-referrer")
		mux.ServeHTTP(w, r)
	}), nil
}
func main() {
	root := flag.String("dir", "releases", "release directory")
	version := flag.String("version", "", "active release")
	addr := flag.String("listen", "127.0.0.1:8784", "HTTP bind")
	check := flag.Bool("check", false, "verify release without starting HTTP")
	flag.Parse()
	handler, err := serveUpdates(*root, *version)
	if err != nil {
		log.Fatal(err)
	}
	if *check {
		return
	}
	log.Fatal((&http.Server{Addr: *addr, Handler: handler, ReadHeaderTimeout: 5 * time.Second, IdleTimeout: 45 * time.Second, WriteTimeout: 15 * time.Minute}).ListenAndServe())
}
