package main

import (
	"bufio"
	"encoding/json"
	"log"
	"os"
	"strconv"
	"strings"
	"sync"
	"time"
)

type rotation struct{ MB, Days, Files int }
type entry struct {
	Time                              int64
	Kind, Room, Actor, Action, Result string
}
type journal struct {
	sync.Mutex
	policy rotation
	recent []entry
	size   int64
	last   time.Time
	ready  bool
}

var events journal

func (r rotation) valid() bool {
	return r.MB >= 1 && r.MB <= 64 && r.Days >= 1 && r.Days <= 365 && r.Files >= 1 && r.Files <= 20
}
func logPath(i int) string {
	if i == 0 {
		return "logs/current.jsonl"
	}
	return "logs/archive-" + strconv.Itoa(i) + ".jsonl"
}
func (j *journal) remember(e entry) {
	if len(j.recent) >= 2000 {
		j.recent = append([]entry{}, j.recent[100:]...)
	}
	j.recent = append(j.recent, e)
}
func (j *journal) init() error {
	if err := os.MkdirAll("logs", 0700); err != nil {
		return err
	}
	b, _ := os.ReadFile("logs/settings.json")
	json.Unmarshal(b, &j.policy)
	if !j.policy.valid() {
		j.policy = rotation{4, 14, 5}
	}
	if info, e := os.Stat(logPath(0)); e == nil {
		j.size = info.Size()
		j.last = info.ModTime()
	}
	j.prune(time.Now())
	for i := j.policy.Files; i >= 0; i-- {
		f, e := os.Open(logPath(i))
		if e != nil {
			continue
		}
		if info, err := f.Stat(); err == nil && info.Size() > 1<<20 {
			f.Seek(-1<<20, 2)
		}
		scanner := bufio.NewScanner(f)
		for scanner.Scan() {
			var v entry
			if json.Unmarshal(scanner.Bytes(), &v) == nil {
				j.remember(v)
			}
		}
		f.Close()
	}
	j.ready = true
	return nil
}
func (j *journal) rotate() error {
	for i := j.policy.Files; i > 0; i-- {
		if e := os.Rename(logPath(i-1), logPath(i)); e != nil && !os.IsNotExist(e) {
			return e
		}
	}
	j.size = 0
	return nil
}
func (j *journal) prune(now time.Time) {
	cutoff := now.AddDate(0, 0, -j.policy.Days)
	if j.size > 0 && (j.size >= int64(j.policy.MB)<<20 || j.last.YearDay() != now.YearDay() || j.last.Year() != now.Year()) {
		if e := j.rotate(); e != nil {
			log.Print("rotation failed")
		}
	}
	for i := 1; i <= 20; i++ {
		if v, e := os.Stat(logPath(i)); e == nil && (i > j.policy.Files || v.ModTime().Before(cutoff)) {
			os.Remove(logPath(i))
		}
	}
	for len(j.recent) > 0 && j.recent[0].Time < cutoff.UnixMilli() {
		j.recent = j.recent[1:]
	}
}
func (j *journal) record(kind, room, actor, action, result string) {
	j.Lock()
	defer j.Unlock()
	if !j.ready {
		return
	}
	now := time.Now()
	v := entry{now.UnixMilli(), kind, room, actor, action, result}
	b, _ := json.Marshal(v)
	b = append(b, 10)
	if j.size > 0 && (j.size+int64(len(b)) > int64(j.policy.MB)<<20 || j.last.YearDay() != now.YearDay() || j.last.Year() != now.Year()) {
		if e := j.rotate(); e != nil {
			log.Print("rotation failed")
			return
		}
		j.prune(now)
	}
	j.last = now
	j.remember(v)
	f, e := os.OpenFile(logPath(0), os.O_CREATE|os.O_APPEND|os.O_WRONLY, 0600)
	if e != nil {
		log.Print("cannot open journal")
		return
	}
	n, e := f.Write(b)
	f.Close()
	j.size += int64(n)
	if e != nil {
		log.Print("journal write failed")
	}
}
func (j *journal) view(q request) M {
	j.Lock()
	defer j.Unlock()
	status := ""
	if q.Op == "rotation" {
		if !q.Rotation.valid() {
			status = "Проверьте параметры ротации"
		} else {
			b, _ := json.Marshal(q.Rotation)
			if os.WriteFile("logs/settings.tmp", b, 0600) != nil || os.Rename("logs/settings.tmp", "logs/settings.json") != nil {
				status = "Ошибка сохранения"
			} else {
				j.policy = q.Rotation
				j.prune(time.Now())
				status = "Ротация обновлена"
			}
		}
	}
	rows := []entry{}
	term := strings.ToLower(strings.TrimSpace(q.Text))
	for i := len(j.recent) - 1; i >= 0 && len(rows) < 300; i-- {
		v := j.recent[i]
		if q.Server != "" && q.Server != v.Room || q.Feature != "" && q.Feature != v.Kind || !strings.Contains(strings.ToLower(v.Actor+" "+v.Action+" "+v.Result), term) {
			continue
		}
		rows = append(rows, v)
	}
	return M{"op": "diagnostics", "logs": rows, "rotation": j.policy, "message": status}
}
func (j *journal) maintain() {
	for {
		time.Sleep(time.Hour)
		j.Lock()
		j.prune(time.Now())
		j.Unlock()
	}
}
func auditAction(q request, room, user string) {
	switch q.Op {
	case "putFile", "getFile", "cancelFile", "password", "color", "nickname", "avatar", "deaf", "voice", "mute", "share", "camera", "chat", "kick", "ban", "unban", "deleteSelf", "deleteMessage", "limit", "invite", "createAccount", "deleteAccount", "admin":
		result := "запрос"
		switch q.Op {
		case "voice", "mute", "deaf", "camera", "share":
			if q.Value {
				result = "включение"
			} else {
				result = "выключение"
			}
		}
		events.record("user", room, user, q.Op, result)
	}
}
