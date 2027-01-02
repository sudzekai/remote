package main

import (
	"encoding/json"
	"sort"
	"strings"
	"time"
)

// Lock order: catalog, account directory, one room. Room callbacks never
// acquire the directory lock. Each device owns one connection and one queue.
func (s *space) listeners() []*peer {
	var all []*peer
	if s.clients != nil {
		for p := range s.clients {
			all = append(all, p)
		}
	} else {
		for _, p := range s.online {
			all = append(all, p)
		}
	}
	return all
}
func (p *peer) attached() bool { return p.online[p.id] == p || p.clients[p] }
func (s *space) attach(p *peer) {
	if s.clients == nil {
		s.clients = map[*peer]bool{}
	}
	s.clients[p] = true
	if s.online[p.id] == nil {
		s.online[p.id] = p
	}
}
func (s *space) detach(p *peer) {
	delete(s.clients, p)
	if s.online[p.id] == p {
		delete(s.online, p.id)
		for other := range s.clients {
			if other.id == p.id {
				s.online[p.id] = other
				break
			}
		}
	}
	if p.parent != nil {
		delete(p.parent.children, s.id)
		p.voice = false
		p.camera = false
		p.screen = false
		p.stopMedia()
		p.discardExpired(time.Time{})
		if !s.deleted {
			if s.online[p.id] == nil && p.id != *admin && s.sql != nil {
				if _, exists := s.db.Users[p.id]; exists {
					s.visit(p.id)
				}
			}
			s.presence()
		}
	}
}
func (s *space) eligible(id string) bool {
	u, ok := s.db.Users[id]
	return !s.deleted && (id == *admin || ok && !u.Banned && !u.Left)
}
func (s *space) subscribe(p *peer) *peer {
	if existing := p.children[s.id]; existing != nil {
		return existing
	}
	child := &peer{parent: p, space: s, Conn: p.Conn, out: p.out, id: p.id, sid: p.sid, browser: p.browser, mediaAPI: p.mediaAPI}
	p.children[s.id] = child
	s.attach(child)
	return child
}
func (s *space) summary(login string) M {
	u := s.db.Users[login]
	unread, mentions := 0, 0
	for i := len(s.db.History) - 1; i >= 0; i-- {
		m := s.db.History[i]
		var stamp int64
		switch v := m["time"].(type) {
		case int64:
			stamp = v
		case float64:
			stamp = int64(v)
		}
		if stamp <= u.Read {
			break
		}
		if m["id"] == login {
			continue
		}
		unread++
		body, _ := m["text"].(string)
		if strings.Contains(strings.ToLower(body), "@"+login) {
			mentions++
		}
	}
	return M{"id": s.id, "color": s.db.Policy.Color, "name": s.db.Name, "chatName": s.db.Policy.ChatName, "voiceName": s.db.Policy.VoiceName, "admin": s.isAdmin(login), "unread": unread, "mentions": mentions, "mutedUntil": u.MutedUntil, "alerts": u.Alerts, "channelAlerts": u.ChannelAlerts}
}
func (h *catalog) subscribeRooms(p *peer) {
	for _, s := range h.rooms {
		s.mu.Lock()
		if s.eligible(p.id) {
			s.subscribe(p)
		}
		s.mu.Unlock()
	}
}
func (h *catalog) directory(p *peer) M {
	rooms, public := []M{}, []M{}
	u := h.root.db.Users[p.id]
	messages, voice := u.Messages, u.VoiceMS
	for _, s := range h.rooms {
		s.mu.Lock()
		m := s.db.Users[p.id]
		messages += m.Messages
		voice += s.voiceTotal(p.id, time.Now())
		if s.eligible(p.id) {
			rooms = append(rooms, s.summary(p.id))
		} else if !m.Banned && s.mode() == "open" {
			public = append(public, M{"id": s.id, "name": s.db.Name})
		}
		s.mu.Unlock()
	}
	sort.Slice(rooms, func(i, j int) bool { return rooms[i]["name"].(string) < rooms[j]["name"].(string) })
	return M{"op": "directory", "rooms": rooms, "public": public, "uid": u.UID, "profile": M{"name": u.Name, "created": u.Created, "colorIndex": u.Color, "messages": messages, "voiceMs": voice, "servers": len(rooms)}}
}
func (h *catalog) connectAPI(p *peer, scan roomReader, pair tokenPair) {
	r := h.root
	h.mu.RLock()
	r.mu.Lock()
	if !p.validGrant() || r.db.Users[p.id].Banned {
		r.mu.Unlock()
		h.mu.RUnlock()
		return
	}
	for old := range r.clients {
		if old.sid == p.sid {
			old.until.Store(0)
			for _, c := range old.children {
				c.mu.Lock()
				c.detach(c)
				c.mu.Unlock()
			}
			old.Close()
		}
	}
	p.children = map[string]*peer{}
	p.out = make(chan []byte, max(256, 2*len(h.rooms)+32))
	r.attach(p)
	p.armExpiry()
	r.visit(p.id)
	written := make(chan struct{})
	defer func() { <-written }()
	go func() {
		defer close(written)
		defer p.Close()
		for data := range p.out {
			if data == nil {
				return
			}
			p.SetWriteDeadline(time.Now().Add(10 * time.Second))
			if _, err := p.Write(data); err != nil {
				return
			}
		}
	}()
	h.subscribeRooms(p)
	greeting := h.directory(p)
	greeting["op"] = "welcome"
	greeting["serverId"] = rootID
	greeting["name"] = "Remote"
	greeting["id"] = p.id
	greeting["creator"] = p.id == h.owner
	if !p.browser {
		greeting["tokens"] = pair
	}
	p.send(wire(greeting))
	p.send(r.imageEvent(p.id, "avatar"))
	for _, child := range p.children {
		child.mu.Lock()
		if child.iconPreview != "" {
			child.send(wire(M{"op": "roomIcon", "icon": child.iconPreview}))
		}
		child.publishPeople(time.Now())
		child.mu.Unlock()
	}
	r.mu.Unlock()
	h.mu.RUnlock()
	defer func() {
		h.mu.RLock()
		defer h.mu.RUnlock()
		r.mu.Lock()
		defer r.mu.Unlock()
		p.until.Store(0)
		p.expiry.Stop()
		r.detach(p)
		for _, c := range p.children {
			c.mu.Lock()
			c.detach(c)
			c.mu.Unlock()
		}
		close(p.out)
	}()
	start := time.Now()
	count, size := 0, 0
	for {
		p.SetReadDeadline(time.Now().Add(55 * time.Second))
		if !scan.Scan() {
			return
		}
		data := scan.Bytes()
		if time.Since(start) >= time.Second {
			start = time.Now()
			count = 0
			size = 0
		}
		count++
		size += len(data)
		var q request
		if count > 80 || size > 4<<20 || len(data) > 540000 || json.Unmarshal(data, &q) != nil {
			return
		}
		if !h.route(p, q, data) {
			return
		}
	}
}
func (h *catalog) filePeer(t, id string) *peer {
	r, login := h.tokenRoom(t)
	if r == nil {
		return nil
	}
	r.mu.Lock()
	defer r.mu.Unlock()
	if _, ok := r.access(login, t, false); !ok {
		return nil
	}
	for p := range r.clients {
		if p.id == login && p.sid == tokenID(t) && p.until.Load() > 0 {
			return p.children[id]
		}
	}
	return nil
}
func (p *peer) snapshot(q request) {
	s := p.space
	p.visibleRoom = true
	page := historyPage(s.db.History, request{Since: q.Since})
	page["op"] = "snapshot"
	page["admin"] = s.isAdmin(p.id)
	page["name"] = s.db.Name
	page["storage"] = s.limits()
	p.send(wire(page))
	p.send(s.brandEvent())
	if s.iconPreview != "" {
		p.send(wire(M{"op": "roomIcon", "icon": s.iconPreview}))
	}
	s.publishPeople(time.Now())
	for login, u := range s.db.Users {
		if u.Left || u.Banned {
			continue
		}
		if event := s.cachedAvatar(login); event != nil {
			p.enqueue(event)
		}
	}
}
func (h *catalog) route(p *peer, q request, data []byte) bool {
	if q.Op == "style" {
		h.mu.Lock()
		defer h.mu.Unlock()
	} else {
		h.mu.RLock()
		defer h.mu.RUnlock()
	}
	r := h.root
	r.mu.Lock()
	locked := true
	defer func() {
		if locked {
			r.mu.Unlock()
		}
	}()
	if !p.validGrant() || p.until.Load() == 0 || r.db.Users[p.id].Banned {
		return false
	}
	if p.browser && !q.allowBrowser() {
		return true
	}
	if p.sessionAction(q) {
		for other := range r.clients {
			if !other.validGrant() {
				other.until.Store(0)
				if other != p {
					other.Close()
				}
			}
		}
		return q.Op != "logout"
	}
	switch q.Op {
	case "ping":
		p.send(wire(M{"op": "pong"}))
		return true
	case "deleteSelf":
		if h.deleteSelf(p, q.Password) {
			return false
		}
		p.result(q.Op, "Не удалось удалить аккаунт. Проверьте пароль.", false)
		return true
	case "getBanner":
		if q.Target == p.id {
			p.send(r.imageEvent(p.id, "userBanner"))
			return true
		}
	case "directory":
		p.send(wire(h.directory(p)))
		return true
	case "join", "leave", "invite", "revokeInvite", "read", "notifySettings", "silence", "kick", "ban", "unban":
		h.membership(p, q)
		return true
	case "password", "color", "nickname", "avatar", "userBanner":
		if p.id == h.owner {
			p.result(q.Op, "Профиль Создателя защищён", false)
			return true
		}
		if len(data) <= 270000 {
			p.handleRequest(q)
		}
		u := r.db.Users[p.id]
		for device := range r.clients {
			if device.id != p.id {
				continue
			}
			if !device.validGrant() {
				device.until.Store(0)
				if device != p {
					device.Close()
				}
				continue
			}
			device.send(wire(h.directory(device)))
		}
		for _, s := range h.rooms {
			s.mu.Lock()
			if m, ok := s.db.Users[p.id]; ok {
				m.Name, m.Color = u.Name, u.Color
				s.db.Users[p.id] = m
				if q.Op == "avatar" {
					event := s.imageEvent(p.id, "avatar")
					for c := range s.clients {
						if c.visibleRoom && s.eligible(p.id) {
							c.send(event)
						}
					}
				}
				if q.Op == "nickname" || q.Op == "color" {
					s.presence()
				}
			}
			s.mu.Unlock()
		}
		return p.validGrant()
	}
	c := p.children[q.ServerID]
	if c == nil {
		p.result(q.Op, "Нет доступа к серверу", false)
		return true
	}
	if q.Op == "voice" && q.Value {
		for other := range r.clients {
			if other.id != p.id {
				continue
			}
			for _, prev := range other.children {
				if prev == c {
					continue
				}
				prev.mu.Lock()
				busy := prev.voice
				prev.mu.Unlock()
				if busy {
					c.send(wire(M{"op": "voiceDenied", "text": "Сначала отключитесь от текущего звонка"}))
					return true
				}
			}
		}
	}
	// The device read loop serializes commands. Only voice admission needs
	// both account grants and the room. Never reacquire root under a room.
	var previous *peer
	if q.Op == "view" {
		previous = p.children[p.viewing]
		p.viewing = c.space.id
	}
	if q.Op != "voice" {
		r.mu.Unlock()
		locked = false
	}
	if previous != nil && previous != c {
		previous.mu.Lock()
		previous.visibleRoom = false
		previous.mu.Unlock()
	}
	c.mu.Lock()
	defer c.mu.Unlock()
	if !c.validGrant() || !c.eligible(p.id) || !c.attached() {
		return true
	}
	switch q.Op {
	case "role":
		s := c.space
		u, exists := s.db.Users[q.Target]
		if !s.isAdmin(c.id) || !exists || q.Target == *admin || q.Target == c.id || u.Left || u.Banned || u.Admin && c.id != *admin {
			p.result(q.Op, "Нет прав", false)
			return true
		}
		u.Admin = q.Value
		if s.updateAccount(q.Target, u) != nil {
			p.result(q.Op, "Ошибка записи", false)
			return true
		}
		events.record("user", s.id, p.id, q.Op, q.Target)
		s.presence()
	case "style", "brand":
		s := c.space
		if !s.isAdmin(c.id) {
			p.result(q.Op, "Нет прав", false)
			return true
		}
		if q.Op == "brand" {
			msg := s.appearance(q.Target, q.Text)
			p.result(q.Op, msg, msg == "Оформление обновлено")
			return true
		}
		name := strings.TrimSpace(q.Name)
		if !validName(name) || q.Color < 0 || q.Color > 10 || q.BannerColor < 0 || q.BannerColor > 10 || h.rooms[key(name)] != nil && h.rooms[key(name)] != s {
			p.result(q.Op, "Проверьте название и цвета", false)
			return true
		}
		if q.ChatName != "" && !validName(q.ChatName) || q.VoiceName != "" && !validName(q.VoiceName) {
			p.result(q.Op, "Проверьте названия каналов", false)
			return true
		}
		old, policy := s.db.Name, s.db.Policy
		s.db.Policy.ChatName = strings.TrimSpace(q.ChatName)
		s.db.Policy.VoiceName = strings.TrimSpace(q.VoiceName)
		s.db.Name = name
		s.db.Policy.Color = q.Color
		s.db.Policy.BannerColor = q.BannerColor
		if s.saveSettings("") != nil {
			s.db.Name = old
			s.db.Policy = policy
			p.result(q.Op, "Ошибка записи", false)
			return true
		}
		delete(h.rooms, key(old))
		h.rooms[key(name)] = s
		s.broadcast(s.brandEvent())
		s.presence()
		p.result(q.Op, "Сохранено", true)
		events.record("user", s.id, p.id, q.Op, "оформление")
	case "view":
		c.snapshot(q)
	case "history":
		if c.visibleRoom && len(q.Query) <= 8192 && len(q.Sender) <= 512 {
			c.send(wire(historyPage(c.db.History, q)))
		}
	case "voice":
		if q.Value && !c.browser {
			c.online[c.id] = c
		}
		if len(data) <= 270000 {
			c.handleRequest(q)
		}
	case "getBanner", "typing", "boxes", "rtc", "stillDone", "watch", "chat", "limit", "mute", "deaf", "camera", "share", "deleteMessage":
		if len(data) <= 270000 {
			c.handleRequest(q)
		}
	default:
		p.result(q.Op, "Неизвестная команда", false)
	}
	return true
}
