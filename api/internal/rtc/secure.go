package rtc

import (
	"bytes"
	"crypto/aes"
	"crypto/cipher"
	"crypto/ecdh"
	"crypto/hkdf"
	"crypto/hmac"
	"crypto/rand"
	"crypto/sha256"
	"encoding/binary"
	"encoding/json"
	"errors"
	"strings"
	"sync"
)

// Group lives in RemoteMedia only. Code is a random 128-bit invitation
// exchanged outside Remote. Each participant contributes a fresh sender key
// for every membership change. Signalling carries only proofs and envelopes.
type Group struct {
	mu         sync.Mutex
	self, room string
	code       []byte
	secret     *ecdh.PrivateKey
	Epoch      string
	retired    map[string]bool
	context    []byte
	wrap       map[string]cipher.AEAD
	outgoing   *streamKey
	incoming   map[string]*streamKey
}

type streamKey struct {
	aead    cipher.AEAD
	counter [256]uint64
}

func NewGroup(room, self string, code []byte) (*Group, error) {
	if len(code) != 16 || self == "" || room == "" {
		return nil, errors.New("invalid call")
	}
	sk, err := ecdh.X25519().GenerateKey(rand.Reader)
	if err != nil {
		return nil, err
	}
	return &Group{room: room, self: self, code: bytes.Clone(code), secret: sk, retired: map[string]bool{}}, nil
}

func (g *Group) proof(id string, public []byte) []byte {
	mac := hmac.New(sha256.New, g.code)
	mac.Write([]byte("Remote/1/identity\x00" + g.room + "\x00" + id + "\x00"))
	mac.Write(public)
	return mac.Sum(nil)
}
func (g *Group) CallID() []byte {
	return g.proof("", nil)
}
func (g *Group) Announcement() []byte {
	pub := g.secret.PublicKey().Bytes()
	return append(pub, g.proof(g.self, pub)...)
}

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
	transcript, _ := json.Marshal([]any{"Remote/1", g.room, epoch, members})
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
		if len(pub) != 64 || !hmac.Equal(pub[32:], g.proof(id, pub[:32])) {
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
		k, err := hkdf.Key(sha256.New, shared, g.code, "Remote/1/wrap\x00"+string(g.context), 32)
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
