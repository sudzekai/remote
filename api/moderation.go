package main

import (
	"crypto/sha256"
	"database/sql"
	"encoding/hex"
	"encoding/json"
	"golang.org/x/crypto/bcrypt"
	"maps"
	"os"
	"strings"
	"time"
)

type registrationPolicy struct {
	ChatName, VoiceName string
	Color, BannerColor  int
	RegistrationClosed  bool
	Invitations         map[string]roomTicket
	Video               videoLimits
	Storage             storageLimits
	InviteOnly          bool
	Codes               map[string]int64
}

func (s *space) mode() string {
	if s.db.Closed {
		return "closed"
	}
	if s.db.Policy.InviteOnly {
		return "invite"
	}
	return "open"
}
func (s *space) writePolicy(tx *sql.Tx) error {
	data, e := json.Marshal(s.db.Policy)
	if e != nil {
		return e
	}
	if _, e = tx.Exec("DELETE FROM remote_registration WHERE server_id=?", s.id); e != nil {
		return e
	}
	_, e = tx.Exec("INSERT INTO remote_registration(server_id,policy) VALUES(?,?)", s.id, data)
	return e
}
func codeKey(raw string) string {
	digest := sha256.Sum256([]byte(strings.ToLower(strings.TrimSpace(raw))))
	return hex.EncodeToString(digest[:])
}
func (s *space) register(q request, hash string, staff bool) string {
	if s.deleted || staff != s.db.Closed {
		return "Режим регистрации изменился"
	}
	if !valid.MatchString(q.Login) || len([]rune(q.Name)) < 2 || len([]rune(q.Name)) > 32 || strings.ContainsAny(q.Name, "\r\n\t") {
		return "Проверьте логин и имя"
	}
	if _, ok := s.db.Users[q.Login]; ok {
		return "Логин занят"
	}
	for _, u := range s.db.Users {
		if strings.EqualFold(u.Name, q.Name) {
			return "Имя занято"
		}
	}
	old := s.db.Policy
	if !staff && s.mode() == "invite" {
		key := codeKey(q.Code)
		if old.Codes[key] <= time.Now().UnixMilli() {
			return "Приглашение недействительно или истекло"
		}
		s.db.Policy.Codes = maps.Clone(old.Codes)
		delete(s.db.Policy.Codes, key)
	}
	u := newAccount(q.Name, hash)
	if s.id == rootID {
		u.UID = newID()
	}
	s.db.Users[q.Login] = u
	if s.save() != nil {
		delete(s.db.Users, q.Login)
		s.db.Policy = old
		return "Ошибка записи"
	}
	return ""
}
func (p *peer) invite(seconds int64) {
	if p.mode() != "invite" || seconds < 60 || seconds > 604800 {
		p.result("invite", "Проверьте режим регистрации и срок", false)
		return
	}
	now := time.Now().UnixMilli()
	old := p.db.Policy.Codes
	codes := map[string]int64{}
	for k, v := range old {
		if v > now {
			codes[k] = v
		}
	}
	if len(codes) >= 256 {
		p.result("invite", "Достигнут предел активных приглашений", false)
		return
	}
	code := newID()
	expiry := now + seconds*1000
	codes[codeKey(code)] = expiry
	p.db.Policy.Codes = codes
	if p.save() != nil {
		p.db.Policy.Codes = old
		p.result("invite", "Ошибка записи", false)
		return
	}
	p.send(wire(M{"op": "invite", "code": code, "expires": expiry}))
}
func activeLimit(until, now int64) bool { return until == -1 || until > now }
func (p *peer) restricted(feature string) bool {
	until := p.db.Users[p.id].Limits[feature]
	return until != 0 && activeLimit(until, time.Now().UnixMilli())
}
func (s *space) limitView(id string) M {
	result := M{}
	now := time.Now().UnixMilli()
	users := s.db.Users
	if !s.isAdmin(id) {
		users = map[string]account{id: s.db.Users[id]}
	}
	for login, u := range users {
		limits := M{}
		for k, v := range u.Limits {
			if activeLimit(v, now) {
				limits[k] = v
			}
		}
		if len(limits) > 0 {
			result[login] = limits
		}
	}
	return result
}
func (p *peer) setLimit(q request) {
	u, ok := p.db.Users[q.Target]
	if !ok || q.Target == p.id || q.Target == *admin || u.Admin && p.id != *admin || q.Seconds < -1 || q.Seconds > 365*86400 {
		p.result(q.Op, "Ограничение недоступно", false)
		return
	}
	switch q.Feature {
	case "voice", "text", "screen", "camera":
	default:
		p.result(q.Op, "Неизвестный тип ограничения", false)
		return
	}
	u.Limits = maps.Clone(u.Limits)
	if u.Limits == nil {
		u.Limits = map[string]int64{}
	}
	until := q.Seconds
	if until > 0 {
		until = time.Now().UnixMilli() + until*1000
	}
	if until == 0 {
		delete(u.Limits, q.Feature)
	} else {
		u.Limits[q.Feature] = until
	}
	if p.updateAccount(q.Target, u) != nil {
		p.result(q.Op, "Ошибка записи", false)
		return
	}
	if other := p.online[q.Target]; other != nil && until != 0 {
		switch q.Feature {
		case "voice":
			other.voice = false
			other.screen = false
			other.camera = false
		case "camera":
			other.camera = false
		case "screen":
			other.screen = false
		case "text":
			other.discardExpired(time.Time{})
			p.broadcast(wire(M{"op": "typing", "id": q.Target, "value": false}))
		}
	}
	p.result(q.Op, "Ограничения обновлены", true)
	p.presence()
}
func (p *peer) removeMessage(mid string) {
	for i, m := range p.db.History {
		if mid == "" || m["mid"] != mid {
			continue
		}
		if m["id"] != p.id && !p.isAdmin(p.id) {
			break
		}
		old := p.db.History
		p.db.History = append(append([]M{}, old[:i]...), old[i+1:]...)
		if p.save() != nil {
			p.db.History = old
			p.result("deleteMessage", "Ошибка записи", false)
			return
		}
		p.eraseFile(m)
		p.broadcast(wire(M{"op": "removed", "mid": mid}))
		return
	}
	p.result("deleteMessage", "Сообщение недоступно", false)
}
func (p *peer) removeAccount(id string, self bool) {
	u, ok := p.db.Users[id]
	if !ok || id == *admin || (!self && (id == p.id || u.Admin || !p.isAdmin(p.id))) || self && id != p.id {
		p.result("deleteAccount", "Нельзя удалить этот аккаунт", false)
		return
	}
	old := p.db.History
	var kept, removed []M
	for _, m := range old {
		if m["id"] == id {
			removed = append(removed, m)
		} else {
			kept = append(kept, m)
		}
	}
	p.db.History = kept
	delete(p.db.Users, id)
	if p.save() != nil {
		p.db.Users[id] = u
		p.db.History = old
		p.result("deleteAccount", "Ошибка записи", false)
		return
	}
	if t := p.online[id]; t != nil {
		delete(p.online, id)
		t.send(wire(M{"op": "accountDeleted"}))
		t.send(nil)
	}
	os.Remove(p.root + "banners/" + id + ".jpg")
	os.Remove(p.root + "avatars/" + id + ".jpg")
	for _, m := range removed {
		p.eraseFile(m)
	}
	p.broadcast(wire(M{"op": "userDeleted", "id": id}))
	p.presence()
	if !self {
		p.result("deleteAccount", "Аккаунт удалён", true)
	}
}

// Expensive password operations run outside the room lock. Recheck session and permissions afterwards.
func (p *peer) accountAction(q request) {
	creating := q.Op == "createAccount"
	old := p.db.Users[p.id]
	if creating && (!p.db.Closed || !p.isAdmin(p.id)) || !creating && p.id == *admin || len(q.Password) < 8 || len(q.Password) > 72 {
		p.result(q.Op, "Проверьте права, режим и пароль", false)
		return
	}
	select {
	case slots <- struct{}{}:
	default:
		p.result(q.Op, "Сервер занят", false)
		return
	}
	p.mu.Unlock()
	var hash []byte
	var e error
	if creating {
		hash, e = bcrypt.GenerateFromPassword([]byte(q.Password), 11)
	} else {
		e = bcrypt.CompareHashAndPassword([]byte(old.Hash), []byte(q.Password))
	}
	<-slots
	p.mu.Lock()
	current := p.db.Users[p.id]
	if p.deleted || p.online[p.id] != p || current.Banned || current.Hash != old.Hash {
		return
	}
	if e != nil {
		p.result(q.Op, "Проверьте пароль", false)
		return
	}
	if !creating {
		p.removeAccount(p.id, true)
		return
	}
	if !p.isAdmin(p.id) {
		p.result(q.Op, "Нет прав", false)
		return
	}
	q.Login = strings.ToLower(strings.TrimSpace(q.Login))
	q.Name = strings.TrimSpace(q.Name)
	if msg := p.register(q, string(hash), true); msg != "" {
		p.result(q.Op, msg, false)
		return
	}
	p.result(q.Op, "Аккаунт создан", true)
	p.presence()
}
func (p *peer) moderate(q request) bool {
	switch q.Op {
	case "deleteSelf":
		p.accountAction(q)
	case "deleteMessage":
		p.removeMessage(q.Target)
	case "limit", "invite", "createAccount", "deleteAccount":
		if !p.isAdmin(p.id) {
			p.result(q.Op, "Нет прав", false)
			return true
		}
		switch q.Op {
		case "limit":
			p.setLimit(q)
		case "invite":
			p.invite(q.Seconds)
		case "createAccount":
			p.accountAction(q)
		case "deleteAccount":
			p.removeAccount(q.Target, false)
		}
	default:
		return false
	}
	return true
}

func (p *peer) manageMember(q request) bool {
	s := p.space
	if !s.isAdmin(p.id) {
		return false
	}

	u, ok := s.db.Users[q.Target]
	if !ok || q.Target == *admin || q.Target == p.id || (u.Admin && p.id != *admin) {
		return false
	}
	if q.Op != "kick" {
		previous := u
		u.Banned = q.Op == "ban"
		if u.Banned {
			u.Grants = nil
			u.Admin = false
		}
		s.db.Users[q.Target] = u
		if s.save() != nil {
			s.db.Users[q.Target] = previous
			events.record("error", s.id, p.id, "moderation", "ошибка записи")
			return false
		}
	}
	if t := s.online[q.Target]; t != nil && q.Op != "unban" {
		if q.Op == "kick" && !s.revokeGrant(q.Target, t.sid) {
			return false
		}
		delete(s.online, q.Target)
		t.voice = false
		t.screen = false
		t.camera = false
		s.visit(q.Target)
		t.Close()
	}
	return true
}
