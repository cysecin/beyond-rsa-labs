// Lab 7 tools, one static binary:
//
//	upstream  the site behind every control: answers "<label> sni=<name> group=<key exchange>" over HTTPS
//	probe     a Go TLS client (post-quantum on or off) that fetches one URL, directly or through an HTTP CONNECT proxy
//	shaper    network conditions without netem: holds, drops or reorders the second TCP segment of each TLS
//	          ClientHello leaving this network namespace (iptables NFQUEUE), as a lossy or jittery network would
package main

import (
	"bufio"
	"context"
	"crypto/tls"
	"crypto/x509"
	"encoding/binary"
	"encoding/json"
	"flag"
	"fmt"
	"log"
	"net"
	"net/http"
	"net/url"
	"os"
	"strings"
	"sync"
	"time"

	nfqueue "github.com/florianl/go-nfqueue/v2"
)

func main() {
	if len(os.Args) < 2 {
		fmt.Fprintln(os.Stderr, "usage: lab7 upstream|probe|shaper [flags]")
		os.Exit(2)
	}
	switch os.Args[1] {
	case "upstream":
		upstream(os.Args[2:])
	case "probe":
		probe(os.Args[2:])
	case "shaper":
		shaper(os.Args[2:])
	default:
		fmt.Fprintln(os.Stderr, "unknown command", os.Args[1])
		os.Exit(2)
	}
}

// ---------- upstream ----------

func upstream(args []string) {
	fs := flag.NewFlagSet("upstream", flag.ExitOnError)
	ports := fs.String("ports", "443,8441,8442", "comma-separated TLS ports")
	cert := fs.String("cert", "/certs/upstream.crt", "")
	key := fs.String("key", "/certs/upstream.key", "")
	label := fs.String("label", "upstream", "word that starts every answer")
	fs.Parse(args)
	c, err := tls.LoadX509KeyPair(*cert, *key)
	if err != nil {
		log.Fatal(err)
	}
	h := http.HandlerFunc(func(w http.ResponseWriter, r *http.Request) {
		cs := r.TLS
		ans := fmt.Sprintf("%s sni=%s group=%s", *label, cs.ServerName, cs.CurveID)
		log.Printf("%s %s %s", r.RemoteAddr, r.Proto, ans)
		w.Header().Set("Content-Type", "text/plain")
		fmt.Fprintln(w, ans)
	})
	var wg sync.WaitGroup
	for _, p := range strings.Split(*ports, ",") {
		srv := &http.Server{Addr: ":" + p, Handler: h, TLSConfig: &tls.Config{Certificates: []tls.Certificate{c}}}
		wg.Add(1)
		go func() { defer wg.Done(); log.Println(srv.ListenAndServeTLS("", "")) }()
	}
	wg.Wait()
}

// ---------- probe ----------

type result struct {
	Client  string  `json:"client"`
	PQ      string  `json:"pq"`
	URL     string  `json:"url"`
	Proxy   string  `json:"proxy,omitempty"`
	OK      bool    `json:"ok"`
	Stage   string  `json:"stage,omitempty"`
	Err     string  `json:"err,omitempty"`
	TLS     string  `json:"tls,omitempty"`
	Group   string  `json:"group,omitempty"`
	Answer  string  `json:"answer,omitempty"`
	Local   string  `json:"local,omitempty"`
	MS      float64 `json:"ms"`
	Started string  `json:"started"`
}

func probe(args []string) {
	fs := flag.NewFlagSet("probe", flag.ExitOnError)
	rawURL := fs.String("url", "", "https://name:port/")
	connect := fs.String("connect", "", "host:port to dial instead of the URL's host (the control in front of the site)")
	proxy := fs.String("proxy", "", "http://host:port, sends CONNECT first")
	pq := fs.String("pq", "on", "on: Go's default groups (X25519MLKEM768 first); off: X25519, P-256, P-384")
	timeout := fs.Duration("timeout", 8*time.Second, "")
	caFile := fs.String("ca", "/certs/ca.crt", "")
	fs.Parse(args)
	u, err := url.Parse(*rawURL)
	if err != nil {
		log.Fatal(err)
	}
	res := result{Client: "go", PQ: *pq, URL: *rawURL, Proxy: *proxy, Started: time.Now().UTC().Format(time.RFC3339Nano)}
	t0 := time.Now()
	defer func() {
		res.MS = float64(time.Since(t0).Microseconds()) / 1000
		b, _ := json.Marshal(res)
		fmt.Println(string(b))
	}()
	fail := func(stage string, err error) { res.Stage, res.Err = stage, err.Error() }
	pool := x509.NewCertPool()
	pem, err := os.ReadFile(*caFile)
	if err != nil {
		fail("setup", err)
		return
	}
	pool.AppendCertsFromPEM(pem)
	host, port := u.Hostname(), u.Port()
	if port == "" {
		port = "443"
	}
	target := *connect
	if target == "" {
		target = net.JoinHostPort(host, port)
	}
	deadline := time.Now().Add(*timeout)
	d := net.Dialer{Deadline: deadline}
	var conn net.Conn
	if *proxy != "" {
		pu, _ := url.Parse(*proxy)
		conn, err = d.Dial("tcp", pu.Host)
		if err != nil {
			fail("dial", err)
			return
		}
		conn.SetDeadline(deadline)
		fmt.Fprintf(conn, "CONNECT %s:%s HTTP/1.1\r\nHost: %s:%s\r\n\r\n", host, port, host, port)
		br := bufio.NewReader(conn)
		resp, err := http.ReadResponse(br, &http.Request{Method: "CONNECT"})
		if err != nil {
			fail("connect", err)
			return
		}
		if resp.StatusCode != 200 {
			fail("connect", fmt.Errorf("proxy answered %s", resp.Status))
			return
		}
	} else {
		conn, err = d.Dial("tcp", target)
		if err != nil {
			fail("dial", err)
			return
		}
		conn.SetDeadline(deadline)
	}
	defer conn.Close()
	res.Local = conn.LocalAddr().String()
	cfg := &tls.Config{RootCAs: pool, ServerName: host, NextProtos: []string{"http/1.1"}}
	if *pq == "off" {
		cfg.CurvePreferences = []tls.CurveID{tls.X25519, tls.CurveP256, tls.CurveP384}
	}
	tc := tls.Client(conn, cfg)
	if err := tc.HandshakeContext(context.Background()); err != nil {
		fail("handshake", err)
		return
	}
	cs := tc.ConnectionState()
	res.TLS = tls.VersionName(cs.Version)
	res.Group = cs.CurveID.String()
	fmt.Fprintf(tc, "GET / HTTP/1.1\r\nHost: %s\r\nConnection: close\r\n\r\n", u.Host)
	resp, err := http.ReadResponse(bufio.NewReader(tc), nil)
	if err != nil {
		fail("read", err)
		return
	}
	buf := make([]byte, 512)
	n, _ := resp.Body.Read(buf)
	res.Answer = strings.TrimSpace(string(buf[:n]))
	res.OK = resp.StatusCode == 200
	if !res.OK {
		res.Stage, res.Err = "http", resp.Status
	}
}

// ---------- shaper ----------

type flowState struct {
	started   bool   // saw the first segment of the TLS ClientHello record
	secondSeq uint32 // sequence number of the segment that follows it
	done      bool   // condition applied (or nothing to do)
	firstID   uint32 // reorder: the held first segment
	holding   bool
}

func shaper(args []string) {
	fs := flag.NewFlagSet("shaper", flag.ExitOnError)
	qnum := fs.Uint("queue", 7, "NFQUEUE number")
	mode := fs.String("mode", "normal", "normal | delay | drop | reorder")
	delay := fs.Duration("delay", 200*time.Millisecond, "delay mode: how long the second segment waits")
	fs.Parse(args)
	log.SetFlags(log.Lmicroseconds)
	nf, err := nfqueue.Open(&nfqueue.Config{NfQueue: uint16(*qnum), MaxPacketLen: 0xFFFF, MaxQueueLen: 4096,
		Copymode: nfqueue.NfQnlCopyPacket, WriteTimeout: 100 * time.Millisecond})
	if err != nil {
		log.Fatal("nfqueue open: ", err)
	}
	defer nf.Close()
	var vmu sync.Mutex
	verdict := func(id uint32, v int) {
		vmu.Lock()
		defer vmu.Unlock()
		if err := nf.SetVerdict(id, v); err != nil {
			log.Printf("verdict %d: %v", id, err)
		}
	}
	var mu sync.Mutex
	flows := map[string]*flowState{}
	handle := func(a nfqueue.Attribute) int {
		id := *a.PacketID
		p := *a.Payload
		if len(p) < 40 || p[0]>>4 != 4 || p[9] != 6 {
			verdict(id, nfqueue.NfAccept)
			return 0
		}
		ihl := int(p[0]&0x0f) * 4
		tot := int(binary.BigEndian.Uint16(p[2:4]))
		if tot > len(p) || ihl+20 > tot {
			verdict(id, nfqueue.NfAccept)
			return 0
		}
		t := p[ihl:tot]
		sport, dport := binary.BigEndian.Uint16(t[0:2]), binary.BigEndian.Uint16(t[2:4])
		seq := binary.BigEndian.Uint32(t[4:8])
		doff := int(t[12]>>4) * 4
		flags := t[13]
		if doff > len(t) {
			verdict(id, nfqueue.NfAccept)
			return 0
		}
		payload := t[doff:]
		key := fmt.Sprintf("%s:%d>%s:%d", net.IP(p[12:16]), sport, net.IP(p[16:20]), dport)
		mu.Lock()
		defer mu.Unlock()
		if flags&0x02 != 0 && flags&0x10 == 0 { // SYN: a new connection
			flows[key] = &flowState{}
			verdict(id, nfqueue.NfAccept)
			return 0
		}
		f := flows[key]
		if f == nil || f.done || len(payload) == 0 {
			verdict(id, nfqueue.NfAccept)
			return 0
		}
		if !f.started {
			if len(payload) >= 9 && payload[0] == 0x16 && payload[1] == 0x03 && payload[5] == 0x01 {
				f.started = true
				f.secondSeq = seq + uint32(len(payload))
				rec := int(binary.BigEndian.Uint16(payload[3:5])) + 5
				if rec <= len(payload) {
					f.done = true
					log.Printf("%s hello %d B in one segment: nothing to shape", key, rec)
					verdict(id, nfqueue.NfAccept)
					return 0
				}
				log.Printf("%s hello %d B, first segment %d B", key, rec, len(payload))
				if *mode == "reorder" {
					f.firstID, f.holding = id, true
					first := id
					time.AfterFunc(500*time.Millisecond, func() { // never strand it if no second segment comes
						mu.Lock()
						defer mu.Unlock()
						if f.holding {
							f.holding, f.done = false, true
							verdict(first, nfqueue.NfAccept)
							log.Printf("%s reorder: no second segment, released the first", key)
						}
					})
					return 0
				}
			}
			verdict(id, nfqueue.NfAccept)
			return 0
		}
		if seq != f.secondSeq {
			verdict(id, nfqueue.NfAccept)
			return 0
		}
		f.done = true
		switch *mode {
		case "delay":
			log.Printf("%s second segment %d B held %v", key, len(payload), *delay)
			time.AfterFunc(*delay, func() { verdict(id, nfqueue.NfAccept) })
		case "drop":
			log.Printf("%s second segment %d B dropped once (the sender retransmits it)", key, len(payload))
			verdict(id, nfqueue.NfDrop)
		case "reorder":
			verdict(id, nfqueue.NfAccept)
			if f.holding {
				f.holding = false
				first := f.firstID
				time.AfterFunc(2*time.Millisecond, func() { verdict(first, nfqueue.NfAccept) })
				log.Printf("%s second segment %d B sent before the first", key, len(payload))
			}
		default:
			verdict(id, nfqueue.NfAccept)
			log.Printf("%s second segment %d B passed", key, len(payload))
		}
		return 0
	}
	ctx, cancel := context.WithCancel(context.Background())
	defer cancel()
	if err := nf.RegisterWithErrorFunc(ctx, handle, func(e error) int { log.Printf("nfqueue: %v", e); return 0 }); err != nil {
		log.Fatal(err)
	}
	log.Printf("shaper on queue %d, mode %s", *qnum, *mode)
	select {}
}
