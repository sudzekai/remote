package main

import (
	"crypto/sha256"
	"encoding/hex"
	"io"
	"os"
	"time"
)

func digestPath(path string) (string, int64, error) {
	f, e := os.Open(path)
	if e != nil {
		return "", 0, e
	}
	defer f.Close()
	h := sha256.New()
	n, e := io.Copy(h, f)
	return hex.EncodeToString(h.Sum(nil)), n, e
}

// Keep one directory entry per reference. Rename replaces only a verified duplicate.
func linkCopy(src, dst string) bool {
	a, e := os.Lstat(src)
	if e != nil || !a.Mode().IsRegular() {
		return false
	}
	b, e := os.Lstat(dst)
	if e != nil || !b.Mode().IsRegular() || a.Size() != b.Size() {
		return false
	}
	if os.SameFile(a, b) {
		return true
	}
	temp := dst + "." + newID() + ".link"
	if os.Link(src, temp) != nil {
		return false
	}
	defer os.Remove(temp)
	return os.Rename(temp, dst) == nil
}
func (s *space) compactFiles() {
	dir := s.root + "files/"
	sources := map[string]string{}
	verified := map[string]os.FileInfo{}
	changed := false
	for _, m := range s.db.History {
		for _, a := range entries(m) {
			id, _ := a["file"].(string)
			if !fileKey.MatchString(id) {
				continue
			}
			path := dir + id
			st, e := os.Lstat(path)
			if e != nil || !st.Mode().IsRegular() {
				continue
			}
			// Reuse a digest only for the same file already read during this pass.
			old, _ := a["digest"].(string)
			if info := verified[old]; info != nil && os.SameFile(info, st) && info.Size() == st.Size() && info.ModTime() == st.ModTime() && number(a["size"]) == st.Size() {
				continue
			}
			digest, n, e := digestPath(path)
			if e != nil {
				continue
			}
			if old, _ := a["digest"].(string); old != "" && old != digest {
				continue
			}
			if a["digest"] != digest || number(a["size"]) != n {
				if a["digest"] == nil && m["attachments"] == nil {
					a["imported"] = time.Now().UnixMilli()
				}
				a["digest"] = digest
				a["size"] = n
				changed = true
			}
			if prev := sources[digest]; prev != "" {
				linkCopy(prev, path)
			} else {
				sources[digest] = path
				verified[digest] = st
			}
		}
	}
	if changed {
		s.save()
	}
}
func (s *space) shareFiles(files []M) {
	dir := s.root + "files/"
	known := map[string]string{}
	for _, m := range s.db.History {
		for _, a := range entries(m) {
			id, _ := a["file"].(string)
			digest, _ := a["digest"].(string)
			if fileKey.MatchString(id) && len(digest) == 64 {
				known[digest] = dir + id
			}
		}
	}
	checked := map[string]bool{}
	for _, a := range files {
		path := dir + a["file"].(string)
		digest, _ := a["digest"].(string)
		if digest == "" {
			continue
		}
		if prev := known[digest]; prev != "" {
			if !checked[prev] {
				got, _, err := digestPath(prev)
				if err != nil || got != digest {
					continue
				}
				checked[prev] = true
			}
			linkCopy(prev, path)
		} else {
			known[digest] = path
		}
	}
}
