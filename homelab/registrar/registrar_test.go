package main

import (
	"crypto/ed25519"
	"crypto/rand"
	"encoding/base64"
	"encoding/json"
	"io"
	"net/http"
	"net/http/httptest"
	"net/url"
	"os"
	"os/exec"
	"path/filepath"
	"slices"
	"strings"
	"sync"
	"testing"
	"time"

	"golang.org/x/crypto/ssh"
)

// sign makes an armored SSHSIG the way `ssh-keygen -Y sign` does.
func sign(t *testing.T, priv ed25519.PrivateKey, ns string, msg []byte) string {
	t.Helper()
	signer, err := ssh.NewSignerFromKey(priv)
	if err != nil {
		t.Fatal(err)
	}
	data, _ := signedData(ns, "sha512", msg)
	sig, err := signer.Sign(rand.Reader, data)
	if err != nil {
		t.Fatal(err)
	}
	blob := []byte(sigMagic)
	blob = append(blob, 0, 0, 0, 1)
	blob = sshString(blob, signer.PublicKey().Marshal())
	blob = sshString(blob, []byte(ns))
	blob = sshString(blob, nil)
	blob = sshString(blob, []byte("sha512"))
	blob = sshString(blob, ssh.Marshal(sig))
	return "-----BEGIN SSH SIGNATURE-----\n" + base64.StdEncoding.EncodeToString(blob) + "\n-----END SSH SIGNATURE-----\n"
}

func newKey(t *testing.T) (ed25519.PrivateKey, string) {
	t.Helper()
	pub, priv, _ := ed25519.GenerateKey(rand.Reader)
	sp, _ := ssh.NewPublicKey(pub)
	return priv, strings.TrimSpace(string(ssh.MarshalAuthorizedKey(sp)))
}

func TestVerifySSHSIG(t *testing.T) {
	priv, _ := newKey(t)
	msg := message("desktop", "abc")
	armored := sign(t, priv, namespace, msg)
	if _, err := verifySSHSIG(armored, namespace, msg); err != nil {
		t.Fatalf("valid signature refused: %v", err)
	}
	if _, err := verifySSHSIG(armored, namespace, message("desktop", "abd")); err == nil {
		t.Fatal("signature over another message accepted")
	}
	if _, err := verifySSHSIG(sign(t, priv, "git", msg), namespace, msg); err == nil {
		t.Fatal("signature from another namespace accepted")
	}
	if _, err := verifySSHSIG("garbage", namespace, msg); err == nil {
		t.Fatal("garbage accepted")
	}
}

// The real client signs with ssh-keygen; check the formats agree.
func TestVerifyOpenSSHSignature(t *testing.T) {
	if _, err := exec.LookPath("ssh-keygen"); err != nil {
		t.Skip("ssh-keygen not installed")
	}
	dir := t.TempDir()
	key := filepath.Join(dir, "id")
	if out, err := exec.Command("ssh-keygen", "-q", "-t", "ed25519", "-N", "", "-f", key).CombinedOutput(); err != nil {
		t.Fatalf("keygen: %v %s", err, out)
	}
	msg := message("work", "0123")
	os.WriteFile(filepath.Join(dir, "msg"), msg, 0o600)
	if out, err := exec.Command("ssh-keygen", "-Y", "sign", "-n", namespace, "-f", key, filepath.Join(dir, "msg")).CombinedOutput(); err != nil {
		t.Fatalf("sign: %v %s", err, out)
	}
	sig, _ := os.ReadFile(filepath.Join(dir, "msg.sig"))
	pub, err := verifySSHSIG(string(sig), namespace, msg)
	if err != nil {
		t.Fatalf("ssh-keygen signature refused: %v", err)
	}
	want, _ := os.ReadFile(key + ".pub")
	if !strings.HasPrefix(string(want), strings.TrimSpace(string(ssh.MarshalAuthorizedKey(pub)))) {
		t.Fatal("returned key is not the signer's")
	}
}

type fakeAdGuard struct {
	mu     sync.Mutex
	access map[string]any
}

func (f *fakeAdGuard) ServeHTTP(w http.ResponseWriter, r *http.Request) {
	f.mu.Lock()
	defer f.mu.Unlock()
	switch r.URL.Path {
	case "/control/access/list":
		json.NewEncoder(w).Encode(f.access)
	case "/control/access/set":
		json.NewDecoder(r.Body).Decode(&f.access)
	default:
		http.NotFound(w, r)
	}
}

func (f *fakeAdGuard) allowed() []string {
	f.mu.Lock()
	defer f.mu.Unlock()
	var out []string
	for _, v := range f.access["allowed_clients"].([]any) {
		out = append(out, v.(string))
	}
	return out
}

func TestRegisterFlow(t *testing.T) {
	ag := &fakeAdGuard{access: map[string]any{"allowed_clients": []any{}, "disallowed_clients": []any{"6.6.6.6"}, "blocked_hosts": []any{"x.example"}}}
	agSrv := httptest.NewServer(ag)
	defer agSrv.Close()

	dir := t.TempDir()
	priv, authLine := newKey(t)
	strangerPriv, _ := newKey(t)
	os.WriteFile(filepath.Join(dir, "authorized_keys"), []byte("# my computers\n"+authLine+" desktop\n"), 0o600)

	r := newRegistrar(config{dataDir: dir, adguardURL: agSrv.URL, ttl: time.Hour, alwaysAllow: []string{"127.0.0.1"}})
	r.lanIP = func() string { return "192.168.1.5" }
	srv := httptest.NewServer(r.routes()) // the test client connects from 127.0.0.1
	defer srv.Close()

	getChallenge := func() string {
		resp, err := http.Get(srv.URL + "/challenge")
		if err != nil || resp.StatusCode != 200 {
			t.Fatalf("challenge: %v %v", err, resp)
		}
		b, _ := io.ReadAll(resp.Body)
		return strings.TrimSpace(string(b))
	}
	post := func(name, ch, sig string) (int, string) {
		resp, err := http.PostForm(srv.URL+"/register", url.Values{"name": {name}, "challenge": {ch}, "signature": {sig}})
		if err != nil {
			t.Fatal(err)
		}
		b, _ := io.ReadAll(resp.Body)
		return resp.StatusCode, string(b)
	}

	// nobody registered yet: AdGuard stays open
	if err := r.sync(t.Context()); err != nil {
		t.Fatal(err)
	}
	if got := ag.allowed(); len(got) != 0 {
		t.Fatalf("allowed before any registration = %v, want empty (everyone)", got)
	}

	ch := getChallenge()
	if code, body := post("desktop", ch, sign(t, strangerPriv, namespace, message("desktop", ch))); code != 403 || !strings.Contains(body, "not authorized") {
		t.Fatalf("unknown key: %d %s", code, body)
	}
	if code, _ := post("desktop", ch, sign(t, priv, namespace, message("desktop", ch))); code != 403 {
		t.Fatalf("challenge reused after a failed try: %d", code)
	}

	ch = getChallenge()
	code, body := post("desktop", ch, sign(t, priv, namespace, message("desktop", ch)))
	if code != 200 || !strings.Contains(body, "ip=127.0.0.1") || !strings.Contains(body, "lab_ip=192.168.1.5") {
		t.Fatalf("register: %d %s", code, body)
	}
	if code, _ := post("desktop", ch, sign(t, priv, namespace, message("desktop", ch))); code != 403 {
		t.Fatalf("replayed registration accepted: %d", code)
	}
	if got := ag.allowed(); !slices.Equal(got, []string{"127.0.0.1"}) {
		t.Fatalf("allowed = %v", got)
	}
	if ag.access["blocked_hosts"].([]any)[0] != "x.example" || ag.access["disallowed_clients"].([]any)[0] != "6.6.6.6" {
		t.Fatalf("other access settings not kept: %v", ag.access)
	}

	// state survives a restart; expired computers are dropped and AdGuard reopens
	r2 := newRegistrar(r.cfg)
	if r2.clients["desktop"].IP != "127.0.0.1" {
		t.Fatalf("registration not persisted: %v", r2.clients)
	}
	r2.now = func() time.Time { return time.Now().Add(2 * time.Hour) }
	r2.prune()
	if err := r2.sync(t.Context()); err != nil {
		t.Fatal(err)
	}
	if got := ag.allowed(); len(got) != 0 {
		t.Fatalf("after expiry allowed = %v, want empty", got)
	}
}

func TestBadNameAndPublicSource(t *testing.T) {
	r := newRegistrar(config{dataDir: t.TempDir(), ttl: time.Hour})
	h := r.routes()
	req := httptest.NewRequest("GET", "/challenge", nil)
	req.RemoteAddr = "203.0.113.9:4000"
	w := httptest.NewRecorder()
	h.ServeHTTP(w, req)
	if w.Code != 403 {
		t.Fatalf("public address got %d", w.Code)
	}
	req = httptest.NewRequest("POST", "/register", strings.NewReader("name=Bad Name"))
	req.Header.Set("Content-Type", "application/x-www-form-urlencoded")
	req.RemoteAddr = "10.13.13.2:4000"
	w = httptest.NewRecorder()
	h.ServeHTTP(w, req)
	if w.Code != 400 {
		t.Fatalf("bad name got %d", w.Code)
	}
}
