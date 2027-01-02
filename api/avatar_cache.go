package main

import (
	"container/list"
	"encoding/base64"
	"os"
	"sync"
)

// Cached bytes include serverId and are immutable after publication.
// The API replaces profile images by rename, so check file identity as
// well as size and time. Never reuse a previous user's deleted image.
type avatarEntry struct {
	key   string
	info  os.FileInfo
	event []byte
}

var avatars = struct {
	sync.Mutex
	entries map[string]*list.Element
	recent  list.List
	bytes   int
}{entries: map[string]*list.Element{}}

func (s *space) cachedAvatar(login string) []byte {
	const budget = 16 << 20
	key := s.id + "/" + login
	path := "accounts/avatars/" + login + ".jpg"
	info, err := os.Lstat(path)
	if err != nil || !info.Mode().IsRegular() || info.Size() > 192<<10 {
		return nil
	}
	avatars.Lock()
	if elem := avatars.entries[key]; elem != nil {
		item := elem.Value.(avatarEntry)
		if os.SameFile(item.info, info) && item.info.Size() == info.Size() && item.info.ModTime().Equal(info.ModTime()) {
			avatars.recent.MoveToFront(elem)
			avatars.Unlock()
			return item.event
		}
		avatars.bytes -= len(item.event)
		delete(avatars.entries, key)
		avatars.recent.Remove(elem)
	}
	avatars.Unlock()
	raw, err := os.ReadFile(path)
	if err != nil || len(raw) > 192<<10 {
		return nil
	}
	event := wire(M{"op": "avatar", "serverId": s.id, "id": login, "data": base64.StdEncoding.EncodeToString(raw)})
	avatars.Lock()
	defer avatars.Unlock()
	if avatars.entries[key] == nil {
		avatars.entries[key] = avatars.recent.PushFront(avatarEntry{key, info, event})
		avatars.bytes += len(event)
		for avatars.bytes > budget || avatars.recent.Len() > 2048 {
			last := avatars.recent.Back()
			old := avatars.recent.Remove(last).(avatarEntry)
			delete(avatars.entries, old.key)
			avatars.bytes -= len(old.event)
		}
	}
	return event
}
