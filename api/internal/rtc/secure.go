package rtc

import (
	"bytes"
	"crypto/aes"
	"crypto/cipher"
	"crypto/ecdh"
	"crypto/ed25519"
	"crypto/hkdf"
	"crypto/rand"
	"crypto/sha256"
	"encoding/binary"
	"encoding/json"
	"errors"
	"strings"
	"sync"
)

// Group is local to RemoteMedia. The device signs a fresh X25519 public key
// for each join. The 16-byte public session tag is not a bearer credential.
const AnnouncementSize = 32 + ed25519.PublicKeySize + 16 + ed25519.SignatureSize

type Group struct {
	mu           sync.Mutex
	self, room   string
	announcement []byte
	secret       *ecdh.PrivateKey
	Epoch        string
	retired      map[string]bool
	context      []byte
	wrap         map[string]cipher.AEAD
	outgoing     *streamKey
	incoming     map[string]*streamKey
}

type streamKey struct {
	aead    cipher.AEAD
	counter [256]uint64
}

func signedJoin(room, id string, body []byte) []byte {
	data, _ := json.Marshal([]any{"Remote/2/join", room, id, body})
	return data
}

func ValidJoin(room, id string, pub []byte) bool {
	return len(pub) == AnnouncementSize && ed25519.Verify(pub[32:64], signedJoin(room, id, pub[:80]), pub[80:])
}

func NewGroup(room, self string, seed, tag []byte) (*Group, error) {
	if len(seed) != ed25519.SeedSize || len(tag) != 16 || room == "" || self == "" {
		return nil, errors.New("invalid call identity")
	}
	sk, err := ecdh.X25519().GenerateKey(rand.Reader)
	if err != nil {
		return nil, err
	}
	signing := ed25519.NewKeyFromSeed(seed)
	defer clear(signing)
	body := append(sk.PublicKey().Bytes(), signing.Public().(ed25519.PublicKey)...)
	body = append(body, tag...)
	pub := append(body, ed25519.Sign(signing, signedJoin(room, self, body))...)
	return &Group{room: room, self: self, secret: sk, announcement: pub, retired: map[string]bool{}}, nil
}

func (g *Group) Announcement() []byte { return bytes.Clone(g.announcement) }

func newStreamKey(key []byte) *streamKey {
	block, err := aes.NewCipher(key)
	if err != nil {
		return nil
	}
	a, err := cipher.NewGCM(block)
	if err != nil {
		return nil
	}
	return &streamKey{aead: a}
}

func (g *Group) Rotate(epoch string, members map[string][]byte) (map[string][]byte, bool) {
	g.mu.Lock()
	defer g.mu.Unlock()
	g.outgoing = nil
	g.incoming = map[string]*streamKey{}
	g.wrap = map[string]cipher.AEAD{}
	if len(epoch) != 32 || g.retired[epoch] || !bytes.Equal(members[g.self], g.Announcement()) {
		return nil, false
	}
	g.retired[epoch] = true
	g.Epoch = epoch
	// encoding/json sorts map keys, so every endpoint binds the same roster.
	transcript, _ := json.Marshal([]any{"Remote/2", g.room, epoch, members})
	digest := sha256.Sum256(transcript)
	g.context = digest[:]
	key := make([]byte, 32)
	rand.Read(key)
	defer clear(key)
	boxes := map[string][]byte{}
	for id, pub := range members {
		if id == g.self {
			continue
		}
		if !ValidJoin(g.room, id, pub) {
			return nil, false
		}
		pk, err := ecdh.X25519().NewPublicKey(pub[:32])
		if err != nil {
			return nil, false
		}
		shared, err := g.secret.ECDH(pk)
		if err != nil {
			return nil, false
		}
		k, err := hkdf.Key(sha256.New, shared, g.context, "Remote/2/wrap\x00"+string(g.context), 32)
		clear(shared)
		if err != nil {
			return nil, false
		}
		block, err := aes.NewCipher(k)
		clear(k)
		if err != nil {
			return nil, false
		}
		a, err := cipher.NewGCMWithRandomNonce(block)
		if err != nil {
			return nil, false
		}
		g.wrap[id] = a
		boxes[id] = a.Seal(nil, nil, key, []byte(g.self+"\x00"+id))
	}
	g.outgoing = newStreamKey(key)
	return boxes, g.outgoing != nil
}

func (g *Group) Accept(epoch, from string, box []byte) bool {
	g.mu.Lock()
	defer g.mu.Unlock()
	a := g.wrap[from]
	if epoch != g.Epoch || a == nil || g.incoming[from] != nil || g.outgoing == nil || len(box) != 60 {
		return false
	}
	key, err := a.Open(nil, nil, box, []byte(from+"\x00"+g.self))
	if err != nil {
		return false
	}
	defer clear(key)
	g.incoming[from] = newStreamKey(key)
	return g.incoming[from] != nil
}

func (g *Group) Ready() bool {
	g.mu.Lock()
	defer g.mu.Unlock()
	return g.outgoing != nil && len(g.incoming) == len(g.wrap)
}

// A distinct nonce space per kind and sender key. Strict monotonic counters
// are checked after RTP reassembly, and advanced only on authenticated data.
func nonce(kind byte, n uint64) [12]byte {
	b := [12]byte{1, kind}
	binary.BigEndian.PutUint64(b[4:], n)
	return b
}
func (g *Group) seal(kind byte, plain []byte) []byte {
	g.mu.Lock()
	defer g.mu.Unlock()
	s := g.outgoing
	if s == nil || len(g.wrap) == 0 || len(g.incoming) != len(g.wrap) || !strings.ContainsRune(Kinds, rune(kind)) || s.counter[kind] >= 1<<30 {
		return nil
	}
	s.counter[kind]++
	iv := nonce(kind, s.counter[kind])
	b := make([]byte, 8, 8+len(plain)+s.aead.Overhead())
	copy(b, iv[4:])
	return s.aead.Seal(b, iv[:], plain, g.context)
}
func (g *Group) open(id string, data []byte) []byte {
	g.mu.Lock()
	defer g.mu.Unlock()
	if len(id) < 2 || len(data) <= 24 || g.outgoing == nil || len(g.incoming) != len(g.wrap) {
		return nil
	}
	s := g.incoming[id[1:]]
	if s == nil {
		return nil
	}
	kind := id[0]
	n := binary.BigEndian.Uint64(data)
	if n <= s.counter[kind] {
		return nil
	}
	iv := nonce(kind, n)
	plain, err := s.aead.Open(nil, iv[:], data[8:], g.context)
	if err != nil {
		return nil
	}
	s.counter[kind] = n
	return plain
}
