package main

import (
	"bufio"
	"encoding/json"
	"golang.org/x/crypto/bcrypt"
	"maps"
	"net"
	"os"
	"sort"
	"strings"
	"time"
)

func (h *catalog) control(c net.Conn, scan *bufio.Scanner, q request) {
	send := func(m M) bool {
		c.SetWriteDeadline(time.Now().Add(10 * time.Second))
		_, e := c.Write(wire(m))
		return e == nil
	}
	select {
	case slots <- struct{}{}:
	default:
		send(M{"op": "error", "text": "API занят"})
		return
	}
	h.mu.RLock()
	hash := h.hash
	h.mu.RUnlock()
	ok := q.Login == h.owner && bcrypt.CompareHashAndPassword([]byte(hash), []byte(q.Password)) == nil
	<-slots
	if !ok {
		events.record("error", "", "", "adminLogin", "отказ")
		send(M{"op": "error", "text": "Нужны учётные данные создателя API"})
		return
	}
	q = request{}
	events.record("admin", "", h.owner, "adminLogin", "вход")
	defer events.record("admin", "", h.owner, "adminLogout", "выход")
	if !send(h.list("", "")) {
		return
	}
	for {
		c.SetReadDeadline(time.Now().Add(80 * time.Second))
		if !scan.Scan() || len(scan.Bytes()) > 540000 {
			return
		}
		q = request{}
		if json.Unmarshal(scan.Bytes(), &q) != nil {
			return
		}
		if q.Op == "ping" {
			if !send(M{"op": "pong"}) {
				return
			}
			continue
		}
		if q.Op == "reports" || q.Op == "deleteReport" {
			id := ""
			if q.Op == "deleteReport" && crashName.MatchString(q.Target) {
				id = q.Target
			}
			if !send(M{"op": "diagnostics", "reports": reports(id, true)}) {
				return
			}
			continue
		}
		if q.Op == "metrics" {
			if !send(M{"op": "diagnostics", "stats": statsView(), "release": release}) {
				return
			}
			continue
		}
		if q.Op == "logs" || q.Op == "rotation" {
			if len(q.Text) > 128 {
				q.Text = ""
			}
			snapshot := events.view(q)
			if q.Op == "rotation" {
				events.record("admin", "", h.owner, "rotation", snapshot["message"].(string))
			}
			if !send(snapshot) {
				return
			}
			continue
		}
		id, msg := h.manage(q)
		switch q.Op {
		case "globalBan", "registration", "addMember", "removeMember", "rootInvite", "create", "configure", "appearance", "remove", "reset", "setAdmin", "clear", "stop", "videoLimits", "storage", "eraseFiles":
			kind := "admin"
			if strings.HasPrefix(msg, "Ошибка") || strings.HasPrefix(msg, "Не удалось") {
				kind = "error"
			}
			scope := id
			if scope == "" && len(q.Server) <= 32 {
				scope = q.Server
			}
			if q.Op == "rootInvite" {
				msgForLog := "выдача приглашения"
				events.record(kind, scope, h.owner, q.Op, msgForLog)
			} else {
				events.record(kind, scope, h.owner, q.Op, msg)
			}
		}
		if !send(h.list(id, msg)) {
			return
		}
	}
}
func (h *catalog) list(id, msg string) M {
	h.mu.RLock()
	defer h.mu.RUnlock()
	list := []M{}
	for _, s := range h.rooms {
		s.mu.Lock()
		item := M{"id": s.id, "color": s.db.Policy.Color, "preview": s.iconPreview, "name": s.db.Name, "mode": s.mode(), "closed": s.db.Closed, "users": len(s.db.Users), "online": len(s.online)}
		if s.unified {
			total, online := 0, 0
			for login, m := range s.db.Users {
				if login != h.owner && !m.Left && !m.Banned {
					total++
					if s.online[login] != nil {
						online++
					}
				}
			}
			item["users"] = total
			item["online"] = online
		}
		if s.id == id {
			users := []M{}
			for login, u := range s.db.Users {
				if s.unified && (login == h.owner || u.Left && !u.Banned) {
					continue
				}
				m := s.member(login)
				m["banned"] = u.Banned
				users = append(users, m)
			}
			sort.Slice(users, func(i, j int) bool { return users[i]["id"].(string) < users[j]["id"].(string) })
			item["members"] = users
			item["storage"] = s.inventory()
			item["video"] = s.videoConfig()
			item["icon"] = s.brand.Icon
			item["banner"] = s.brand.Banner
		}
		s.mu.Unlock()
		list = append(list, item)
	}
	sort.Slice(list, func(i, j int) bool { return list[i]["name"].(string) < list[j]["name"].(string) })
	response := M{"op": "catalog", "rooms": list, "id": id, "text": msg}
	if h.root != nil {
		h.root.mu.Lock()
		defer h.root.mu.Unlock()
		response["accounts"] = h.accounts()
		response["registration"] = h.root.mode()
	}
	return response
}
func (h *catalog) manage(q request) (string, string) {
	id := q.Server
	name := strings.TrimSpace(q.Name)
	if q.Op == "list" {
		return id, ""
	}
	const failed = "Не удалось сохранить изменения"
	var hash []byte
	if q.Op == "create" && h.root == nil || q.Op == "reset" {
		if len(q.Password) < 8 || len(q.Password) > 72 {
			return id, "Пароль должен занимать 8–72 байта"
		}
		select {
		case slots <- struct{}{}:
		default:
			return id, "API занят"
		}
		var err error
		hash, err = bcrypt.GenerateFromPassword([]byte(q.Password), 11)
		<-slots
		if err != nil {
			return id, failed
		}
	}
	h.mu.Lock()
	defer h.mu.Unlock()
	if h.root != nil {
		h.root.mu.Lock()
		defer h.root.mu.Unlock()
		defer h.refreshDirectories("")
		switch q.Op {
		case "reset", "globalBan", "registration", "addMember", "removeMember", "rootInvite":
			return id, h.globalAction(q, string(hash))
		}
	}
	var s *space
	for _, candidate := range h.rooms {
		if candidate.id == id {
			s = candidate
			break
		}
	}
	if q.Op == "create" || q.Op == "configure" {
		if q.Mode != "" && q.Mode != "open" && q.Mode != "closed" && q.Mode != "invite" {
			return id, "Неизвестный режим"
		}
		if q.Mode != "" {
			q.Value = q.Mode == "closed"
		}
		if !validName(name) {
			return id, "Укажите имя до 40 символов"
		}
		if other := h.rooms[key(name)]; other != nil && (q.Op == "create" || other != s) {
			return id, "Это имя уже занято"
		}
	}
	if q.Op == "create" {
		s = newSpace(h.sql, newID(), state{Name: name, Closed: q.Value, Users: map[string]account{h.owner: newAccount(h.owner, string(hash))}})
		if h.root != nil {
			s.unified = true
			s.db.Users = map[string]account{}
			if h.project(s) != nil {
				return id, failed
			}
		}
		s.db.Policy.InviteOnly = q.Mode == "invite"
		if s.write(true) != nil {
			return id, failed
		}
		h.rooms[key(name)] = s
		return s.id, "Сервер создан"
	}
	if s == nil {
		return "", "Сервер не найден"
	}
	s.mu.Lock()
	defer s.mu.Unlock()
	switch q.Op {
	case "videoLimits":
		l := q.Video
		if l.FPS < 5 || l.FPS > 60 || l.Height < 360 || l.Height > 1440 || l.Mbps < 1 || l.Mbps > 20 || l.Idle < 0 || l.Idle > 1440 {
			return id, "Проверьте ограничения трансляции"
		}
		old := s.db.Policy.Video
		s.db.Policy.Video = l
		if s.saveSettings("") != nil {
			s.db.Policy.Video = old
			return id, failed
		}
		for _, p := range s.online {

			p.activeAt = time.Now()
		}
		s.presence()
		return id, "Ограничения обновлены"
	case "storage":
		return id, s.clean(q.Storage, nil, time.Now())
	case "eraseFiles":
		return id, s.clean(s.limits(), q.Files, time.Now())
	case "appearance":
		return id, s.appearance(q.Target, q.Text)
	case "configure":
		old, closed, policy := s.db.Name, s.db.Closed, s.db.Policy
		if q.Mode != "" {
			s.db.Policy.InviteOnly = q.Mode == "invite"
		}
		if !s.db.Policy.InviteOnly || q.Value {
			s.db.Policy.Codes = nil
		}
		s.db.Name = name
		s.db.Closed = q.Value
		if s.saveSettings("") != nil {
			s.db.Name = old
			s.db.Closed = closed
			s.db.Policy = policy
			return id, failed
		}
		delete(h.rooms, key(old))
		h.rooms[key(name)] = s
	case "remove":
		if name != s.db.Name {
			return id, "Для удаления введите точное имя сервера"
		}
		if s.unified {
			s.trackCalls(time.Now(), true)
		}
		tx, e := h.sql.Begin()
		if e != nil {
			return id, failed
		}
		defer tx.Rollback()
		var archived map[string]account
		if s.unified {
			archived = maps.Clone(h.root.db.Users)
			for login, m := range s.db.Users {
				a := archived[login]
				a.Messages += m.Messages
				a.VoiceMS += m.VoiceMS
				archived[login] = a
			}
			temp := globalSpace(h.sql)
			temp.db.Users = archived
			if temp.persistRoot(tx) != nil {
				return id, failed
			}
		}
		for _, query := range []string{"DELETE FROM remote_stats WHERE server_id=?", "DELETE FROM remote_registration WHERE server_id=?", "DELETE FROM remote_brand WHERE server_id=?", "DELETE FROM remote_members WHERE server_id=?", "DELETE FROM remote_messages WHERE server_id=?", "DELETE FROM remote_servers WHERE id=?"} {
			if _, e = tx.Exec(query, id); e != nil {
				return id, failed
			}
		}
		if e = tx.Commit(); e != nil {
			return id, failed
		}
		s.deleted = true
		if s.unified {
			h.root.db.Users = archived
			for p := range s.clients {
				p.send(wire(M{"op": "revoked"}))
				s.detach(p)
			}
		}
		delete(h.rooms, key(name))
		for _, p := range s.online {
			p.Close()
		}
		for _, m := range s.db.History {
			s.eraseFile(m)
		}
		for uid := range s.db.Users {
			if valid.MatchString(uid) {
				os.Remove(s.root + "banners/" + uid + ".jpg")
				os.Remove(s.root + "avatars/" + uid + ".jpg")
			}
		}
		return "", "Сервер удалён"
	case "reset", "setAdmin":
		u, ok := s.db.Users[q.Target]
		if !ok || u.Left || q.Target == h.owner && q.Op == "setAdmin" || q.Op == "setAdmin" && u.Banned {
			return id, "Действие недоступно"
		}
		old := u
		if q.Op == "reset" {
			u.Hash = string(hash)
			u.Grants = nil
		} else {
			u.Admin = q.Value
		}
		s.db.Users[q.Target] = u
		if s.save() != nil {
			s.db.Users[q.Target] = old
			return id, failed
		}
		if t := s.online[q.Target]; q.Op == "reset" && t != nil {
			t.Close()
		}
	case "clear":
		history := s.db.History
		s.db.History = nil
		if s.save() != nil {
			s.db.History = history
			return id, failed
		}
		for _, m := range history {
			s.eraseFile(m)
		}
		s.broadcast(wire(M{"op": "clear"}))
	case "stop":
		for _, p := range s.online {
			p.screen = false
		}
	default:
		return id, "Неизвестная команда"
	}
	s.presence()
	return id, "Изменения сохранены"
}
