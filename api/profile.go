package main

import (
	"bytes"
	"encoding/base64"
	"golang.org/x/crypto/bcrypt"
	"image/jpeg"
	"os"
	"strings"
	"time"
)

func (p *peer) result(action, msg string, ok bool) {
	if !ok {
		events.record("error", p.space.id, p.id, action, "действие отклонено")
	}
	p.send(wire(M{"op": "profileResult", "action": action, "ok": ok, "text": msg}))
}
func (p *peer) password(q request) {
	s := p.space

	id := q.Target
	if id == "" {
		id = p.id
	}
	fail := func(s string) { p.result("password", s, false) }
	u, exists := s.db.Users[id]
	if !exists || id != p.id {
		fail("Недостаточно прав")
		return
	}
	if len(q.Password) < 8 || len(q.Password) > 72 {
		fail("Пароль должен занимать от 8 до 72 байт")
		return
	}
	if time.Since(p.changed) < 2*time.Second {
		fail("Повторите через пару секунд")
		return
	}
	p.changed = time.Now()
	select {
	case slots <- struct{}{}:
		defer func() { <-slots }()
	default:
		fail("Сервер занят")
		return
	}
	// Password hashing must not stall voice packets.
	s.mu.Unlock()
	verified := id != p.id || bcrypt.CompareHashAndPassword([]byte(u.Hash), []byte(q.Text)) == nil
	var h []byte
	var e error
	if verified {
		h, e = bcrypt.GenerateFromPassword([]byte(q.Password), 11)
	}
	s.mu.Lock()
	if !p.attached() || s.db.Users[p.id].Banned {
		return
	}
	if !verified {
		fail("Текущий пароль неверен")
		return
	}
	before := s.db.Users[id]
	if e != nil || before.Hash != u.Hash {
		fail("Повторите смену пароля")
		return
	}
	u = before
	u.Hash = string(h)
	u.Grants = nil
	s.db.Users[id] = u
	if s.save() != nil {
		s.db.Users[id] = before
		fail("Ошибка сохранения")
		return
	}
	if other := s.online[id]; other != nil && other != p {
		other.Close()
	}
	p.result("password", "Пароль изменён", true)
	p.send(nil)
}
func (p *peer) nickname(name string) {
	s := p.space

	name = strings.TrimSpace(name)
	if len([]rune(name)) < 2 || len([]rune(name)) > 32 || strings.ContainsAny(name, "\r\n\t") {
		p.result("nickname", "Введите от 2 до 32 символов", false)
		return
	}
	for id, v := range s.db.Users {
		if id != p.id && strings.EqualFold(v.Name, name) {
			p.result("nickname", "Имя уже занято", false)
			return
		}
	}
	old := s.db.Users[p.id]
	u := old
	u.Name = name
	s.db.Users[p.id] = u
	if s.save() != nil {
		s.db.Users[p.id] = old
		p.result("nickname", "Ошибка записи", false)
		return
	}
	p.result("nickname", "Имя изменено", true)
	s.presence()
}
func imageDir(kind string) string {
	if kind == "userBanner" {
		return "banners/"
	}
	return "avatars/"
}
func (s *space) imageEvent(id, kind string) []byte {
	root := s.root
	if s.unified {
		root = "accounts/"
	}
	data, _ := os.ReadFile(root + imageDir(kind) + id + ".jpg")
	return wire(M{"op": kind, "id": id, "data": base64.StdEncoding.EncodeToString(data)})
}
func (p *peer) image(kind, encoded string) {
	w, h := 512, 512
	label := "Аватар обновлён"
	if kind == "userBanner" {
		w, h = 1200, 600
		label = "Баннер обновлён"
	}
	s := p.space

	raw, e := base64.StdEncoding.DecodeString(encoded)
	cfg, err := jpeg.DecodeConfig(bytes.NewReader(raw))
	if len(encoded) > 0 && (e != nil || len(raw) > 192<<10 || err != nil || cfg.Width > w || cfg.Height > h) {
		p.result(kind, "Неверный формат изображения", false)
		return
	}
	if encoded != "" {
		if _, e = jpeg.Decode(bytes.NewReader(raw)); e != nil {
			p.result(kind, "Повреждённое изображение", false)
			return
		}
	}
	path := s.root + imageDir(kind) + p.id + ".jpg"
	if encoded == "" {
		e = os.Remove(path)
		if os.IsNotExist(e) {
			e = nil
		}
	} else {
		if e = os.MkdirAll(s.root+imageDir(kind), 0700); e == nil {
			e = os.WriteFile(path+".tmp", raw, 0600)
		}
		if e == nil {
			e = os.Rename(path+".tmp", path)
		}
	}
	if e != nil {
		p.result(kind, "Ошибка записи", false)
		return
	}
	if kind == "avatar" && s.id != rootID {
		s.broadcast(s.imageEvent(p.id, kind))
	} else {
		p.send(s.imageEvent(p.id, kind))
	}
	p.result(kind, label, true)
}
