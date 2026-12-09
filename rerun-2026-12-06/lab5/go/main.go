// Lab #5 (Go): can each JWT library verify the ML-DSA-65 token? The ES256 token is the control; a copy of the
// ML-DSA-65 token with one signature byte changed must be rejected.
package main

import (
	"crypto/x509"
	"encoding/csv"
	"encoding/pem"
	"fmt"
	"os"
	"runtime"
	"runtime/debug"
	"strings"

	jose "github.com/go-jose/go-jose/v4"
	josejwt "github.com/go-jose/go-jose/v4/jwt"
	"github.com/golang-jwt/jwt/v5"
)

func read(a string) (string, any) {
	tok, _ := os.ReadFile("../keys/" + a + ".jwt")
	p, _ := os.ReadFile("../keys/" + a + ".pub.pem")
	b, _ := pem.Decode(p)
	k, err := x509.ParsePKIXPublicKey(b.Bytes)
	if err != nil {
		return strings.TrimSpace(string(tok)), err // the parse error is the key we hand over, so it shows in the result
	}
	return strings.TrimSpace(string(tok)), k
}
func tamper(t string) string {
	s := strings.Split(t, ".")
	i := len(s[2]) / 2
	c := "A"
	if s[2][i] == 'A' {
		c = "B"
	}
	s[2] = s[2][:i] + c + s[2][i+1:]
	return strings.Join(s, ".")
}
func ver(mod string) string {
	bi, _ := debug.ReadBuildInfo()
	for _, d := range bi.Deps {
		if d.Path == mod {
			return d.Version
		}
	}
	return "?"
}
func res(err error) string {
	if err == nil {
		return "verified"
	}
	m := strings.Split(err.Error(), "\n")[0]
	if len(m) > 110 {
		m = m[:110]
	}
	return "failed: " + m
}
func main() {
	rows := [][]string{}
	for _, c := range []struct {
		alg, label string
		bad        bool
	}{{"ES256", "ES256", false}, {"ML-DSA-65", "ML-DSA-65", false}, {"ML-DSA-65", "ML-DSA-65 tampered", true}} {
		tok, key := read(c.alg)
		if c.bad {
			tok = tamper(tok)
		}
		// golang-jwt/jwt v5
		_, err := jwt.Parse(tok, func(t *jwt.Token) (any, error) {
			if e, ok := key.(error); ok {
				return nil, e
			}
			return key, nil
		}, jwt.WithValidMethods([]string{c.alg}), jwt.WithAudience("s6BhdRkqt3"))
		rows = append(rows, []string{"Go " + runtime.Version(), "golang-jwt/jwt v5", ver("github.com/golang-jwt/jwt/v5"), c.label, res(err)})
		// go-jose v4: the key comes from the JWK (for ML-DSA the IETF "AKP" key type), so Go's x509 is not involved
		err = func() error {
			t, err := josejwt.ParseSigned(tok, []jose.SignatureAlgorithm{jose.SignatureAlgorithm(c.alg)})
			if err != nil {
				return err
			}
			jb, _ := os.ReadFile("../keys/" + c.alg + ".pub.jwk.json")
			var jk jose.JSONWebKey
			if err := jk.UnmarshalJSON(jb); err != nil {
				return err
			}
			var cl josejwt.Claims
			return t.Claims(jk.Key, &cl)
		}()
		rows = append(rows, []string{"Go " + runtime.Version(), "go-jose v4", ver("github.com/go-jose/go-jose/v4"), c.label, res(err)})
	}
	f, _ := os.OpenFile("../out/go.csv", os.O_APPEND|os.O_CREATE|os.O_WRONLY, 0644)
	w := csv.NewWriter(f)
	w.WriteAll(rows)
	f.Close()
	for _, r := range rows {
		fmt.Println(strings.Join(r, " | "))
	}
}
