package main

import (
	"crypto/sha256"
	"encoding/hex"
	"io"
	"mime"
	"net/http"
	"net/url"
	"os"
	"path/filepath"
	"regexp"
	"strings"
	"time"
)

var fileKey = regexp.MustCompile("^[a-f0-9]{32}$")

type stagedFile struct {
	meta    M
	expires time.Time
	ready   bool
}

func entries(m M) []M {
	if m["file"] != nil {
		return []M{m}
	}
	switch v := m["attachments"].(type) {
	case []M:
		return v
	case []any:
		result := make([]M, 0, len(v))
		for _, x := range v {
			if f, ok := x.(M); ok {
				result = append(result, f)
			}
		}
		return result
	}
	return nil
}
func (p *peer) discard(key string) {
	if f := p.drafts[key]; f != nil {
		if u := p.uploads[p.id+"/"+key]; u != nil && u.file == f {
			p.dropUpload(p.id + "/" + key)
			return
		}
		delete(p.drafts, key)
		os.Remove(p.root + "files/" + f.meta["file"].(string) + ".part")
	}
}
func (p *peer) discardExpired(now time.Time) {
	for k, d := range p.drafts {
		if now.IsZero() && p.uploads[p.id+"/"+k] != nil {
			delete(p.drafts, k)
			continue
		}
		if now.IsZero() || d.expires.Before(now) {
			p.discard(k)
		}
	}
}
func (s *space) findFile(id string) M {
	for _, m := range s.db.History {
		for _, f := range entries(m) {
			if f["file"] == id {
				return f
			}
		}
	}
	return nil
}
func (p *peer) serveFile(w http.ResponseWriter, r *http.Request, id string) {
	w.Header().Set("Cache-Control", "private, no-store")
	w.Header().Set("X-Content-Type-Options", "nosniff")
	w.Header().Set("Content-Security-Policy", "default-src 'none'; sandbox")
	if !fileKey.MatchString(id) {
		http.NotFound(w, r)
		return
	}
	p.mu.Lock()
	defer p.mu.Unlock()
	if p.deleted || !p.attached() || p.db.Users[p.id].Banned || !p.validGrant() {
		http.Error(w, "Нет доступа", 403)
		return
	}
	if r.Method == "DELETE" {
		p.dropUpload(p.id + "/" + id)
		p.discard(id)
		w.WriteHeader(204)
		return
	}
	if p.transfers >= 6 {
		http.Error(w, "Заняты все каналы передачи", 429)
		return
	}
	p.transfers++
	defer func() { p.transfers-- }()
	dir := p.root + "files/"
	if r.Method == "GET" || r.Method == "HEAD" {
		f := p.findFile(id)
		if f == nil {
			http.NotFound(w, r)
			return
		}
		file, err := os.Open(dir + id)
		if err != nil {
			http.NotFound(w, r)
			return
		}
		defer file.Close()
		name, _ := f["filename"].(string)
		typ := mime.TypeByExtension(strings.ToLower(filepath.Ext(name)))
		disposition := "attachment"
		if r.URL.Query().Get("inline") == "1" && f["kind"] != "file" && (strings.HasPrefix(typ, "video/") || strings.HasPrefix(typ, "audio/") || (strings.HasPrefix(typ, "image/") && !strings.Contains(typ, "svg"))) {
			disposition = "inline"
		} else {
			typ = "application/octet-stream"
		}
		w.Header().Set("Content-Type", typ)
		w.Header().Set("Content-Disposition", mime.FormatMediaType(disposition, map[string]string{"filename": name}))
		p.mu.Unlock()
		defer p.mu.Lock()
		http.ServeContent(w, r, name, time.Time{}, file)
		return
	}
	if r.Method != "PUT" || p.restricted("text") {
		http.Error(w, "Загрузка запрещена", 403)
		return
	}
	name, e := url.PathUnescape(r.Header.Get("X-File-Name"))
	size := r.ContentLength
	kind := r.Header.Get("X-File-Kind")
	if e != nil || len(name) > 512 || strings.TrimSpace(name) == "" || name == "." || name == ".." || strings.ContainsAny(name, "/\\:\r\n\x00") || (size < 1 && r.Header.Get("X-Upload-Length") == "") {
		http.Error(w, "Недопустимый файл", 400)
		return
	}
	ext := strings.ToLower(filepath.Ext(name))
	formats := map[string]string{
		"image": "|.jpg|.jpeg|.png|.bmp|.webp|.gif|",
		"video": "|.mp4|.webm|.mov|.mkv|.avi|.m4v|",
		"audio": "|.wav|.mp3|.flac|.ogg|.aac|.opus|.m4a|",
	}
	if !strings.Contains(formats[kind], "|"+ext+"|") {
		kind = "file"
	}
	if r.Header.Get("X-Upload-Length") != "" {
		p.uploadChunk(w, r, id, name, kind)
		return
	}
	if !p.fits(size) {
		http.Error(w, "Превышен размер файла или квота сервера", 413)
		return
	}
	if len(p.drafts) >= 5 || p.drafts[id] != nil {
		http.Error(w, "Не более пяти вложений", 409)
		return
	}
	if err := os.MkdirAll(dir, 0700); err != nil {
		http.Error(w, "Ошибка хранилища", 500)
		return
	}
	key := newID()
	path := dir + key + ".part"
	out, err := os.OpenFile(path, os.O_EXCL|os.O_CREATE|os.O_WRONLY, 0600)
	if err != nil {
		http.Error(w, "Ошибка записи", 500)
		return
	}
	if p.drafts == nil {
		p.drafts = map[string]*stagedFile{}
	}
	d := &stagedFile{meta: M{"file": key, "filename": name, "size": size, "kind": kind}, expires: time.Now().Add(time.Hour)}
	p.drafts[id] = d
	p.mu.Unlock()
	hash := sha256.New()
	n, err := io.Copy(io.MultiWriter(out, hash), io.LimitReader(r.Body, size+1))
	closeErr := out.Close()
	p.mu.Lock()
	if p.drafts[id] != d || !p.attached() || !p.validGrant() || err != nil || closeErr != nil || n != size || p.restricted("text") {
		if p.drafts[id] == d {
			p.discard(id)
		}
		os.Remove(path)
		http.Error(w, "Передача прервана", 409)
		return
	}
	d.meta["digest"] = hex.EncodeToString(hash.Sum(nil))
	d.ready = true
	d.expires = time.Now().Add(time.Hour)
	w.WriteHeader(201)
}
func (p *peer) publishFiles(m M, keys []string) bool {
	if len(keys) > 5 || len(keys) == 0 || p.restricted("text") || p.used()+p.reserved() > int64(p.limits().QuotaMB)<<20 {
		return false
	}
	seen := map[string]bool{}
	files := make([]M, 0, len(keys))
	for _, k := range keys {
		d := p.drafts[k]
		if d == nil || !d.ready || seen[k] || number(d.meta["size"]) > int64(p.limits().MaxMB)<<20 {
			return false
		}
		seen[k] = true
		files = append(files, d.meta)
	}
	var moved []string
	for _, f := range files {
		path := p.root + "files/" + f["file"].(string)
		if os.Rename(path+".part", path) != nil {
			for _, name := range moved {
				os.Rename(name, name+".part")
			}
			return false
		}
		moved = append(moved, path)
	}
	p.shareFiles(files)
	m["attachments"] = files
	if !p.post(m) {
		for _, path := range moved {
			os.Rename(path, path+".part")
		}
		return false
	}
	for _, k := range keys {
		delete(p.uploads, p.id+"/"+k)
		delete(p.drafts, k)
	}
	return true
}
