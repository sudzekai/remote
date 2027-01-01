package main

import (
	"bytes"
	"encoding/base64"
	"image"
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
	if s.unified && s.id != rootID && id == *admin {
		s.db.Users[id] = u
		return nil
	}
	data, e := s.memberData(u)
	if e != nil {
		return e
	}
	if s.id == rootID {
		_, e = s.sql.Exec("UPDATE remote_accounts SET profile=? WHERE login=?", data, id)
	} else {
		_, e = s.sql.Exec("UPDATE remote_members SET profile=? WHERE server_id=? AND login=?", data, s.id, id)
	}
	if e == nil {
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
	return wire(M{"op": "appearance", "color": s.db.Policy.Color, "bannerColor": s.db.Policy.BannerColor, "icon": s.brand.Icon, "banner": s.brand.Banner})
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
	if target == "icon" && s.unified {
		s.iconPreview = thumbnail(b.Icon)
		s.broadcast(wire(M{"op": "roomIcon", "icon": s.iconPreview}))
	}
	s.broadcast(s.brandEvent())
	return "Оформление обновлено"
}
func thumbnail(encoded string) string {
	if encoded == "" {
		return ""
	}
	raw, e := base64.StdEncoding.DecodeString(encoded)
	if e != nil {
		return ""
	}
	src, e := jpeg.Decode(bytes.NewReader(raw))
	if e != nil {
		return ""
	}
	b := src.Bounds()
	dst := image.NewRGBA(image.Rect(0, 0, 40, 40))
	for y := 0; y < 40; y++ {
		for x := 0; x < 40; x++ {
			dst.Set(x, y, src.At(b.Min.X+x*b.Dx()/40, b.Min.Y+y*b.Dy()/40))
		}
	}
	var out bytes.Buffer
	if jpeg.Encode(&out, dst, nil) != nil {
		return ""
	}
	return base64.StdEncoding.EncodeToString(out.Bytes())
}
