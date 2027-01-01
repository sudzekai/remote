package main

import (
	"sort"
	"strings"
	"time"
)

func (s *space) isAdmin(id string) bool { return id == *admin || s.db.Users[id].Admin }
func (s *space) member(id string) M {
	u := s.db.Users[id]
	return M{"id": id, "uid": u.UID, "voiceMs": s.voiceTotal(id, time.Now()), "messages": u.Messages, "colorIndex": u.Color, "created": u.Created, "lastSeen": u.LastSeen, "name": u.Name, "admin": s.isAdmin(id), "creator": id == *admin}
}
func (s *space) presence() {
	if s.id == rootID {
		return
	}
	now := time.Now()
	s.trackCalls(now, false)
	s.demand()
	list := []M{}
	away := []M{}
	banned := []string{}
	for login, u := range s.db.Users {
		if s.unified && login == *admin {
			continue
		}
		if u.Banned {
			banned = append(banned, login)
			continue
		}
		if !u.Left && s.online[login] == nil {
			m := s.member(login)
			m["away"] = true
			away = append(away, m)
		}
	}
	for id, p := range s.online {
		if s.db.Users[id].Banned || s.unified && id == *admin && !p.voice {
			continue
		}
		m := s.member(id)
		m["voice"] = p.voice
		m["screen"] = p.screen
		m["camera"] = p.camera
		m["mute"] = p.mute
		m["deaf"] = p.deaf
		list = append(list, m)
	}
	sort.Slice(list, func(i, j int) bool {
		return strings.ToLower(list[i]["name"].(string)) < strings.ToLower(list[j]["name"].(string))
	})
	sort.Slice(away, func(i, j int) bool {
		return strings.ToLower(away[i]["name"].(string)) < strings.ToLower(away[j]["name"].(string))
	})
	sort.Strings(banned)
	packet := wire(M{"op": "people", "chatName": s.db.Policy.ChatName, "voiceName": s.db.Policy.VoiceName, "stats": s.callSnapshot(now), "video": s.videoConfig(), "mode": s.mode(), "list": list, "offlineMembers": away, "name": s.db.Name, "closed": s.db.Closed})
	var status []byte
	for _, a := range s.listeners() {
		id := a.id
		if a.parent != nil && !a.visibleRoom && !a.voice {
			if status == nil {
				status = wire(M{"op": "status", "chatName": s.db.Policy.ChatName, "voiceName": s.db.Policy.VoiceName, "name": s.db.Name, "online": len(list)})
			}
			a.send(status)
			continue
		}
		a.send(packet)
		a.send(wire(M{"op": "limits", "items": s.limitView(id), "now": time.Now().UnixMilli()}))
		if !a.browser && s.isAdmin(id) {
			a.send(wire(M{"op": "bans", "list": banned}))
		}
	}
}
