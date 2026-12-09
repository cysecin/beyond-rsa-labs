// Lab 8 tools, one static binary:
//
//	tokens    the lab tokens: the Lab 1x claim set signed with ES256 and ML-DSA-44, -65 and -87 (JWS compact form)
//	h2srv     an HTTP/2 server that records every header block and how the client compressed it (h2srv.go)
//	get       a Go HTTP/2 or HTTP/3 client: N calls with a bearer token, one after another or all at once
//	limits    how many token-sized headers a server takes in one request before it refuses
//	settings  the HTTP/2 SETTINGS a server sends; settings3 the HTTP/3 SETTINGS (QPACK table capacity)
//	grpcsrv   a gRPC server (grpc-go) that accepts any method; grpccli calls it N times with a bearer token
//	shaper    a slow uplink without netem: holds every outgoing packet to the server for its share of the bit
//	          rate, plus a fixed delay (iptables NFQUEUE)
package main

import (
	"bufio"
	"context"
	"crypto"
	"crypto/ecdsa"
	"crypto/elliptic"
	"crypto/rand"
	"crypto/sha256"
	"crypto/tls"
	"crypto/x509"
	"encoding/base64"
	"encoding/binary"
	"encoding/json"
	"flag"
	"fmt"
	"compress/flate"
	"crypto/rsa"
	"io"
	"log"
	"net/url"
	"math/big"
	"net"
	"net/http"
	"os"
	"path/filepath"
	"strings"
	"sync"
	"time"

	"github.com/cloudflare/circl/sign"
	"github.com/cloudflare/circl/sign/mldsa/mldsa44"
	"github.com/cloudflare/circl/sign/mldsa/mldsa65"
	"github.com/cloudflare/circl/sign/mldsa/mldsa87"
	nfqueue "github.com/florianl/go-nfqueue/v2"
	"github.com/quic-go/quic-go"
	"github.com/quic-go/quic-go/http3"
	"golang.org/x/net/http2"
	"google.golang.org/grpc"
	"google.golang.org/grpc/credentials"
	"google.golang.org/grpc/metadata"
)

func main() {
	if len(os.Args) < 2 {
		fmt.Fprintln(os.Stderr, "usage: lab8 tokens|h2srv|get|limits|settings|settings3|grpcsrv|grpccli|shaper [flags]")
		os.Exit(2)
	}
	cmds := map[string]func([]string){"tokens": tokens, "verify": verify, "samlurl": samlurl, "fetch": fetch, "h2srv": h2srv, "get": get, "limits": limits,
		"settings": settings, "settings3": settings3, "grpcsrv": grpcsrv, "grpccli": grpccli, "shaper": shaper}
	f, ok := cmds[os.Args[1]]
	if !ok {
		fmt.Fprintln(os.Stderr, "unknown command", os.Args[1])
		os.Exit(2)
	}
	f(os.Args[2:])
}

// ---------- tokens ----------

const claims = `{"iss":"https://login.example.com","sub":"248289761001","aud":"s6BhdRkqt3","nonce":"n-0S6_WzA2Mj","exp":1796256000,"iat":1796252400,"auth_time":1796252390,"email":"jane.doe@example.com","email_verified":true,"name":"Jane Doe","groups":["finance","approvers"],"amr":["pwd","mfa"]}`

func b64u(b []byte) string { return base64.RawURLEncoding.EncodeToString(b) }

func tokens(args []string) {
	fs := flag.NewFlagSet("tokens", flag.ExitOnError)
	out := fs.String("out", "tokens", "")
	fs.Parse(args)
	os.MkdirAll(*out, 0o755)
	payload := b64u([]byte(claims))
	signingInput := func(alg string) string {
		return b64u([]byte(fmt.Sprintf(`{"alg":"%s","typ":"JWT","kid":"lab-2026-12"}`, alg))) + "." + payload
	}
	w := bufio.NewWriter(os.Stdout)
	defer w.Flush()
	fmt.Fprintln(w, "alg,signature_bytes,jwt_bytes,verified")
	// ES256: a real P-256 signature, raw r||s (RFC 7518, section 3.4)
	k, _ := ecdsa.GenerateKey(elliptic.P256(), rand.Reader)
	in := signingInput("ES256")
	h := sha256.Sum256([]byte(in))
	r, s, _ := ecdsa.Sign(rand.Reader, k, h[:])
	sig := make([]byte, 64)
	r.FillBytes(sig[:32])
	s.FillBytes(sig[32:])
	ok := ecdsa.Verify(&k.PublicKey, h[:], r, s)
	jwt := in + "." + b64u(sig)
	os.WriteFile(filepath.Join(*out, "ES256.jwt"), []byte(jwt), 0o644)
	fmt.Fprintf(w, "ES256,%d,%d,%v\n", len(sig), len(jwt), ok)
	for _, sc := range []struct {
		alg string
		s   sign.Scheme
	}{{"ML-DSA-44", mldsa44.Scheme()}, {"ML-DSA-65", mldsa65.Scheme()}, {"ML-DSA-87", mldsa87.Scheme()}} {
		pk, sk, err := sc.s.GenerateKey()
		if err != nil {
			log.Fatal(err)
		}
		in := signingInput(sc.alg)
		sig := sc.s.Sign(sk, []byte(in), nil)
		ok := sc.s.Verify(pk, []byte(in), sig, nil)
		jwt := in + "." + b64u(sig)
		os.WriteFile(filepath.Join(*out, sc.alg+".jwt"), []byte(jwt), 0o644)
		fmt.Fprintf(w, "%s,%d,%d,%v\n", sc.alg, len(sig), len(jwt), ok)
	}
	_ = crypto.SHA256
}

// verify checks JWS compact tokens against a JWKS (ES256 keys, and ML-DSA keys as "AKP" JWKs with "pub"), with
// Go's crypto/ecdsa and CIRCL's ML-DSA: an independent check of signatures made elsewhere (here, by the identity
// provider). Prints CSV: file,alg,kid,jwt_bytes,signature_bytes,verified
func verify(args []string) {
	fs := flag.NewFlagSet("verify", flag.ExitOnError)
	jwksFile := fs.String("jwks", "", "JWKS file")
	fs.Parse(args)
	var set struct {
		Keys []map[string]string `json:"keys"`
	}
	b, err := os.ReadFile(*jwksFile)
	if err != nil {
		log.Fatal(err)
	}
	if err := json.Unmarshal(b, &set); err != nil {
		log.Fatal(err)
	}
	dec := func(s string) []byte { v, _ := base64.RawURLEncoding.DecodeString(s); return v }
	schemes := map[string]sign.Scheme{"ML-DSA-44": mldsa44.Scheme(), "ML-DSA-65": mldsa65.Scheme(), "ML-DSA-87": mldsa87.Scheme()}
	fmt.Println("file,alg,kid,jwt_bytes,signature_bytes,verified")
	for _, f := range fs.Args() {
		tok := readToken(f)
		parts := strings.Split(tok, ".")
		var hdr struct{ Alg, Kid string }
		json.Unmarshal(dec(parts[0]), &hdr)
		in, sig := []byte(parts[0]+"."+parts[1]), dec(parts[2])
		ok := false
		for _, k := range set.Keys {
			if k["kid"] != hdr.Kid {
				continue
			}
			switch {
			case hdr.Alg == "ES256" && k["kty"] == "EC" && len(sig) == 64:
				pk := &ecdsa.PublicKey{Curve: elliptic.P256(), X: new(big.Int).SetBytes(dec(k["x"])), Y: new(big.Int).SetBytes(dec(k["y"]))}
				h := sha256.Sum256(in)
				ok = ecdsa.Verify(pk, h[:], new(big.Int).SetBytes(sig[:32]), new(big.Int).SetBytes(sig[32:]))
			case k["kty"] == "AKP" && schemes[hdr.Alg] != nil:
				pk, err := schemes[hdr.Alg].UnmarshalBinaryPublicKey(dec(k["pub"]))
				ok = err == nil && schemes[hdr.Alg].Verify(pk, in, sig, nil)
			}
		}
		fmt.Printf("%s,%s,%s,%d,%d,%v\n", filepath.Base(f), hdr.Alg, hdr.Kid, len(tok), len(sig), ok)
	}
}

// samlurl builds a signed SAML 2.0 AuthnRequest for the HTTP-Redirect binding (SAML bindings, section 3.4.4.1: the
// request is deflated, base64-encoded and URL-encoded; the signature covers
// "SAMLRequest=...&RelayState=...&SigAlg=..." and travels as one more query parameter) with RSA-SHA256, ECDSA P-256
// and ML-DSA-44/65/87, and writes each full login address to <out>/<alg>.url. Prints CSV:
// alg,signature_bytes,signature_param_chars,url_bytes
func samlurl(args []string) {
	fs := flag.NewFlagSet("samlurl", flag.ExitOnError)
	out := fs.String("out", "saml", "")
	base := fs.String("base", "https://nginx.lab8.test/saml/sso", "the identity provider's single sign-on address")
	uris := fs.String("uris", "", "comma-separated SigAlg URIs for ML-DSA-44,ML-DSA-65,ML-DSA-87")
	fs.Parse(args)
	os.MkdirAll(*out, 0o755)
	req := `<samlp:AuthnRequest xmlns:samlp="urn:oasis:names:tc:SAML:2.0:protocol" xmlns:saml="urn:oasis:names:tc:SAML:2.0:assertion" ` +
		`ID="_8e8dc5f69a98cc4c1ff3427e5ce34606fd672f91e6" Version="2.0" IssueInstant="2026-12-05T14:00:00Z" ` +
		`Destination="https://idp.example.com/saml/sso" ProtocolBinding="urn:oasis:names:tc:SAML:2.0:bindings:HTTP-POST" ` +
		`AssertionConsumerServiceURL="https://sp.example.com/saml/acs"><saml:Issuer>https://sp.example.com/saml/metadata</saml:Issuer>` +
		`<samlp:NameIDPolicy Format="urn:oasis:names:tc:SAML:1.1:nameid-format:emailAddress" AllowCreate="true"/></samlp:AuthnRequest>`
	var zb strings.Builder
	zw, _ := flate.NewWriter(&zb, flate.BestCompression)
	zw.Write([]byte(req))
	zw.Close()
	samlReq := base64.StdEncoding.EncodeToString([]byte(zb.String()))
	relay := "https://sp.example.com/app/dashboard"
	u := strings.Split(*uris, ",")
	type algo struct {
		name, uri string
		sign      func([]byte) []byte
	}
	rk, _ := rsa.GenerateKey(rand.Reader, 2048)
	ek, _ := ecdsa.GenerateKey(elliptic.P256(), rand.Reader)
	ml := func(sc sign.Scheme) func([]byte) []byte {
		_, sk, _ := sc.GenerateKey()
		return func(m []byte) []byte { return sc.Sign(sk, m, nil) }
	}
	algs := []algo{
		{"RSA-SHA256", "http://www.w3.org/2001/04/xmldsig-more#rsa-sha256", func(m []byte) []byte {
			h := sha256.Sum256(m)
			sig, _ := rsa.SignPKCS1v15(rand.Reader, rk, crypto.SHA256, h[:])
			return sig
		}},
		{"ECDSA-P256", "http://www.w3.org/2001/04/xmldsig-more#ecdsa-sha256", func(m []byte) []byte {
			h := sha256.Sum256(m)
			r, s, _ := ecdsa.Sign(rand.Reader, ek, h[:])
			sig := make([]byte, 64)
			r.FillBytes(sig[:32])
			s.FillBytes(sig[32:])
			return sig
		}},
	}
	if len(u) == 3 {
		algs = append(algs, algo{"ML-DSA-44", u[0], ml(mldsa44.Scheme())}, algo{"ML-DSA-65", u[1], ml(mldsa65.Scheme())},
			algo{"ML-DSA-87", u[2], ml(mldsa87.Scheme())})
	}
	fmt.Println("alg,signature_bytes,signature_param_chars,url_bytes")
	for _, a := range algs {
		signed := "SAMLRequest=" + url.QueryEscape(samlReq) + "&RelayState=" + url.QueryEscape(relay) + "&SigAlg=" + url.QueryEscape(a.uri)
		sig := a.sign([]byte(signed))
		sp := url.QueryEscape(base64.StdEncoding.EncodeToString(sig))
		full := *base + "?" + signed + "&Signature=" + sp
		os.WriteFile(filepath.Join(*out, a.name+".url"), []byte(full), 0o644)
		fmt.Printf("%s,%d,%d,%d\n", a.name, len(sig), len(sp), len(full))
	}
}

// fetch GETs each address in the given files over h1, h2 or h3, each on a fresh connection, and prints one JSON
// line per file: the status, or the error.
func fetch(args []string) {
	fs := flag.NewFlagSet("fetch", flag.ExitOnError)
	proto := fs.String("proto", "h2", "")
	ca := fs.String("ca", "/certs/ca.crt", "")
	host := fs.String("host", "", "replace the host in each address with this one")
	label := fs.String("label", "", "")
	fs.Parse(args)
	for _, f := range fs.Args() {
		raw := readToken(f)
		pu, err := url.Parse(raw)
		if err != nil {
			log.Fatal(err)
		}
		if *host != "" {
			pu.Host = *host
		}
		c, done := client(*proto, *ca, pu.Hostname(), true)
		r := map[string]any{"label": *label, "proto": *proto, "file": filepath.Base(f), "url_bytes": len(pu.String())}
		resp, err := c.Get(pu.String())
		if err != nil {
			r["result"], r["err"] = "error", err.Error()
		} else {
			io.Copy(io.Discard, resp.Body)
			resp.Body.Close()
			r["result"] = resp.Status
		}
		done()
		b, _ := json.Marshal(r)
		fmt.Println(string(b))
	}
}

func readToken(path string) string {
	if path == "" || path == "none" {
		return ""
	}
	b, err := os.ReadFile(path)
	if err != nil {
		log.Fatal(err)
	}
	return strings.TrimSpace(string(b))
}

func pool(ca string) *x509.CertPool {
	p := x509.NewCertPool()
	b, err := os.ReadFile(ca)
	if err != nil {
		log.Fatal(err)
	}
	p.AppendCertsFromPEM(b)
	return p
}

// ---------- get ----------

type getResult struct {
	Client   string  `json:"client"`
	Proto    string  `json:"proto"`
	Token    string  `json:"token"`
	Extra    int     `json:"extra_token_headers,omitempty"`
	Mode     string  `json:"mode"`
	N        int     `json:"n"`
	OK       int     `json:"ok"`
	Statuses string  `json:"statuses"`
	FirstErr string  `json:"first_err,omitempty"`
	MS       float64 `json:"ms"`
	Warm     bool    `json:"first_call_untimed,omitempty"`
	Started  string  `json:"started"`
}

func client(proto, ca, sni string, fresh bool) (*http.Client, func()) {
	tc := &tls.Config{RootCAs: pool(ca), ServerName: sni}
	if proto == "h3" {
		tr := &http3.Transport{TLSClientConfig: tc}
		return &http.Client{Transport: tr, Timeout: 120 * time.Second}, func() { tr.Close() }
	}
	// net/http's own HTTP/2 (Go 1.24 and later: Transport.Protocols), as a Go service would use it
	tr := &http.Transport{TLSClientConfig: tc, MaxConnsPerHost: 1, DisableCompression: true}
	tr.Protocols = new(http.Protocols)
	if proto == "h1" {
		tr.Protocols.SetHTTP1(true)
	} else {
		tr.Protocols.SetHTTP2(true)
	}
	_ = fresh
	return &http.Client{Transport: tr, Timeout: 120 * time.Second}, func() { tr.CloseIdleConnections() }
}

func addTokens(req *http.Request, tok string, extra int) {
	if tok == "" {
		return
	}
	req.Header.Set("Authorization", "Bearer "+tok)
	for i := 2; i <= extra+1; i++ {
		req.Header.Set(fmt.Sprintf("X-Token-%d", i), tok)
	}
}

func get(args []string) {
	fs := flag.NewFlagSet("get", flag.ExitOnError)
	base := fs.String("url", "https://h2.lab8.test/api/", "calls go to <url><i>")
	n := fs.Int("n", 100, "")
	tokFile := fs.String("token", "none", "file with the token, or none")
	extra := fs.Int("extra", 0, "extra headers carrying the same token (x-token-2...)")
	par := fs.Bool("parallel", false, "all calls at once instead of one after another")
	proto := fs.String("proto", "h2", "h2 or h3")
	ca := fs.String("ca", "/certs/ca.crt", "")
	sni := fs.String("sni", "", "")
	label := fs.String("label", "", "token label for the output")
	warm := fs.Bool("warm", false, "do not time the first call (it opens the connection); time the other n-1")
	fs.Parse(args)
	tok := readToken(*tokFile)
	c, done := client(*proto, *ca, *sni, false)
	defer done()
	res := getResult{Client: "go", Proto: *proto, Token: *label, Extra: *extra, N: *n, Mode: "sequential",
		Started: time.Now().UTC().Format(time.RFC3339Nano)}
	if *par {
		res.Mode = "parallel"
	}
	var mu sync.Mutex
	codes := map[string]int{}
	call := func(i int) {
		req, _ := http.NewRequest("GET", fmt.Sprintf("%s%d", *base, i), nil)
		addTokens(req, tok, *extra)
		resp, err := c.Do(req)
		mu.Lock()
		defer mu.Unlock()
		if err != nil {
			codes["error"]++
			if res.FirstErr == "" {
				res.FirstErr = err.Error()
			}
			return
		}
		io.Copy(io.Discard, resp.Body)
		resp.Body.Close()
		codes[fmt.Sprint(resp.StatusCode)]++
		if resp.StatusCode == 200 {
			res.OK++
		}
	}
	// the first call opens the connection, so both modes start from the same open connection
	t0 := time.Now()
	call(0)
	if *warm {
		t0 = time.Now()
	}
	if *par {
		var wg sync.WaitGroup
		for i := 1; i < *n; i++ {
			wg.Add(1)
			go func(i int) { defer wg.Done(); call(i) }(i)
		}
		wg.Wait()
	} else {
		for i := 1; i < *n; i++ {
			call(i)
		}
	}
	res.MS = float64(time.Since(t0).Microseconds()) / 1000
	res.Warm = *warm
	b, _ := json.Marshal(codes)
	res.Statuses = string(b)
	out, _ := json.Marshal(res)
	fmt.Println(string(out))
}

// ---------- limits ----------

func limits(args []string) {
	fs := flag.NewFlagSet("limits", flag.ExitOnError)
	url := fs.String("url", "https://h2.lab8.test/api/limit", "")
	tokFile := fs.String("token", "", "")
	max := fs.Int("max", 6, "most token headers to try")
	proto := fs.String("proto", "h2", "")
	ca := fs.String("ca", "/certs/ca.crt", "")
	sni := fs.String("sni", "", "")
	label := fs.String("label", "", "")
	fs.Parse(args)
	tok := readToken(*tokFile)
	for k := 1; k <= *max; k++ {
		c, done := client(*proto, *ca, *sni, true) // a fresh connection for every size
		req, _ := http.NewRequest("GET", *url, nil)
		addTokens(req, tok, k-1)
		resp, err := c.Do(req)
		r := map[string]any{"label": *label, "proto": *proto, "token_headers": k, "header_bytes": k * (len(tok) + 20)}
		if err != nil {
			r["result"] = "error"
			r["err"] = err.Error()
		} else {
			io.Copy(io.Discard, resp.Body)
			resp.Body.Close()
			r["result"] = resp.Status
		}
		done()
		b, _ := json.Marshal(r)
		fmt.Println(string(b))
	}
}

// ---------- settings ----------

func settings(args []string) {
	fs := flag.NewFlagSet("settings", flag.ExitOnError)
	addr := fs.String("addr", "", "host:port")
	sni := fs.String("sni", "", "")
	label := fs.String("label", "", "")
	fs.Parse(args)
	conn, err := tls.DialWithDialer(&net.Dialer{Timeout: 5 * time.Second}, "tcp", *addr,
		&tls.Config{ServerName: *sni, InsecureSkipVerify: true, NextProtos: []string{"h2"}})
	if err != nil {
		log.Fatal(err)
	}
	defer conn.Close()
	conn.SetDeadline(time.Now().Add(5 * time.Second))
	io.WriteString(conn, http2.ClientPreface)
	fr := http2.NewFramer(conn, conn)
	fr.WriteSettings()
	r := map[string]any{"label": *label, "alpn": conn.ConnectionState().NegotiatedProtocol}
	for {
		f, err := fr.ReadFrame()
		if err != nil {
			r["err"] = err.Error()
			break
		}
		if sf, ok := f.(*http2.SettingsFrame); ok && !sf.IsAck() {
			sf.ForeachSetting(func(s http2.Setting) error { r[s.ID.String()] = s.Val; return nil })
			break
		}
	}
	b, _ := json.Marshal(r)
	fmt.Println(string(b))
}

func settings3(args []string) {
	fs := flag.NewFlagSet("settings3", flag.ExitOnError)
	addr := fs.String("addr", "", "host:port")
	sni := fs.String("sni", "", "")
	label := fs.String("label", "", "")
	fs.Parse(args)
	r := map[string]any{"label": *label}
	defer func() { b, _ := json.Marshal(r); fmt.Println(string(b)) }()
	ctx, cancel := context.WithTimeout(context.Background(), 5*time.Second)
	defer cancel()
	tc := &tls.Config{ServerName: *sni, InsecureSkipVerify: true, NextProtos: []string{http3.NextProtoH3}}
	qc, err := quic.DialAddr(ctx, *addr, tc, &quic.Config{})
	if err != nil {
		r["err"] = err.Error()
		return
	}
	defer qc.CloseWithError(0, "")
	tr := &http3.Transport{}
	cc := tr.NewClientConn(qc)
	select {
	case <-cc.ReceivedSettings():
		s := cc.Settings()
		r["extended_connect"], r["datagrams"] = s.EnableExtendedConnect, s.EnableDatagrams
		names := map[uint64]string{0x1: "QPACK_MAX_TABLE_CAPACITY", 0x6: "MAX_FIELD_SECTION_SIZE", 0x7: "QPACK_BLOCKED_STREAMS"}
		for k, v := range s.Other {
			name := names[k]
			if name == "" {
				name = fmt.Sprintf("0x%x", k)
			}
			r[name] = v
		}
	case <-ctx.Done():
		r["err"] = "no SETTINGS within 5 s"
	}
}

// ---------- gRPC ----------

type rawCodec struct{}

func (rawCodec) Marshal(v any) ([]byte, error)      { return *(v.(*[]byte)), nil }
func (rawCodec) Unmarshal(data []byte, v any) error { *(v.(*[]byte)) = append([]byte(nil), data...); return nil }
func (rawCodec) Name() string                       { return "proto" }

func grpcsrv(args []string) {
	fs := flag.NewFlagSet("grpcsrv", flag.ExitOnError)
	addr := fs.String("addr", ":443", "")
	cert := fs.String("cert", "/certs/srv.crt", "")
	key := fs.String("key", "/certs/srv.key", "")
	fs.Parse(args)
	c, err := tls.LoadX509KeyPair(*cert, *key)
	if err != nil {
		log.Fatal(err)
	}
	s := grpc.NewServer(grpc.Creds(credentials.NewServerTLSFromCert(&c)), grpc.ForceServerCodec(rawCodec{}),
		grpc.UnknownServiceHandler(func(_ any, st grpc.ServerStream) error {
			var in []byte
			if err := st.RecvMsg(&in); err != nil {
				return err
			}
			out := []byte("ok")
			return st.SendMsg(&out)
		}))
	ln, err := net.Listen("tcp", *addr)
	if err != nil {
		log.Fatal(err)
	}
	log.Printf("grpc-go server on %s", *addr)
	log.Fatal(s.Serve(ln))
}

func grpccli(args []string) {
	fs := flag.NewFlagSet("grpccli", flag.ExitOnError)
	addr := fs.String("addr", "h2.lab8.test:443", "")
	n := fs.Int("n", 100, "")
	tokFile := fs.String("token", "none", "")
	extra := fs.Int("extra", 0, "")
	ca := fs.String("ca", "/certs/ca.crt", "")
	sni := fs.String("sni", "h2.lab8.test", "")
	label := fs.String("label", "", "")
	server := fs.String("server", "", "label of the server for the output")
	fs.Parse(args)
	tok := readToken(*tokFile)
	conn, err := grpc.NewClient(*addr, grpc.WithTransportCredentials(credentials.NewTLS(&tls.Config{RootCAs: pool(*ca), ServerName: *sni})),
		grpc.WithDefaultCallOptions(grpc.ForceCodec(rawCodec{})))
	if err != nil {
		log.Fatal(err)
	}
	defer conn.Close()
	res := map[string]any{"client": "grpc-go", "server": *server, "token": *label, "extra_token_headers": *extra, "n": *n}
	okN, first := 0, ""
	t0 := time.Now()
	for i := 0; i < *n; i++ {
		ctx := context.Background()
		if tok != "" {
			kv := []string{"authorization", "Bearer " + tok}
			for j := 2; j <= *extra+1; j++ {
				kv = append(kv, fmt.Sprintf("x-token-%d", j), tok)
			}
			ctx = metadata.AppendToOutgoingContext(ctx, kv...)
		}
		ctx, cancel := context.WithTimeout(ctx, 10*time.Second)
		in, out := []byte("hello"), []byte(nil)
		err := conn.Invoke(ctx, "/lab8.Echo/Call", &in, &out)
		cancel()
		if err == nil {
			okN++
		} else if first == "" {
			first = err.Error()
		}
	}
	res["ok"], res["first_err"], res["ms"] = okN, first, float64(time.Since(t0).Microseconds())/1000
	b, _ := json.Marshal(res)
	fmt.Println(string(b))
}

// ---------- shaper ----------

func shaper(args []string) {
	fs := flag.NewFlagSet("shaper", flag.ExitOnError)
	qnum := fs.Uint("queue", 8, "NFQUEUE number")
	rate := fs.Float64("rate", 750, "uplink, kbit/s (0 = no limit)")
	delay := fs.Duration("delay", 150*time.Millisecond, "added to every outgoing packet (the whole round trip, on the way out)")
	fs.Parse(args)
	log.SetFlags(log.Lmicroseconds)
	nf, err := nfqueue.Open(&nfqueue.Config{NfQueue: uint16(*qnum), MaxPacketLen: 0xFFFF, MaxQueueLen: 8192,
		Copymode: nfqueue.NfQnlCopyPacket, WriteTimeout: 100 * time.Millisecond})
	if err != nil {
		log.Fatal("nfqueue open: ", err)
	}
	defer nf.Close()
	type item struct {
		id uint32
		at time.Time
	}
	ch := make(chan item, 65536)
	go func() {
		for it := range ch {
			if d := time.Until(it.at); d > 0 {
				time.Sleep(d)
			}
			if err := nf.SetVerdict(it.id, nfqueue.NfAccept); err != nil {
				log.Printf("verdict %d: %v", it.id, err)
			}
		}
	}()
	var mu sync.Mutex
	var next time.Time
	var pkts, bytes int64
	handle := func(a nfqueue.Attribute) int {
		id := *a.PacketID
		size := len(*a.Payload)
		mu.Lock()
		now := time.Now()
		if next.Before(now) {
			next = now
		}
		if *rate > 0 {
			next = next.Add(time.Duration(float64(size*8) / (*rate * 1000) * float64(time.Second)))
		}
		at := next.Add(*delay)
		pkts++
		bytes += int64(size)
		mu.Unlock()
		ch <- item{id, at}
		return 0
	}
	ctx, cancel := context.WithCancel(context.Background())
	defer cancel()
	if err := nf.RegisterWithErrorFunc(ctx, handle, func(e error) int { log.Printf("nfqueue: %v", e); return 0 }); err != nil {
		log.Fatal(err)
	}
	log.Printf("shaper on queue %d: %.0f kbit/s, %v added per packet", *qnum, *rate, *delay)
	go func() {
		for range time.Tick(10 * time.Second) {
			mu.Lock()
			log.Printf("%d packets, %d bytes so far", pkts, bytes)
			mu.Unlock()
		}
	}()
	select {}
}

var _ = binary.BigEndian
