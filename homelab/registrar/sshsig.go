package main

import (
	"bytes"
	"crypto/sha256"
	"crypto/sha512"
	"encoding/base64"
	"encoding/binary"
	"errors"
	"fmt"
	"strings"

	"golang.org/x/crypto/ssh"
)

// SSHSIG: the signature format of `ssh-keygen -Y sign`, so clients need only OpenSSH
// (https://github.com/openssh/openssh-portable/blob/master/PROTOCOL.sshsig).
const sigMagic = "SSHSIG"

// sshString appends an SSH wire-format string (uint32 length + bytes).
func sshString(b []byte, s []byte) []byte {
	b = binary.BigEndian.AppendUint32(b, uint32(len(s)))
	return append(b, s...)
}

func readString(b []byte) ([]byte, []byte, error) {
	if len(b) < 4 {
		return nil, nil, errors.New("truncated signature")
	}
	n := binary.BigEndian.Uint32(b)
	if uint64(len(b)-4) < uint64(n) {
		return nil, nil, errors.New("truncated signature")
	}
	return b[4 : 4+n], b[4+n:], nil
}

// dearmor decodes the -----BEGIN SSH SIGNATURE----- block.
func dearmor(armored string) ([]byte, error) {
	const begin, end = "-----BEGIN SSH SIGNATURE-----", "-----END SSH SIGNATURE-----"
	s := strings.TrimSpace(armored)
	i, j := strings.Index(s, begin), strings.Index(s, end)
	if i < 0 || j < i {
		return nil, errors.New("not an SSH signature")
	}
	body := strings.Join(strings.Fields(s[i+len(begin):j]), "")
	return base64.StdEncoding.DecodeString(body)
}

// signedData is what the signer actually signed: the message's hash wrapped with the
// namespace, so a signature made for something else (git commits, files) never verifies.
func signedData(namespace, hashAlg string, msg []byte) ([]byte, error) {
	var h []byte
	switch hashAlg {
	case "sha512":
		s := sha512.Sum512(msg)
		h = s[:]
	case "sha256":
		s := sha256.Sum256(msg)
		h = s[:]
	default:
		return nil, fmt.Errorf("unsupported hash %q", hashAlg)
	}
	d := []byte(sigMagic)
	d = sshString(d, []byte(namespace))
	d = sshString(d, nil) // reserved
	d = sshString(d, []byte(hashAlg))
	return sshString(d, h), nil
}

// verifySSHSIG checks an armored ed25519 signature of msg in namespace and returns the
// key that made it; the caller decides whether that key is authorized.
func verifySSHSIG(armored, namespace string, msg []byte) (ssh.PublicKey, error) {
	blob, err := dearmor(armored)
	if err != nil {
		return nil, err
	}
	if !bytes.HasPrefix(blob, []byte(sigMagic)) || len(blob) < len(sigMagic)+4 {
		return nil, errors.New("not an SSHSIG signature")
	}
	rest := blob[len(sigMagic):]
	if v := binary.BigEndian.Uint32(rest); v != 1 {
		return nil, fmt.Errorf("unsupported SSHSIG version %d", v)
	}
	rest = rest[4:]
	fields := make([][]byte, 5) // public key, namespace, reserved, hash, signature
	for i := range fields {
		if fields[i], rest, err = readString(rest); err != nil {
			return nil, err
		}
	}
	if string(fields[1]) != namespace {
		return nil, fmt.Errorf("signature namespace %q, want %q", fields[1], namespace)
	}
	pub, err := ssh.ParsePublicKey(fields[0])
	if err != nil {
		return nil, err
	}
	if pub.Type() != ssh.KeyAlgoED25519 {
		return nil, fmt.Errorf("key type %s: only ssh-ed25519 keys are accepted", pub.Type())
	}
	var sig ssh.Signature
	if err := ssh.Unmarshal(fields[4], &sig); err != nil {
		return nil, err
	}
	data, err := signedData(namespace, string(fields[3]), msg)
	if err != nil {
		return nil, err
	}
	if err := pub.Verify(data, &sig); err != nil {
		return nil, errors.New("bad signature")
	}
	return pub, nil
}
