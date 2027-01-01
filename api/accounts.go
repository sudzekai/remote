package main

import (
	"strings"
	"time"

	"golang.org/x/crypto/bcrypt"
)

type account struct {
	UID                   string `json:",omitempty"`
	Left                  bool   `json:",omitempty"`
	Read                  int64  `json:",omitempty"`
	Alerts, ChannelAlerts int
	MutedUntil            int64            `json:",omitempty"`
	Grants                map[string]grant `json:",omitempty"`
	VoiceMS, Messages     int64
	Limits                map[string]int64
	Color                 int
	Created, LastSeen     int64
	Name, Hash            string
	Banned                bool
	Admin                 bool
}
type state struct {
	Policy  registrationPolicy
	Name    string
	Closed  bool
	Users   map[string]account
	History []M
}

func (s *space) auth(q request, verified *string) string {
	select {
	case slots <- struct{}{}:
		defer func() { <-slots }()
	default:
		return "Сервер занят"
	}
	if !valid.MatchString(q.Login) || len(q.Password) < 8 || len(q.Password) > 72 {
		return "Логин 3–32 (a-z, 0-9, _.-), пароль 8–72 байта"
	}
	s.mu.Lock()
	u, found := s.db.Users[q.Login]
	if u.Banned {
		s.mu.Unlock()
		return "Доступ закрыт"
	}
	if q.Op == "register" {
		if s.deleted || s.db.Closed {
			s.mu.Unlock()
			return "Регистрация закрыта"
		}
		if s.db.Policy.InviteOnly && s.db.Policy.Codes[codeKey(q.Code)] <= time.Now().UnixMilli() {
			s.mu.Unlock()
			return "Приглашение недействительно или истекло"
		}
	}
	s.mu.Unlock()
	if q.Op == "register" {
		q.Name = strings.TrimSpace(q.Name)
		if len([]rune(q.Name)) < 2 || len([]rune(q.Name)) > 32 || strings.ContainsAny(q.Name, "\r\n\t") {
			return "Имя от 2 до 32 символов"
		}
		if found {
			return "Логин занят"
		}
		h, e := bcrypt.GenerateFromPassword([]byte(q.Password), 11)
		if e != nil {
			return "Ошибка регистрации"
		}
		s.mu.Lock()
		defer s.mu.Unlock()
		if s.deleted || s.db.Closed {
			return "Регистрация закрыта"
		}
		if msg := s.register(q, string(h), false); msg != "" {
			return msg
		}
		*verified = string(h)
	} else if q.Op != "login" || !found || bcrypt.CompareHashAndPassword([]byte(u.Hash), []byte(q.Password)) != nil {
		return "Неверный логин или пароль"
	} else {
		*verified = u.Hash
	}
	return ""
}
