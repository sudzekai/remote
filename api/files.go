package main

import (
	"bytes"
	"crypto/rand"
	"crypto/sha256"
	"encoding/base64"
	"encoding/hex"
	"hash"
	"image/jpeg"
	"io"
	"log"
	"os"
	"path/filepath"
	"strings"
	"time"
)

const fileLimit = 100 << 20
const piece = 96 << 10

type transfer struct {
	digest          hash.Hash
	file            *os.File
	name, id, thumb string
	left, size      int64
	upload          bool
}

func (t *transfer) clear() {
	if t.file != nil {
		t.file.Close()
		if t.upload {
			os.Remove(t.file.Name())
		}
	}
	*t = transfer{}
}
func (p *peer) fileError() {
	events.record("error", p.space.id, p.id, "transfer", "передача прервана")
	p.transfer.clear()
	p.send(wire(M{"op": "fileError"}))
}
func (p *peer) startFile(q request) {
	s := p.space

	p.transfer.clear()
	if q.Op == "getFile" {
		for _, m := range s.db.History {
			if q.Target != "" && m["file"] == q.Target && len(q.Target) == 32 && !strings.ContainsAny(q.Target, "./\\:") {
				f, e := os.Open(filepath.Join(s.root+"files", q.Target))
				if e != nil {
					break
				}
				info, e := f.Stat()
				if e != nil {
					f.Close()
					break
				}
				p.transfer = transfer{file: f, id: q.Target, left: info.Size()}
				p.chunk([]byte{'D'})
				return
			}
		}
		p.fileError()
		return
	}
	if p.restricted("text") || q.Size <= 0 || !s.fits(q.Size, p) || len(q.Name) > 512 || q.Name == "" || strings.ContainsAny(q.Name, "/\\:\r\n\x00") || os.MkdirAll(s.root+"files", 0700) != nil {
		p.fileError()
		return
	}
	thumb := ""
	if len(q.Text) < 24000 && q.Text != "" {
		raw, e := base64.StdEncoding.DecodeString(q.Text)
		cfg, err := jpeg.DecodeConfig(bytes.NewReader(raw))
		if e == nil && err == nil && cfg.Width <= 320 && cfg.Height <= 320 {
			thumb = q.Text
		}
	}
	var key [16]byte
	rand.Read(key[:])
	id := hex.EncodeToString(key[:])
	f, e := os.OpenFile(s.root+"files/"+id+".part", os.O_CREATE|os.O_EXCL|os.O_WRONLY, 0600)
	if e != nil {
		p.fileError()
		return
	}
	p.transfer = transfer{file: f, left: q.Size, size: q.Size, upload: true, digest: sha256.New(), id: id, name: q.Name, thumb: thumb}
	p.send(wire(M{"op": "fileNext"}))
}
func (p *peer) chunk(b []byte) {
	s := p.space

	t := &p.transfer
	if t.file == nil || t.upload != (b[0] == 'U') {
		p.fileError()
		return
	}
	n := min(int64(piece), t.left)
	if !t.upload {
		buf := make([]byte, n)
		if _, e := io.ReadFull(t.file, buf); e != nil {
			p.fileError()
			return
		}
		p.send(wire(M{"op": "filePiece", "data": base64.StdEncoding.EncodeToString(buf), "end": n == t.left}))
		t.left -= n
		if t.left == 0 {
			t.clear()
		}
		return
	}
	if p.restricted("text") || len(b) > piece*2 {
		p.fileError()
		return
	}
	data, e := base64.StdEncoding.DecodeString(string(b[1:]))
	if e != nil || int64(len(data)) != n {
		p.fileError()
		return
	}
	t.digest.Write(data)
	if _, e = t.file.Write(data); e != nil {
		p.fileError()
		return
	}
	t.left -= n
	if t.left > 0 {
		p.send(wire(M{"op": "fileNext"}))
		return
	}
	if !s.fits(t.size, p) || t.file.Close() != nil || os.Rename(t.file.Name(), s.root+"files/"+t.id) != nil {
		p.fileError()
		return
	}
	p.post(M{"op": "chat", "id": p.id, "name": s.db.Users[p.id].Name, "time": time.Now().UnixMilli(), "file": t.id, "digest": hex.EncodeToString(t.digest.Sum(nil)), "filename": t.name, "size": t.size, "thumb": t.thumb, "text": ""})
	p.transfer = transfer{}
	p.send(wire(M{"op": "fileDone"}))
}
func (s *space) eraseFile(m M) {
	for _, m := range entries(m) {
		if id, ok := m["file"].(string); ok && len(id) == 32 && filepath.IsLocal(id) {
			os.Remove(filepath.Join(s.root+"files", id))
		}
	}
}
func (p *peer) post(m M) bool {
	s := p.space

	m["mid"] = newID()
	before := s.db.History
	s.db.History = append(s.db.History, m)
	if len(s.db.History) > s.limits().Depth {

		s.db.History = s.db.History[1:]
	}
	if s.appendMessage(p.id, m) != nil {
		s.db.History = before
		if m["attachments"] == nil {
			s.eraseFile(m)
		}
		events.record("error", s.id, p.id, "chat", "ошибка записи")
		log.Print("message storage failure")
		return false
	}
	if len(before) >= s.limits().Depth {
		s.eraseFile(before[0])
	}
	m["sentCount"] = s.db.Users[p.id].Messages
	m["roomCount"] = s.calls.messages
	s.broadcast(wire(m))
	delete(m, "sentCount")
	delete(m, "roomCount")
	return true
}
