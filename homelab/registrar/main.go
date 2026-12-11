// registrar: your own computers tell the lab where they are, and AdGuard then answers DNS
// only for them. A computer asks for a challenge, signs it with its ed25519 key
// (`ssh-keygen -Y sign -n lab-register`, done by the lab-register script) and posts it back.
// The address recorded is the one the request came from, never one the client claims, and
// each challenge is single use and bound to that address, so a captured request cannot be
// replayed from elsewhere.
//
// Keys allowed to register: $DATA/authorized_keys (OpenSSH format, ssh-ed25519 only, read
// on every request). Registrations: $DATA/clients.json; a computer that has not checked in
// for CLIENT_TTL is dropped. AdGuard's allowed-clients list becomes ALWAYS_ALLOW plus the
// registered addresses; with nobody registered it is left empty, which AdGuard reads as
// "everyone" — the lab is never locked out by an empty registry.
//
//	GET  /challenge   one-time challenge for the caller's address (text)
//	POST /register    name, challenge, signature (form) -> "ip=... lab_ip=..."
//	GET  /healthz
package main

import (
	"bytes"
	"context"
	"crypto/rand"
	"encoding/hex"
	"encoding/json"
	"fmt"
	"log"
	"net"
	"net/http"
	"net/netip"
	"os"
	"path/filepath"
	"regexp"
	"slices"
	"strings"
	"sync"
	"time"

	"golang.org/x/crypto/ssh"
)

const (
	namespace     = "lab-register"
	challengeTTL  = time.Minute
	maxChallenges = 256
)

type config struct {
	listen      string
	dataDir     string
	adguardURL  string
	ttl         time.Duration
	alwaysAllow []string
}

func env(key, def string) string {
	if v := os.Getenv(key); v != "" {
		return v
	}
	return def
}

func loadConfig() (config, error) {
	ttl, err := time.ParseDuration(env("CLIENT_TTL", "168h"))
	if err != nil {
		return config{}, fmt.Errorf("CLIENT_TTL: %v", err)
	}
	var allow []string
	for _, f := range strings.FieldsFunc(env("ALWAYS_ALLOW", "127.0.0.1,::1"), func(r rune) bool { return r == ',' || r == ' ' }) {
		allow = append(allow, f)
	}
	return config{
		listen:      env("LISTEN", "0.0.0.0:8095"),
		dataDir:     env("DATA_DIR", "/data"),
		adguardURL:  strings.TrimRight(env("ADGUARD_URL", "http://127.0.0.1:3000"), "/"),
		ttl:         ttl,
		alwaysAllow: allow,
	}, nil
}

type client struct {
	IP      string    `json:"ip"`
	Key     string    `json:"key"` // SHA256 fingerprint of the key that registered it
	Updated time.Time `json:"updated"`
}

type challenge struct {
	ip      netip.Addr
	expires time.Time
}

type registrar struct {
	cfg  config
	http *http.Client
	now  func() time.Time
	// lanIP reports the box's own LAN address, sent back so clients can find it again
	lanIP func() string

	mu         sync.Mutex
	clients    map[string]client
	challenges map[string]challenge
	synced     []string // allowed list last written to AdGuard
}

func newRegistrar(cfg config) *registrar {
	r := &registrar{
		cfg:        cfg,
		http:       &http.Client{Timeout: 10 * time.Second},
		now:        time.Now,
		lanIP:      lanIP,
		clients:    map[string]client{},
		challenges: map[string]challenge{},
	}
	if data, err := os.ReadFile(r.stateFile()); err == nil {
		if err := json.Unmarshal(data, &r.clients); err != nil {
			log.Printf("ignoring unreadable %s: %v", r.stateFile(), err)
			r.clients = map[string]client{}
		}
	}
	return r
}

func (r *registrar) stateFile() string { return filepath.Join(r.cfg.dataDir, "clients.json") }
func (r *registrar) keysFile() string  { return filepath.Join(r.cfg.dataDir, "authorized_keys") }

// lanIP is the address the box uses to reach the internet (no packet is sent).
func lanIP() string {
	c, err := net.Dial("udp4", "1.1.1.1:53")
	if err != nil {
		return ""
	}
	defer c.Close()
	return c.LocalAddr().(*net.UDPAddr).IP.String()
}

// privateSource: only the LAN, WireGuard (10.13.13.0/24) and the box itself may register.
func privateSource(ip netip.Addr) bool {
	return ip.IsPrivate() || ip.IsLoopback() || ip.IsLinkLocalUnicast()
}

func remoteIP(req *http.Request) (netip.Addr, error) {
	ap, err := netip.ParseAddrPort(req.RemoteAddr)
	if err != nil {
		return netip.Addr{}, err
	}
	return ap.Addr().Unmap(), nil
}

func (r *registrar) authorized(pub ssh.PublicKey) bool {
	data, err := os.ReadFile(r.keysFile())
	if err != nil {
		log.Printf("cannot read %s: %v", r.keysFile(), err)
		return false
	}
	want := pub.Marshal()
	for len(bytes.TrimSpace(data)) > 0 {
		k, _, _, rest, err := ssh.ParseAuthorizedKey(data)
		if err != nil {
			break
		}
		if bytes.Equal(k.Marshal(), want) {
			return true
		}
		data = rest
	}
	return false
}

var nameRe = regexp.MustCompile(`^[a-z0-9][a-z0-9-]{0,31}$`)

func message(name, challenge string) []byte {
	return []byte(namespace + "\n" + name + "\n" + challenge + "\n")
}

func (r *registrar) routes() http.Handler {
	mux := http.NewServeMux()
	mux.HandleFunc("GET /healthz", func(w http.ResponseWriter, _ *http.Request) { fmt.Fprintln(w, "ok") })
	mux.HandleFunc("GET /challenge", r.challenge)
	mux.HandleFunc("POST /register", r.register)
	return http.HandlerFunc(func(w http.ResponseWriter, req *http.Request) {
		ip, err := remoteIP(req)
		if err != nil || !privateSource(ip) {
			http.Error(w, "lab: private networks only", http.StatusForbidden)
			return
		}
		mux.ServeHTTP(w, req)
	})
}

func (r *registrar) challenge(w http.ResponseWriter, req *http.Request) {
	ip, _ := remoteIP(req)
	b := make([]byte, 32)
	rand.Read(b)
	token := hex.EncodeToString(b)
	now := r.now()
	r.mu.Lock()
	for k, c := range r.challenges {
		if now.After(c.expires) {
			delete(r.challenges, k)
		}
	}
	full := len(r.challenges) >= maxChallenges
	if !full {
		r.challenges[token] = challenge{ip: ip, expires: now.Add(challengeTTL)}
	}
	r.mu.Unlock()
	if full {
		http.Error(w, "too many pending challenges, retry in a minute", http.StatusTooManyRequests)
		return
	}
	fmt.Fprintln(w, token)
}

func (r *registrar) register(w http.ResponseWriter, req *http.Request) {
	req.Body = http.MaxBytesReader(w, req.Body, 16<<10)
	if err := req.ParseForm(); err != nil {
		http.Error(w, err.Error(), http.StatusBadRequest)
		return
	}
	ip, _ := remoteIP(req)
	name := req.PostForm.Get("name")
	token := strings.TrimSpace(req.PostForm.Get("challenge"))
	if !nameRe.MatchString(name) {
		http.Error(w, "name: lowercase letters, digits and -, at most 32", http.StatusBadRequest)
		return
	}
	// the challenge is consumed whatever happens next: one try per challenge
	r.mu.Lock()
	c, ok := r.challenges[token]
	delete(r.challenges, token)
	r.mu.Unlock()
	if !ok || r.now().After(c.expires) || c.ip != ip {
		http.Error(w, "unknown, expired or foreign challenge: ask for a new one", http.StatusForbidden)
		return
	}
	pub, err := verifySSHSIG(req.PostForm.Get("signature"), namespace, message(name, token))
	if err != nil {
		log.Printf("register %s from %s refused: %v", name, ip, err)
		http.Error(w, "signature: "+err.Error(), http.StatusForbidden)
		return
	}
	fp := ssh.FingerprintSHA256(pub)
	if !r.authorized(pub) {
		log.Printf("register %s from %s refused: key %s is not in authorized_keys", name, ip, fp)
		http.Error(w, "key "+fp+" is not authorized on the lab", http.StatusForbidden)
		return
	}

	r.mu.Lock()
	prev := r.clients[name]
	r.clients[name] = client{IP: ip.String(), Key: fp, Updated: r.now().UTC()}
	err = r.saveLocked()
	r.mu.Unlock()
	if err != nil {
		http.Error(w, "saving registration: "+err.Error(), http.StatusInternalServerError)
		return
	}
	if prev.IP != ip.String() {
		log.Printf("registered %s at %s (was %q, key %s)", name, ip, prev.IP, fp)
	}
	if err := r.sync(req.Context()); err != nil {
		log.Printf("AdGuard update failed (retried every minute): %v", err)
		http.Error(w, "registered, but AdGuard was not updated: "+err.Error(), http.StatusBadGateway)
		return
	}
	fmt.Fprintf(w, "ip=%s\nlab_ip=%s\n", ip, r.lanIP())
}

func (r *registrar) saveLocked() error {
	data, err := json.MarshalIndent(r.clients, "", "  ")
	if err != nil {
		return err
	}
	tmp := r.stateFile() + ".tmp"
	if err := os.WriteFile(tmp, data, 0o600); err != nil {
		return err
	}
	return os.Rename(tmp, r.stateFile())
}

// prune drops computers that have not checked in for the TTL.
func (r *registrar) prune() {
	r.mu.Lock()
	defer r.mu.Unlock()
	changed := false
	for name, c := range r.clients {
		if r.now().Sub(c.Updated) > r.cfg.ttl {
			log.Printf("dropping %s (%s): no check-in for %s", name, c.IP, r.cfg.ttl)
			delete(r.clients, name)
			changed = true
		}
	}
	if changed {
		if err := r.saveLocked(); err != nil {
			log.Printf("saving registrations: %v", err)
		}
	}
}

// allowed is what AdGuard's allowed_clients should be.
func (r *registrar) allowed() []string {
	r.mu.Lock()
	defer r.mu.Unlock()
	if len(r.clients) == 0 {
		return []string{} // empty = everyone; never lock the network out
	}
	list := slices.Clone(r.cfg.alwaysAllow)
	for _, c := range r.clients {
		list = append(list, c.IP)
	}
	slices.Sort(list)
	return slices.Compact(list)
}

// sync writes the allowed list into AdGuard's access settings, keeping its other fields
// (disallowed clients, blocked hosts) as they are.
func (r *registrar) sync(ctx context.Context) error {
	want := r.allowed()
	req, _ := http.NewRequestWithContext(ctx, http.MethodGet, r.cfg.adguardURL+"/control/access/list", nil)
	resp, err := r.http.Do(req)
	if err != nil {
		return err
	}
	defer resp.Body.Close()
	if resp.StatusCode != http.StatusOK {
		return fmt.Errorf("GET access/list: %s", resp.Status)
	}
	access := map[string]any{}
	if err := json.NewDecoder(resp.Body).Decode(&access); err != nil {
		return err
	}
	var cur []string
	if list, ok := access["allowed_clients"].([]any); ok {
		for _, v := range list {
			if s, ok := v.(string); ok {
				cur = append(cur, s)
			}
		}
	}
	slices.Sort(cur)
	if slices.Equal(cur, want) {
		return nil
	}
	access["allowed_clients"] = want
	body, _ := json.Marshal(access)
	req, _ = http.NewRequestWithContext(ctx, http.MethodPost, r.cfg.adguardURL+"/control/access/set", bytes.NewReader(body))
	req.Header.Set("Content-Type", "application/json")
	resp2, err := r.http.Do(req)
	if err != nil {
		return err
	}
	resp2.Body.Close()
	if resp2.StatusCode != http.StatusOK {
		return fmt.Errorf("POST access/set: %s", resp2.Status)
	}
	if len(want) == 0 {
		log.Printf("AdGuard: no computers registered, DNS open to every client")
	} else {
		log.Printf("AdGuard: DNS allowed for %s", strings.Join(want, ", "))
	}
	return nil
}

func main() {
	cfg, err := loadConfig()
	if err != nil {
		log.Fatal(err)
	}
	if err := os.MkdirAll(cfg.dataDir, 0o700); err != nil {
		log.Fatal(err)
	}
	r := newRegistrar(cfg)
	go func() { // expire old registrations and keep AdGuard in step (it may start later)
		for {
			r.prune()
			if err := r.sync(context.Background()); err != nil {
				log.Printf("AdGuard update failed (retrying): %v", err)
			}
			time.Sleep(time.Minute)
		}
	}()
	srv := &http.Server{Addr: cfg.listen, Handler: r.routes(), ReadHeaderTimeout: 10 * time.Second}
	log.Printf("registrar listening on %s (keys %s, ttl %s)", cfg.listen, r.keysFile(), cfg.ttl)
	log.Fatal(srv.ListenAndServe())
}
