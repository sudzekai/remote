package main

import (
	"database/sql"
	"encoding/json"
	"errors"
	"fmt"
	"os"
	"path/filepath"
	"sort"
	"strings"
	"time"

	"golang.org/x/crypto/bcrypt"
)

const rootID = "root"
const creatorName = "Главный администратор"

type mapping struct {
	Server, Login, Account string
	Primary                bool
}
type migrationPlan struct {
	Owner string
	// OwnerHistory specifies how the old shared creator login was used.
	// Either all old activity belongs to the confirmed member or all to the creator.
	OwnerHistory string
	Confirmed    bool
	Members      []mapping
}

func (s *space) memberData(u account) ([]byte, error) {
	if s.unified && s.id != rootID {
		u.Name, u.Color, u.Hash, u.Grants = "", 0, "", nil
	}
	return json.Marshal(u)
}
func (s *space) persistRoot(tx *sql.Tx) error {
	if _, err := tx.Exec("DELETE FROM remote_accounts"); err != nil {
		return err
	}
	for login, u := range s.db.Users {
		if !valid.MatchString(login) || len(u.UID) != 32 || u.Hash == "" {
			return errors.New("invalid account")
		}
		data, e := json.Marshal(u)
		if e != nil {
			return e
		}
		if _, e = tx.Exec("INSERT INTO remote_accounts(login,uid,profile) VALUES(?,?,?)", login, u.UID, data); e != nil {
			return e
		}
	}
	return nil
}
func globalSpace(db *sql.DB) *space {
	r := newSpace(db, rootID, state{Name: "Remote", Users: map[string]account{}})
	r.unified = true
	r.root = "accounts" + string(os.PathSeparator)
	return r
}
func (h *catalog) loadRoot() error {
	r := globalSpace(h.sql)
	rows, e := h.sql.Query("SELECT login,uid,profile FROM remote_accounts")
	if e != nil {
		return e
	}
	defer rows.Close()
	for rows.Next() {
		var login, uid string
		var data []byte
		var u account
		if e = rows.Scan(&login, &uid, &data); e != nil {
			return e
		}
		if json.Unmarshal(data, &u) != nil || uid != u.UID || len(uid) != 32 || !valid.MatchString(login) || u.Hash == "" {
			return errors.New("invalid account")
		}
		r.db.Users[login] = u
	}
	if e = rows.Err(); e != nil {
		return e
	}
	rows.Close()
	if h.owner != "admin" || r.db.Users[h.owner].Hash != h.hash || h.hash == "" {
		return errors.New("invalid root owner")
	}
	var policy []byte
	if e = h.sql.QueryRow("SELECT policy FROM remote_registration WHERE server_id=?", rootID).Scan(&policy); e != nil {
		return e
	}
	if e = json.Unmarshal(policy, &r.db.Policy); e != nil {
		return e
	}
	r.db.Closed = r.db.Policy.RegistrationClosed
	h.root = r
	return nil
}
func (h *catalog) project(s *space) error {
	for login, m := range s.db.Users {
		u, found := h.root.db.Users[login]
		if !found || u.UID != m.UID || login == h.owner || m.Hash != "" || len(m.Grants) > 0 {
			return errors.New("invalid membership")
		}
		m.Name, m.Color = u.Name, u.Color
		s.db.Users[login] = m
	}
	s.db.Users[h.owner] = account{Name: creatorName, UID: h.root.db.Users[h.owner].UID, Color: 1}
	return nil
}

// Run offline on an isolated copy. The plan must cover every original
// membership, including accounts whose logins happen to match.
func (h *catalog) migrate(plan migrationPlan) error {
	if h.root != nil {
		return nil
	}
	if !plan.Confirmed || plan.Owner != h.owner || (plan.OwnerHistory != "member" && plan.OwnerHistory != "creator") {
		return errors.New("confirm the source owner and account mapping")
	}
	if _, err := bcrypt.Cost([]byte(h.hash)); err != nil {
		return err
	}
	r := globalSpace(h.sql)
	r.db.Closed = true
	r.db.Policy.RegistrationClosed = true
	owner := newAccount(creatorName, h.hash)
	owner.UID = newID()
	r.db.Users["admin"] = owner
	sources := map[string]*space{}
	members := map[string]map[string]account{}
	names := map[string]map[string]string{}
	primary := map[string]mapping{}
	earliest := map[string]int64{}
	for _, s := range h.rooms {
		sources[s.id] = s
		members[s.id] = map[string]account{}
		names[s.id] = map[string]string{}
	}
	for _, row := range plan.Members {
		s := sources[row.Server]
		if s == nil || !valid.MatchString(row.Account) || row.Account == "admin" || !valid.MatchString(row.Login) {
			return errors.New("invalid source or reserved login")
		}
		u, ok := s.db.Users[row.Login]
		if !ok || names[s.id][row.Login] != "" {
			return errors.New("unknown or repeated source")
		}
		if _, ok = members[s.id][row.Account]; ok {
			return errors.New("duplicate target in one server")
		}
		names[s.id][row.Login] = row.Account
		if row.Primary {
			if _, ok = primary[row.Account]; ok {
				return errors.New("multiple primary profiles")
			}
			if _, e := bcrypt.Cost([]byte(u.Hash)); e != nil {
				return e
			}
			primary[row.Account] = row
			rootUser := newAccount(u.Name, u.Hash)
			rootUser.Color = u.Color
			rootUser.UID = newID()
			r.db.Users[row.Account] = rootUser
		}
		if t := earliest[row.Account]; u.Created > 0 && (t == 0 || u.Created < t) {
			earliest[row.Account] = u.Created
		}
		if row.Login == plan.Owner && plan.OwnerHistory == "creator" {
			owner.Messages += u.Messages
			owner.VoiceMS += u.VoiceMS
			if u.Created > 0 && u.Created < owner.Created {
				owner.Created = u.Created
			}
			r.db.Users["admin"] = owner
			u.Messages = 0
			u.VoiceMS = 0
		}
		u.Hash, u.Grants = "", nil
		members[s.id][row.Account] = u
	}
	for id, s := range sources {
		if len(names[id]) != len(s.db.Users) {
			return fmt.Errorf("incomplete mapping for %s", id)
		}
		for login, m := range members[id] {
			row, ok := primary[login]
			if !ok {
				return errors.New("missing primary profile")
			}
			if s.db.Name == "еблан?" && row.Server != id {
				return errors.New("wrong primary profile")
			}
			a := r.db.Users[login]
			a.Created = earliest[login] // Zero means no source recorded the registration date.
			a.LastSeen = max(a.LastSeen, m.LastSeen)
			r.db.Users[login] = a
			m.UID = a.UID
			members[id][login] = m
		}
		if a, ok := r.db.Users["sudzekai"]; ok {
			m, exists := members[id]["sudzekai"]
			if !exists {
				m = account{UID: a.UID, Created: time.Now().UnixMilli()}
			}
			if m.Banned {
				return errors.New("administrator is banned; resolve explicitly")
			}
			m.Admin = true
			members[id]["sudzekai"] = m
		}
	}
	byName := map[string]string{}
	for a, u := range r.db.Users {
		normalized := strings.ToLower(strings.TrimSpace(u.Name))
		if b := byName[normalized]; b != "" {
			return fmt.Errorf("resolve display name conflict for %s and %s", a, b)
		}
		byName[normalized] = a
	}
	if _, e := h.sql.Exec("CREATE TABLE IF NOT EXISTS remote_accounts(login VARCHAR(32) PRIMARY KEY,uid VARCHAR(32) NOT NULL UNIQUE,profile MEDIUMBLOB NOT NULL)"); e != nil {
		return e
	}
	tx, e := h.sql.Begin()
	if e != nil {
		return e
	}
	defer tx.Rollback()
	result, e := tx.Exec("UPDATE remote_control SET revision=2,owner_login='admin' WHERE revision=1 AND singleton=1 AND owner_login=?", plan.Owner)
	if e != nil {
		return e
	}
	if n, err := result.RowsAffected(); err != nil || n != 1 {
		return errors.New("database revision changed")
	}
	if e = r.persistRoot(tx); e != nil {
		return e
	}
	if e = r.writePolicy(tx); e != nil {
		return e
	}
	for id, s := range sources {
		if _, e = tx.Exec("DELETE FROM remote_members WHERE server_id=?", id); e != nil {
			return e
		}
		for login, m := range members[id] {
			m.Name, m.Color = "", 0
			data, err := json.Marshal(m)
			if err != nil {
				return err
			}
			if _, e = tx.Exec("INSERT INTO remote_members(server_id,login,profile) VALUES(?,?,?)", id, login, data); e != nil {
				return e
			}
		}
		rows, err := tx.Query("SELECT seq FROM remote_messages WHERE server_id=? ORDER BY seq", id)
		if err != nil {
			return err
		}
		var seq []int64
		for rows.Next() {
			var n int64
			if err = rows.Scan(&n); err != nil {
				rows.Close()
				return err
			}
			seq = append(seq, n)
		}
		rows.Close()
		if rows.Err() != nil || len(seq) != len(s.db.History) {
			return errors.New("message count changed")
		}
		for i, m := range s.db.History {
			login, _ := m["id"].(string)
			target := names[id][login]
			if login == plan.Owner && plan.OwnerHistory == "creator" {
				target = "admin"
			}
			if target != "" && (target != login || target == "admin") {
				clone := M{}
				for k, v := range m {
					clone[k] = v
				}
				clone["id"] = target
				if target == "admin" {
					clone["name"] = creatorName
				}
				data, err := json.Marshal(clone)
				if err != nil {
					return err
				}
				if _, e = tx.Exec("UPDATE remote_messages SET content=? WHERE server_id=? AND seq=?", data, id, seq[i]); e != nil {
					return e
				}
			}
		}
	}
	// Never overwrite originals. A failed commit leaves only an unreferenced
	// directory which can be inspected before retrying.
	stage, e := os.MkdirTemp(".", ".profiles-")
	if e != nil {
		return e
	}
	defer os.RemoveAll(stage)
	for login, row := range primary {
		for _, dir := range []string{"avatars", "banners"} {
			data, err := os.ReadFile(filepath.Join(sources[row.Server].root, dir, row.Login+".jpg"))
			if os.IsNotExist(err) {
				continue
			}
			if err != nil {
				return err
			}
			if err = os.MkdirAll(filepath.Join(stage, dir), 0700); err != nil {
				return err
			}
			if err = os.WriteFile(filepath.Join(stage, dir, login+".jpg"), data, 0600); err != nil {
				return err
			}
		}
	}
	if _, e = os.Lstat("accounts"); !os.IsNotExist(e) {
		return errors.New("accounts directory already exists")
	}
	if e = os.Rename(stage, "accounts"); e != nil {
		return e
	}
	return tx.Commit()
}
func runMigration(engine, dsn, file string) error {
	var plan migrationPlan
	data, err := os.ReadFile(file)
	if err != nil {
		return err
	}
	if err = json.Unmarshal(data, &plan); err != nil {
		return err
	}
	if !plan.Confirmed || *admin != plan.Owner {
		return errors.New("provide confirmed mapping and source owner")
	}
	h, err := openStore(engine, dsn)
	if err != nil {
		return err
	}
	err = h.migrate(plan)
	h.sql.Close()
	if err != nil {
		return err
	}
	h, err = openStore(engine, dsn)
	if err != nil {
		return err
	}
	defer h.sql.Close()
	if engine == "sqlite" {
		var status string
		if err = h.sql.QueryRow("PRAGMA integrity_check").Scan(&status); err != nil || status != "ok" {
			return errors.New("integrity check failed")
		}
	}
	fmt.Printf("Verified %d servers and %d accounts excluding creator\n", len(h.rooms), len(h.root.db.Users)-1)
	return nil
}
func (h *catalog) bootstrapRoot() error {
	if _, err := h.sql.Exec("CREATE TABLE IF NOT EXISTS remote_accounts(login VARCHAR(32) PRIMARY KEY,uid VARCHAR(32) NOT NULL UNIQUE,profile MEDIUMBLOB NOT NULL)"); err != nil {
		return err
	}
	if _, err := h.sql.Exec("CREATE TABLE IF NOT EXISTS remote_registration (server_id VARCHAR(32) PRIMARY KEY,policy MEDIUMBLOB NOT NULL)"); err != nil {
		return err
	}
	r := globalSpace(h.sql)
	owner := newAccount(creatorName, h.hash)
	owner.UID = newID()
	r.db.Users[h.owner] = owner
	r.db.Closed = true
	r.db.Policy.RegistrationClosed = true
	tx, err := h.sql.Begin()
	if err != nil {
		return err
	}
	defer tx.Rollback()
	if err = r.persistRoot(tx); err != nil {
		return err
	}
	if err = r.writePolicy(tx); err != nil {
		return err
	}
	if _, err = tx.Exec("DELETE FROM remote_members WHERE server_id='legacy' AND login=?", h.owner); err != nil {
		return err
	}
	if _, err = tx.Exec("UPDATE remote_control SET revision=2 WHERE singleton=1"); err != nil {
		return err
	}
	return tx.Commit()
}

// Read only names and identifiers. Never put credentials or message content in the plan.
func writePlan(engine, dsn, file string) error {
	if engine != "sqlite" && engine != "mysql" {
		return errors.New("unknown database type")
	}
	if engine == "sqlite" {
		if _, e := os.Stat(dsn); e != nil {
			return e
		}
	}
	db, err := sql.Open(engine, dsn)
	if err != nil {
		return err
	}
	defer db.Close()
	tx, e := db.Begin()
	if e != nil {
		return e
	}
	defer tx.Rollback()
	var plan migrationPlan
	if err = tx.QueryRow("SELECT owner_login FROM remote_control WHERE singleton=1 AND revision=1").Scan(&plan.Owner); err != nil {
		return err
	}
	rows, e := tx.Query("SELECT m.server_id,s.display_name,m.login FROM remote_members m JOIN remote_servers s ON s.id=m.server_id ORDER BY m.server_id,m.login")
	if e != nil {
		return e
	}
	defer rows.Close()
	names := map[string]string{}
	for rows.Next() {
		var row mapping
		var name string
		if e = rows.Scan(&row.Server, &name, &row.Login); e != nil {
			return e
		}
		names[row.Server] = name
		plan.Members = append(plan.Members, row)
	}
	if e = rows.Err(); e != nil {
		return e
	}
	ids := []string{}
	for id := range names {
		ids = append(ids, id)
	}
	sort.Strings(ids)
	for _, id := range ids {
		fmt.Printf("%s  %q\n", id, names[id])
	}
	f, e := os.OpenFile(file, os.O_WRONLY|os.O_CREATE|os.O_EXCL, 0600)
	if e != nil {
		return e
	}
	enc := json.NewEncoder(f)
	enc.SetIndent("", "  ")
	if e = enc.Encode(plan); e != nil {
		f.Close()
		return e
	}
	return f.Close()
}
