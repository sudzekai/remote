package main

import (
	"crypto/rand"
	"database/sql"
	"encoding/hex"
	"encoding/json"
	"errors"
	"fmt"
	"github.com/go-sql-driver/mysql"
	w "github.com/pion/webrtc/v4"
	"golang.org/x/crypto/bcrypt"
	_ "modernc.org/sqlite"
	"os"
	"path/filepath"
	"strings"
	"sync"
)

type space struct {
	uploads      map[string]*partialUpload
	iconPreview  string
	clients      map[*peer]bool
	unified      bool
	voiceEpoch   string
	voiceMembers map[string][]byte
	calls        callStats
	brand        branding
	id, root     string
	db           state
	mu           sync.Mutex
	online       map[string]*peer
	deleted      bool
	sql          *sql.DB
}
type catalog struct {
	upgrades    connectionSet
	root        *space
	mediaAPI    *w.API
	mu          sync.RWMutex // Always lock the catalog before a space.
	sql         *sql.DB
	rooms       map[string]*space
	owner, hash string
}

func key(name string) string { return strings.ToLower(strings.TrimSpace(name)) }
func validName(s string) bool {
	return key(s) != "" && len([]rune(s)) <= 40 && !strings.ContainsAny(s, "\x00\r\n\t")
}
func newID() string { var id [16]byte; rand.Read(id[:]); return hex.EncodeToString(id[:]) }
func newSpace(db *sql.DB, id string, s state) *space {
	root := ""
	if id != "legacy" {
		root = filepath.Join("servers", id) + string(os.PathSeparator)
	}
	return &space{id: id, root: root, db: s, sql: db, online: map[string]*peer{}}
}
func openStore(engine, dsn string) (*catalog, error) {
	if engine == "mysql" {
		cfg, e := mysql.ParseDSN(dsn)
		if e != nil || cfg.DBName == "" {
			return nil, errors.New("invalid MySQL DSN")
		}
		if cfg.Params == nil {
			cfg.Params = map[string]string{}
		}
		cfg.Params["charset"] = "utf8mb4"
		dsn = cfg.FormatDSN()
	} else if engine != "sqlite" || dsn == "" {
		return nil, errors.New("use -db sqlite or -db mysql with a database")
	}
	d, e := sql.Open(engine, dsn)
	if e != nil {
		return nil, e
	}
	d.SetMaxOpenConns(1)
	if engine == "sqlite" {
		if _, e = d.Exec("PRAGMA busy_timeout=5000"); e != nil {
			d.Close()
			return nil, e
		}
	}
	h := &catalog{sql: d, rooms: make(map[string]*space)}
	if e = h.load(); e != nil {
		d.Close()
		return nil, e
	}
	return h, nil
}
func (h *catalog) load() error {
	// DDL is idempotent on both engines, including MySQL with implicit DDL commits.
	if _, e := h.sql.Exec("CREATE TABLE IF NOT EXISTS remote_control (singleton INTEGER PRIMARY KEY, revision INTEGER NOT NULL, owner_login VARCHAR(32) NOT NULL, owner_hash VARCHAR(100) NOT NULL)"); e != nil {
		return e
	}
	var rev int
	e := h.sql.QueryRow("SELECT revision,owner_login,owner_hash FROM remote_control WHERE singleton=1").Scan(&rev, &h.owner, &h.hash)
	if e != nil && e != sql.ErrNoRows {
		return e
	}
	if rev > 2 {
		return errors.New("newer database revision")
	}
	if rev == 0 {
		for _, ddl := range []string{
			"CREATE TABLE IF NOT EXISTS remote_servers (id VARCHAR(32) PRIMARY KEY,name_key VARBINARY(180) NOT NULL UNIQUE,display_name VARBINARY(180) NOT NULL,closed INTEGER NOT NULL)",
			"CREATE TABLE IF NOT EXISTS remote_members (server_id VARCHAR(32) NOT NULL,login VARCHAR(32) NOT NULL,profile BLOB NOT NULL,PRIMARY KEY(server_id,login))",
			"CREATE TABLE IF NOT EXISTS remote_messages (server_id VARCHAR(32) NOT NULL,seq INTEGER NOT NULL,content MEDIUMBLOB NOT NULL,PRIMARY KEY(server_id,seq))",
		} {
			if _, e = h.sql.Exec(ddl); e != nil {
				return e
			}
		}
		_, stateErr := os.Stat("state.json")
		if e = h.importLegacy(); e != nil {
			return e
		}
		if os.IsNotExist(stateErr) && h.owner == "admin" {
			if e = h.bootstrapRoot(); e != nil {
				return e
			}
			rev = 2
		}
	}
	if h.owner != *admin && !(rev == 2 && h.owner == "admin" && *migrationFile != "") {
		return errors.New("configured creator differs from database owner")
	}
	if _, e = h.sql.Exec("CREATE TABLE IF NOT EXISTS remote_registration (server_id VARCHAR(32) PRIMARY KEY,policy MEDIUMBLOB NOT NULL)"); e != nil {
		return e
	}
	if _, e = h.sql.Exec("CREATE TABLE IF NOT EXISTS remote_brand (server_id VARCHAR(32) PRIMARY KEY,icon MEDIUMBLOB NOT NULL,banner MEDIUMBLOB NOT NULL)"); e != nil {
		return e
	}
	if _, e = h.sql.Exec("CREATE TABLE IF NOT EXISTS remote_stats (server_id VARCHAR(32) PRIMARY KEY, voice_ms BIGINT NOT NULL, messages BIGINT NOT NULL)"); e != nil {
		return e
	}
	if rev == 2 {
		if err := h.loadRoot(); err != nil {
			return err
		}
	}
	rows, e := h.sql.Query("SELECT id,display_name,closed FROM remote_servers")
	if e != nil {
		return e
	}
	defer rows.Close()
	for rows.Next() {
		var id, name string
		var closed bool
		if e = rows.Scan(&id, &name, &closed); e != nil {
			return e
		}
		if id != "legacy" {
			if _, e = hex.DecodeString(id); e != nil || len(id) != 32 {
				return errors.New("invalid server ID")
			}
		}
		h.rooms[key(name)] = newSpace(h.sql, id, state{Name: name, Closed: closed, Users: map[string]account{}})
	}
	if e = rows.Err(); e != nil {
		return e
	}
	rows.Close()
	for _, s := range h.rooms {
		s.unified = rev == 2
		if e = s.readRecords(); e != nil {
			return e
		}
		if s.unified {
			s.iconPreview = thumbnail(s.brand.Icon)
			if e = h.project(s); e != nil {
				return e
			}
		}
		if e = s.loadStats(); e != nil {
			return e
		}
		var policy []byte
		err := h.sql.QueryRow("SELECT policy FROM remote_registration WHERE server_id=?", s.id).Scan(&policy)
		if err == nil {
			if err = json.Unmarshal(policy, &s.db.Policy); err != nil {
				return err
			}
		} else if err != sql.ErrNoRows {
			return err
		}
		changed := false
		for _, m := range s.db.History {
			if m["mid"] == nil {
				m["mid"] = newID()
				changed = true
			}
		}
		if changed {
			if err = s.save(); err != nil {
				return err
			}
		}
		if files, err := os.ReadDir(s.root + "files"); err == nil {
			for _, f := range files {
				if strings.HasSuffix(f.Name(), ".part") {
					os.Remove(s.root + "files/" + f.Name())
				}
			}
		}
	}
	return nil
}
func (s *space) readRecords() error {
	for i, query := range []string{"SELECT login,profile FROM remote_members WHERE server_id=?", "SELECT seq,content FROM remote_messages WHERE server_id=? ORDER BY seq"} {
		rows, e := s.sql.Query(query, s.id)
		if e != nil {
			return e
		}
		defer rows.Close()
		for rows.Next() {
			var name string
			var b []byte
			if e = rows.Scan(&name, &b); e != nil {
				return e
			}
			if i == 0 {
				var u account
				if e = json.Unmarshal(b, &u); e != nil {
					return e
				}
				s.db.Users[name] = u
			} else {
				var m M
				if e = json.Unmarshal(b, &m); e != nil {
					return e
				}
				s.db.History = append(s.db.History, m)
			}
		}
		if e = rows.Err(); e != nil {
			return e
		}
		rows.Close()
	}
	if !s.unified && s.db.Users[*admin].Hash == "" {
		return fmt.Errorf("missing creator for %s", s.id)
	}
	for id, u := range s.db.Users {
		if !s.unified && (u.Color < 1 || u.Color > 10) {
			u.Color = randomColor()
			if err := s.updateAccount(id, u); err != nil {
				return err
			}
		}
	}
	err := s.sql.QueryRow("SELECT icon,banner FROM remote_brand WHERE server_id=?", s.id).Scan(&s.brand.Icon, &s.brand.Banner)
	if err == sql.ErrNoRows {
		return nil
	}
	return err
}
func (h *catalog) importLegacy() error {
	s := state{Name: strings.TrimSpace(*title), Closed: true, Users: map[string]account{}}
	b, e := os.ReadFile("state.json")
	if e == nil {
		if json.Unmarshal(b, &s) != nil || s.Users == nil || !validName(s.Name) {
			return errors.New("invalid state.json, migration aborted")
		}
	} else if !os.IsNotExist(e) {
		return e
	}
	u, ok := s.Users[*admin]
	if !ok {
		pw, e := os.ReadFile("admin-password")
		if e != nil {
			return e
		}
		pass := strings.TrimSpace(string(pw))
		if len(pass) < 12 {
			return errors.New("initial password too short")
		}
		hash, e := bcrypt.GenerateFromPassword([]byte(pass), 12)
		if e != nil {
			return e
		}
		u = newAccount(*admin, string(hash))
	}
	if _, e = bcrypt.Cost([]byte(u.Hash)); e != nil {
		return errors.New("invalid creator hash")
	}
	u.Banned = false
	u.Admin = false
	s.Users[*admin] = u
	h.owner = *admin
	h.hash = u.Hash
	tx, e := h.sql.Begin()
	if e != nil {
		return e
	}
	defer tx.Rollback()
	if e = newSpace(h.sql, "legacy", s).persist(tx, true); e != nil {
		return e
	}
	if _, e = tx.Exec("INSERT INTO remote_control (singleton,revision,owner_login,owner_hash) VALUES (1,1,?,?)", h.owner, h.hash); e != nil {
		return e
	}
	return tx.Commit()
}

// Only changes to the room itself and, optionally, one membership.
// Never rewrite chat history for a role, invitation or display setting.
func (s *space) saveSettings(member string) error {
	if s.deleted || s.id == rootID {
		return errors.New("invalid room")
	}
	tx, err := s.sql.Begin()
	if err != nil {
		return err
	}
	defer tx.Rollback()
	if _, err = tx.Exec("UPDATE remote_servers SET name_key=?,display_name=?,closed=? WHERE id=?", []byte(key(s.db.Name)), []byte(s.db.Name), s.db.Closed, s.id); err != nil {
		return err
	}
	if err = s.writePolicy(tx); err != nil {
		return err
	}
	if member != "" {
		u, ok := s.db.Users[member]
		if !ok || s.unified && member == *admin {
			return errors.New("invalid member")
		}
		data, err := s.memberData(u)
		if err != nil {
			return err
		}
		if _, err = tx.Exec("DELETE FROM remote_members WHERE server_id=? AND login=?", s.id, member); err != nil {
			return err
		}
		if _, err = tx.Exec("INSERT INTO remote_members (server_id,login,profile) VALUES (?,?,?)", s.id, member, data); err != nil {
			return err
		}
	}
	return tx.Commit()
}
func (s *space) save() error { return s.write(false) }
func (s *space) write(create bool) error {
	if s.deleted {
		return errors.New("server removed")
	}
	tx, e := s.sql.Begin()
	if e != nil {
		return e
	}
	defer tx.Rollback()
	if e = s.persist(tx, create); e != nil {
		return e
	}
	if err := s.writePolicy(tx); err != nil {
		return err
	}
	return tx.Commit()
}
func (s *space) persist(tx *sql.Tx, create bool) error {
	if s.id == rootID {
		return s.persistRoot(tx)
	}
	q := "UPDATE remote_servers SET name_key=?,display_name=?,closed=? WHERE id=?"
	if create {
		q = "INSERT INTO remote_servers (name_key,display_name,closed,id) VALUES (?,?,?,?)"
	}
	if _, e := tx.Exec(q, []byte(key(s.db.Name)), []byte(s.db.Name), s.db.Closed, s.id); e != nil {
		return e
	}
	if create && s.id != "legacy" {
		if _, err := tx.Exec("INSERT INTO remote_stats (server_id,voice_ms,messages) VALUES (?,0,0)", s.id); err != nil {
			return err
		}
	}
	if !create {
		for _, table := range []string{"remote_members", "remote_messages"} {
			if _, e := tx.Exec("DELETE FROM "+table+" WHERE server_id=?", s.id); e != nil {
				return e
			}
		}
	}
	for id, u := range s.db.Users {
		if s.unified && id == *admin {
			continue
		}
		b, e := s.memberData(u)
		if e != nil {
			return e
		}
		if _, e = tx.Exec("INSERT INTO remote_members (server_id,login,profile) VALUES (?,?,?)", s.id, id, b); e != nil {
			return e
		}
	}
	for i, m := range s.db.History {
		b, e := json.Marshal(m)
		if e != nil {
			return e
		}
		if _, e = tx.Exec("INSERT INTO remote_messages (server_id,seq,content) VALUES (?,?,?)", s.id, i, b); e != nil {
			return e
		}
	}
	return nil
}
func (h *catalog) lookup(name, id string) *space {
	if id == "" {
		return h.resolve(name)
	}
	h.mu.RLock()
	defer h.mu.RUnlock()
	for _, s := range h.rooms {
		if s.id == id {
			return s
		}
	}
	return nil
}
func (h *catalog) resolve(name string) *space {
	h.mu.RLock()
	defer h.mu.RUnlock()
	if name == "" {
		for _, s := range h.rooms {
			if s.id == "legacy" {
				return s
			}
		}
		return nil
	}
	return h.rooms[key(name)]
}

// Called under the room lock. Keep chat writes independent of member count.
func (s *space) appendMessage(id string, m M) error {
	if s.deleted {
		return errors.New("room removed")
	}
	b, e := json.Marshal(m)
	if e != nil {
		return e
	}
	tx, e := s.sql.Begin()
	if e != nil {
		return e
	}
	defer tx.Rollback()
	var next int64
	if e = tx.QueryRow("SELECT COALESCE(MAX(seq),-1)+1 FROM remote_messages WHERE server_id=?", s.id).Scan(&next); e != nil {
		return e
	}
	if _, e = tx.Exec("INSERT INTO remote_messages (server_id,seq,content) VALUES (?,?,?)", s.id, next, b); e != nil {
		return e
	}
	if next >= int64(s.limits().Depth) {
		if _, e = tx.Exec("DELETE FROM remote_messages WHERE server_id=? AND seq<=?", s.id, next-int64(s.limits().Depth)); e != nil {
			return e
		}
	}
	u := s.db.Users[id]
	u.Messages++
	if e = s.writeMember(tx, id, u); e != nil {
		return e
	}
	if _, e = tx.Exec("UPDATE remote_stats SET messages=messages+1 WHERE server_id=?", s.id); e != nil {
		return e
	}
	if e = tx.Commit(); e != nil {
		return e
	}
	s.db.Users[id] = u
	s.calls.messages++
	return nil
}
