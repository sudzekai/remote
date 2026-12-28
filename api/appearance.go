package main

import (
	"bytes"
	"encoding/base64"
	"encoding/json"
	"image/jpeg"
	"log"
	"math/rand/v2"
	"time"
)

type branding struct{ Icon, Banner string }

func randomColor() int { return 1 + rand.IntN(10) }
func newAccount(name, hash string) account {
	return account{Name: name, Hash: hash, Color: randomColor(), Created: time.Now().UnixMilli()}
}

// Called while holding the room lock or before publishing the room.
func (s *space) updateAccount(id string, u account) error {
	data, e := json.Marshal(u)
	if e != nil {
		return e
	}
	if _, e = s.sql.Exec("UPDATE remote_members SET profile=? WHERE server_id=? AND login=?", data, s.id, id); e == nil {
		s.db.Users[id] = u
	}
	return e
}
func (s *space) visit(id string) {
	u := s.db.Users[id]
	u.LastSeen = time.Now().UnixMilli()
	if s.updateAccount(id, u) != nil {
		log.Print("cannot save last visit")
	}
}
func (p *peer) setColor(n int) {
	if n < 1 || n > 10 {
		p.result("color", "Выберите цвет из палитры", false)
		return
	}
	u := p.db.Users[p.id]
	u.Color = n
	if p.updateAccount(p.id, u) != nil {
		p.result("color", "Не удалось сохранить цвет", false)
		return
	}
	p.result("color", "Цвет обновлён", true)
	p.presence()
}
func (s *space) brandEvent() []byte {
	return wire(M{"op": "appearance", "icon": s.brand.Icon, "banner": s.brand.Banner})
}
func (s *space) appearance(target, encoded string) string {
	width, height, limit := 512, 512, 192<<10
	if target == "banner" {
		width, height, limit = 1200, 600, 384<<10
	} else if target != "icon" {
		return "Неизвестный вид изображения"
	}
	if encoded != "" {
		raw, e := base64.StdEncoding.DecodeString(encoded)
		cfg, err := jpeg.DecodeConfig(bytes.NewReader(raw))
		if e != nil || len(raw) > limit || err != nil || cfg.Width > width || cfg.Height > height {
			return "Недопустимый размер или формат изображения"
		}
		if _, e = jpeg.Decode(bytes.NewReader(raw)); e != nil {
			return "Повреждённое изображение"
		}
	}
	b := s.brand
	if target == "icon" {
		b.Icon = encoded
	} else {
		b.Banner = encoded
	}
	const failure = "Ошибка сохранения оформления"
	tx, e := s.sql.Begin()
	if e != nil {
		return failure
	}
	defer tx.Rollback()
	if _, e = tx.Exec("DELETE FROM remote_brand WHERE server_id=?", s.id); e != nil {
		return failure
	}
	if _, e = tx.Exec("INSERT INTO remote_brand (server_id,icon,banner) VALUES (?,?,?)", s.id, b.Icon, b.Banner); e != nil {
		return failure
	}
	if tx.Commit() != nil {
		return failure
	}
	s.brand = b
	s.broadcast(s.brandEvent())
	return "Оформление обновлено"
}
