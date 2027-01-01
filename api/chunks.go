package main

import (
	"crypto/sha256"
	"encoding/hex"
	"hash"
	"io"
	"net/http"
	"os"
	"strconv"
	"time"
)

type partialUpload struct {
	owner, key string
	file       *stagedFile
	offset     int64
	busy       bool
	hash       hash.Hash
	digest     string
}

func (s *space) expireUploads(now time.Time) {
	for id, u := range s.uploads {
		if !u.busy && u.file.expires.Before(now) {
			s.dropUpload(id)
		}
	}
}
func (s *space) dropUpload(id string) {
	u := s.uploads[id]
	if u == nil {
		return
	}
	delete(s.uploads, id)
	for _, other := range s.listeners() {
		if other.drafts[u.key] == u.file {
			delete(other.drafts, u.key)
		}
	}
	os.Remove(s.root + "files/" + u.file.meta["file"].(string) + ".part")
}
func (p *peer) uploadChunk(w http.ResponseWriter, r *http.Request, key, name, kind string) {
	id := p.id + "/" + key
	total, e := strconv.ParseInt(r.Header.Get("X-Upload-Length"), 10, 64)
	digest := r.Header.Get("X-Upload-Digest")
	raw, err := hex.DecodeString(digest)
	if e != nil || total < 1 || err != nil || len(raw) != 32 || r.ContentLength > 2<<20 || r.ContentLength < 0 {
		w.WriteHeader(400)
		return
	}
	if p.uploads == nil {
		p.uploads = map[string]*partialUpload{}
	}
	if p.drafts == nil {
		p.drafts = map[string]*stagedFile{}
	}
	p.expireUploads(time.Now())
	u := p.uploads[id]
	if u == nil {
		if r.ContentLength == 0 {
			w.Header().Set("X-Upload-Offset", "0")
			w.WriteHeader(204)
			return
		}
		n := 0
		for _, v := range p.uploads {
			if v.owner == p.id {
				n++
			}
		}
		if n >= 25 || len(p.drafts) >= 5 || p.drafts[key] != nil {
			w.WriteHeader(409)
			return
		}
		if !p.fits(total) {
			w.WriteHeader(413)
			return
		}
		if os.MkdirAll(p.root+"files", 0700) != nil {
			w.WriteHeader(500)
			return
		}
		d := &stagedFile{meta: M{"file": newID(), "filename": name, "size": total, "kind": kind}, expires: time.Now().Add(24 * time.Hour)}
		u = &partialUpload{owner: p.id, key: key, file: d, hash: sha256.New(), digest: digest}
		p.uploads[id] = u
	}
	d := u.file
	if u.busy || u.digest != digest || number(d.meta["size"]) != total || d.meta["filename"] != name || d.meta["kind"] != kind || p.drafts[key] != nil && p.drafts[key] != d || p.drafts[key] == nil && len(p.drafts) >= 5 {
		w.WriteHeader(409)
		return
	}
	p.drafts[key] = d
	offset, err := strconv.ParseInt(r.Header.Get("X-Upload-Offset"), 10, 64)
	if r.ContentLength == 0 || offset != u.offset || err != nil || d.ready {
		w.Header().Set("X-Upload-Offset", strconv.FormatInt(u.offset, 10))
		if d.ready {
			w.WriteHeader(201)
		} else {
			w.WriteHeader(204)
		}
		return
	}
	if r.ContentLength > total-offset {
		w.WriteHeader(400)
		return
	}
	u.busy = true
	defer func() { u.busy = false }()
	p.mu.Unlock()
	block, e := io.ReadAll(io.LimitReader(r.Body, r.ContentLength+1))
	p.mu.Lock()
	if e != nil || int64(len(block)) != r.ContentLength || !p.attached() || !p.validGrant() || p.restricted("text") || p.uploads[id] != u || p.drafts[key] != d {
		w.WriteHeader(409)
		return
	}
	path := p.root + "files/" + d.meta["file"].(string) + ".part"
	flags := os.O_WRONLY
	if offset == 0 {
		flags |= os.O_CREATE | os.O_EXCL
	}
	f, e := os.OpenFile(path, flags, 0600)
	if e != nil {
		p.dropUpload(id)
		w.WriteHeader(500)
		return
	}
	_, e = f.WriteAt(block, offset)
	if f.Close() != nil || e != nil {
		p.dropUpload(id)
		w.WriteHeader(500)
		return
	}
	u.hash.Write(block)
	u.offset += int64(len(block))
	d.expires = time.Now().Add(24 * time.Hour)
	w.Header().Set("X-Upload-Offset", strconv.FormatInt(u.offset, 10))
	if u.offset < total {
		w.WriteHeader(204)
		return
	}
	if hex.EncodeToString(u.hash.Sum(nil)) != digest {
		p.dropUpload(id)
		w.WriteHeader(422)
		return
	}
	d.ready = true
	d.meta["digest"] = digest
	w.WriteHeader(201)
}
