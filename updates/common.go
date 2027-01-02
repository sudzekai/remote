package main

import (
	"crypto/ed25519"
	"crypto/sha256"
	_ "embed"
	"encoding/base64"
	"encoding/hex"
	"encoding/json"
	"errors"
	"fmt"
	"io"
	"os"
	"regexp"
	"strconv"
	"strings"
)

//go:embed public.key
var public string

const armBundle = "Remote-Linux-arm64.tar.gz"
const bundle = "Remote-Windows-x64.zip"

var semver = regexp.MustCompile(`^(0|[1-9][0-9]{0,5})\.(0|[1-9][0-9]{0,5})\.(0|[1-9][0-9]{0,5})$`)

func newer(a, b string) bool {
	if !semver.MatchString(a) || !semver.MatchString(b) {
		return false
	}
	for i, x := range strings.Split(a, ".") {
		m, _ := strconv.Atoi(x)
		n, _ := strconv.Atoi(strings.Split(b, ".")[i])
		if m != n {
			return m > n
		}
	}
	return false
}

type LinuxArchive struct {
	Size      int64  `json:"size"`
	Hash      string `json:"sha256"`
	Signature string `json:"signature"`
}

func (a LinuxArchive) message(version string) []byte {
	return []byte(fmt.Sprintf("Remote/linux-arm64/v1\n%s\n%d\n%s", version, a.Size, a.Hash))
}

type Release struct {
	Linux     *LinuxArchive `json:"linuxArm64,omitempty"`
	Notes     string        `json:"notes"`
	Version   string        `json:"version"`
	Size      int64         `json:"size"`
	Hash      string        `json:"sha256"`
	Signature string        `json:"signature"`
}

func (r Release) message() []byte {
	return []byte(fmt.Sprintf("Remote/windows-x64/v1\n%s\n%d\n%s\n%s", r.Version, r.Size, r.Hash, r.Notes))
}
func decode(data []byte) (Release, error) {
	var r Release
	err := json.Unmarshal(data, &r)
	key, _ := base64.StdEncoding.DecodeString(strings.TrimSpace(public))
	sig, _ := base64.StdEncoding.DecodeString(r.Signature)
	if err != nil || len(key) != 32 || !semver.MatchString(r.Version) || r.Size <= 0 || r.Size > 512<<20 || !ed25519.Verify(key, r.message(), sig) {
		return r, errors.New("invalid release signature")
	}
	return r, nil
}
func (r Release) checkLinux(path string) error {
	key, err := base64.StdEncoding.DecodeString(strings.TrimSpace(public))
	if err != nil || len(key) != ed25519.PublicKeySize || r.Linux == nil || r.Linux.Size <= 0 || !semver.MatchString(r.Version) {
		return errors.New("missing or invalid Linux manifest")
	}
	sig, err := base64.StdEncoding.DecodeString(r.Linux.Signature)
	if err != nil || !ed25519.Verify(key, r.Linux.message(r.Version), sig) {
		return errors.New("invalid Linux signature")
	}
	return (Release{Size: r.Linux.Size, Hash: r.Linux.Hash}).check(path)
}

func (r Release) check(path string) error {
	actual, err := digest(path)
	if err != nil {
		return err
	}
	if actual.Size != r.Size || actual.Hash != r.Hash {
		return errors.New("invalid archive")
	}
	return nil
}
func digest(path string) (Release, error) {
	f, err := os.Open(path)
	if err != nil {
		return Release{}, err
	}
	defer f.Close()
	h := sha256.New()
	n, err := io.Copy(h, f)
	return Release{Size: n, Hash: hex.EncodeToString(h.Sum(nil))}, err
}
