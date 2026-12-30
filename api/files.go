package main

import (
	"os"
	"path/filepath"
)

func (s *space) eraseFile(m M) {
	for _, m := range entries(m) {
		if id, ok := m["file"].(string); ok && len(id) == 32 && filepath.IsLocal(id) {
			os.Remove(filepath.Join(s.root+"files", id))
		}
	}
}
