// CysecIn PQC research, Lab 4x: signatures per second on one core, Go's standard library (crypto/mldsa is new in
// Go 1.27) and Cloudflare CIRCL. Usage: ./bench-go [seconds]
// Prints CSV lines: library,version,algorithm,operation,ops_per_sec
//
// Fairness rules, the same in every harness of this lab:
//   - ML-DSA signing loops until a candidate passes (rejection sampling), so one fixed key and one fixed message
//     can be lucky or unlucky every time. Each signing call therefore signs a new message (a counter), and
//     signing is hedged (randomized), the FIPS 204 default. CIRCL's Scheme().Sign is deterministic, so this file
//     calls SignTo(..., randomized=true) instead.
//   - Every timed loop runs after a 0.5 s warm-up; the program is pinned to one core by run.sh.
package main

import (
	"crypto"
	"crypto/ecdsa"
	"crypto/ed25519"
	"crypto/elliptic"
	"crypto/mldsa"
	"crypto/rand"
	"crypto/rsa"
	"crypto/sha256"
	"encoding/binary"
	"fmt"
	"os"
	"runtime"
	"runtime/debug"
	"strconv"
	"time"

	"github.com/cloudflare/circl/sign/mldsa/mldsa44"
	"github.com/cloudflare/circl/sign/mldsa/mldsa65"
	"github.com/cloudflare/circl/sign/mldsa/mldsa87"
)

var secs = 3.0
var sink any
var msg = make([]byte, 32)  // fixed message for verify
var vmsg = make([]byte, 32) // a new message for every signing call
var ctr uint64

func vary() []byte { ctr++; binary.LittleEndian.PutUint64(vmsg, ctr); return vmsg }

func rate(f func()) float64 {
	warm := time.Now().Add(500 * time.Millisecond)
	for time.Now().Before(warm) {
		f()
	}
	t0 := time.Now()
	stop := t0.Add(time.Duration(secs * float64(time.Second)))
	n := 0
	for {
		f()
		n++
		if t := time.Now(); !t.Before(stop) {
			return float64(n) / t.Sub(t0).Seconds()
		}
	}
}

func row(lib, ver, alg, op string, r float64) { fmt.Printf("%s,%s,%s,%s,%.1f\n", lib, ver, alg, op, r) }

func bench3(lib, ver, alg string, keygen func(), sign func(m []byte), verify func() bool) {
	row(lib, ver, alg, "keygen", rate(keygen))
	row(lib, ver, alg, "sign", rate(func() { sign(vary()) }))
	row(lib, ver, alg, "verify", rate(func() {
		if !verify() {
			panic("verify failed: " + lib + " " + alg)
		}
	}))
}

func check(ok bool, what string) {
	if !ok {
		panic("self-check failed: " + what)
	}
}

func main() {
	if len(os.Args) > 1 {
		secs, _ = strconv.ParseFloat(os.Args[1], 64)
	}
	gov := runtime.Version()
	circl := "?"
	if bi, ok := debug.ReadBuildInfo(); ok {
		for _, d := range bi.Deps {
			if d.Path == "github.com/cloudflare/circl" {
				circl = d.Version
			}
		}
	}
	cv := circl + " (Go " + gov + ")"

	// Cloudflare CIRCL, hedged signing.
	{
		pk, sk, _ := mldsa44.GenerateKey(rand.Reader)
		sig, good := make([]byte, mldsa44.SignatureSize), make([]byte, mldsa44.SignatureSize)
		check(mldsa44.SignTo(sk, msg, nil, true, good) == nil && mldsa44.Verify(pk, msg, nil, good), "CIRCL ML-DSA-44")
		bench3("CIRCL", cv, "ML-DSA-44", func() { _, sink, _ = mldsa44.GenerateKey(rand.Reader) },
			func(m []byte) { _ = mldsa44.SignTo(sk, m, nil, true, sig) }, func() bool { return mldsa44.Verify(pk, msg, nil, good) })
	}
	{
		pk, sk, _ := mldsa65.GenerateKey(rand.Reader)
		sig, good := make([]byte, mldsa65.SignatureSize), make([]byte, mldsa65.SignatureSize)
		check(mldsa65.SignTo(sk, msg, nil, true, good) == nil && mldsa65.Verify(pk, msg, nil, good), "CIRCL ML-DSA-65")
		bench3("CIRCL", cv, "ML-DSA-65", func() { _, sink, _ = mldsa65.GenerateKey(rand.Reader) },
			func(m []byte) { _ = mldsa65.SignTo(sk, m, nil, true, sig) }, func() bool { return mldsa65.Verify(pk, msg, nil, good) })
	}
	{
		pk, sk, _ := mldsa87.GenerateKey(rand.Reader)
		sig, good := make([]byte, mldsa87.SignatureSize), make([]byte, mldsa87.SignatureSize)
		check(mldsa87.SignTo(sk, msg, nil, true, good) == nil && mldsa87.Verify(pk, msg, nil, good), "CIRCL ML-DSA-87")
		bench3("CIRCL", cv, "ML-DSA-87", func() { _, sink, _ = mldsa87.GenerateKey(rand.Reader) },
			func(m []byte) { _ = mldsa87.SignTo(sk, m, nil, true, sig) }, func() bool { return mldsa87.Verify(pk, msg, nil, good) })
	}

	// Go standard library: crypto/mldsa (Sign is hedged; SignDeterministic is the other one).
	for _, p := range []mldsa.Parameters{mldsa.MLDSA44(), mldsa.MLDSA65(), mldsa.MLDSA87()} {
		sk, err := mldsa.GenerateKey(p)
		check(err == nil, "crypto/mldsa keygen")
		pk := sk.PublicKey()
		good, err := sk.Sign(nil, msg, nil)
		check(err == nil && mldsa.Verify(pk, msg, good, nil) == nil, "crypto/mldsa "+p.String())
		bench3("Go", gov, p.String(), func() { sink, _ = mldsa.GenerateKey(p) },
			func(m []byte) { sink, _ = sk.Sign(nil, m, nil) }, func() bool { return mldsa.Verify(pk, msg, good, nil) == nil })
	}

	// Go standard library, today's algorithms. Signing hashes its message with SHA-256, as TLS does.
	d := sha256.Sum256(msg)
	ek, _ := ecdsa.GenerateKey(elliptic.P256(), rand.Reader)
	es, _ := ecdsa.SignASN1(rand.Reader, ek, d[:])
	bench3("Go", gov, "ECDSA-P256", func() { sink, _ = ecdsa.GenerateKey(elliptic.P256(), rand.Reader) },
		func(m []byte) { h := sha256.Sum256(m); sink, _ = ecdsa.SignASN1(rand.Reader, ek, h[:]) },
		func() bool { return ecdsa.VerifyASN1(&ek.PublicKey, d[:], es) })
	pub, priv, _ := ed25519.GenerateKey(rand.Reader)
	edsig := ed25519.Sign(priv, msg)
	bench3("Go", gov, "Ed25519", func() { _, sink, _ = ed25519.GenerateKey(rand.Reader) },
		func(m []byte) { sink = ed25519.Sign(priv, m) }, func() bool { return ed25519.Verify(pub, msg, edsig) })
	rk, _ := rsa.GenerateKey(rand.Reader, 2048)
	rs, _ := rsa.SignPKCS1v15(rand.Reader, rk, crypto.SHA256, d[:])
	bench3("Go", gov, "RSA-2048", func() { sink, _ = rsa.GenerateKey(rand.Reader, 2048) },
		func(m []byte) {
			h := sha256.Sum256(m)
			sink, _ = rsa.SignPKCS1v15(rand.Reader, rk, crypto.SHA256, h[:])
		},
		func() bool { return rsa.VerifyPKCS1v15(&rk.PublicKey, crypto.SHA256, d[:], rs) == nil })
}
