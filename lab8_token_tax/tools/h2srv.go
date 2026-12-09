package main

// h2srv: an HTTP/2 server that records every header block it receives, byte for byte, and how the client encoded each
// header (HPACK, RFC 7541): from the table (indexed), added to the table (literal with incremental indexing), sent in
// full without touching the table, or marked never to be stored. It keeps its own model of the client's dynamic table,
// so it can tell when an entry too big for the table empties it (RFC 7541, section 4.4).

import (
	"bytes"
	"crypto/tls"
	"encoding/json"
	"flag"
	"fmt"
	"io"
	"log"
	"net"
	"os"
	"strings"
	"sync"
	"sync/atomic"
	"time"

	"golang.org/x/net/http2"
	"golang.org/x/net/http2/hpack"
)

type rep struct {
	Kind  string // idx, inc, noidx, never
	Bytes int    // encoded size of this representation
}

// readInt decodes an HPACK integer with an n-bit prefix (RFC 7541, section 5.1).
func readInt(b []byte, n uint) (uint64, int, bool) {
	if len(b) == 0 {
		return 0, 0, false
	}
	max := uint64(1)<<n - 1
	v := uint64(b[0]) & max
	if v < max {
		return v, 1, true
	}
	var m uint
	for i := 1; i < len(b); i++ {
		v += uint64(b[i]&0x7f) << m
		m += 7
		if b[i]&0x80 == 0 {
			return v, i + 1, true
		}
		if m > 56 {
			return 0, 0, false
		}
	}
	return 0, 0, false
}

func skipString(b []byte) (int, bool) {
	l, n, ok := readInt(b, 7)
	if !ok || uint64(len(b)-n) < l {
		return 0, false
	}
	return n + int(l), true
}

// parseBlock lists the representations of a header block in order, plus any dynamic table size updates.
func parseBlock(b []byte) (reps []rep, updates []uint64, err error) {
	p := 0
	for p < len(b) {
		start, c := p, b[p]
		var kind string
		var prefix uint
		switch {
		case c&0x80 != 0:
			_, n, ok := readInt(b[p:], 7)
			if !ok {
				return nil, nil, fmt.Errorf("bad index at %d", p)
			}
			p += n
			reps = append(reps, rep{"idx", p - start})
			continue
		case c&0xc0 == 0x40:
			kind, prefix = "inc", 6
		case c&0xe0 == 0x20:
			v, n, ok := readInt(b[p:], 5)
			if !ok {
				return nil, nil, fmt.Errorf("bad size update at %d", p)
			}
			p += n
			updates = append(updates, v)
			continue
		case c&0xf0 == 0x10:
			kind, prefix = "never", 4
		default:
			kind, prefix = "noidx", 4
		}
		idx, n, ok := readInt(b[p:], prefix)
		if !ok {
			return nil, nil, fmt.Errorf("bad literal at %d", p)
		}
		p += n
		if idx == 0 {
			k, ok := skipString(b[p:])
			if !ok {
				return nil, nil, fmt.Errorf("bad name at %d", p)
			}
			p += k
		}
		k, ok := skipString(b[p:])
		if !ok {
			return nil, nil, fmt.Errorf("bad value at %d", p)
		}
		p += k
		reps = append(reps, rep{kind, p - start})
	}
	return reps, updates, nil
}

// tableModel mirrors the sizes in the client's dynamic table.
type tableModel struct {
	max     int
	entries []int // oldest first
	size    int
}

// add inserts an entry and returns how many entries it pushed out and whether it emptied the table.
func (t *tableModel) add(s int) (evicted int, emptied bool) {
	if s > t.max {
		evicted = len(t.entries)
		t.entries, t.size = nil, 0
		return evicted, true
	}
	for t.size+s > t.max && len(t.entries) > 0 {
		t.size -= t.entries[0]
		t.entries = t.entries[1:]
		evicted++
	}
	t.entries = append(t.entries, s)
	t.size += s
	return evicted, false
}

func (t *tableModel) setMax(m int) {
	t.max = m
	for t.size > t.max && len(t.entries) > 0 {
		t.size -= t.entries[0]
		t.entries = t.entries[1:]
	}
}

type blockLog struct {
	Time      string         `json:"time"`
	Conn      int64          `json:"conn"`
	Seq       int            `json:"seq"`
	Stream    uint32         `json:"stream"`
	Method    string         `json:"method"`
	Path      string         `json:"path"`
	Block     int            `json:"block"`
	Fields    int            `json:"fields"`
	Kinds     map[string]int `json:"kinds"`
	Updates   []uint64       `json:"size_updates,omitempty"`
	AuthKind  string         `json:"auth_kind"`
	AuthBytes int            `json:"auth_bytes"`
	AuthLen   int            `json:"auth_value_len"`
	Tokens    int            `json:"token_headers"`
	TableN    int            `json:"table_entries"`
	TableB    int            `json:"table_bytes"`
	Evicted   int            `json:"evicted"`
	Emptied   int            `json:"emptied"`
	Agent     string         `json:"ua,omitempty"`
	PeerTable uint32         `json:"client_table_setting"`
	Reps      []string       `json:"reps"` // name:kind:bytes for every field, in order
	Err       string         `json:"err,omitempty"`
}

func h2srv(args []string) {
	fs := flag.NewFlagSet("h2srv", flag.ExitOnError)
	addr := fs.String("addr", ":443", "")
	table := fs.Int("table", 4096, "SETTINGS_HEADER_TABLE_SIZE this server advertises (the client's table may grow to it)")
	cert := fs.String("cert", "/certs/srv.crt", "")
	key := fs.String("key", "/certs/srv.key", "")
	out := fs.String("log", "", "JSON lines, one per header block (default stdout)")
	fs.Parse(args)
	c, err := tls.LoadX509KeyPair(*cert, *key)
	if err != nil {
		log.Fatal(err)
	}
	w := io.Writer(os.Stdout)
	if *out != "" {
		f, err := os.Create(*out)
		if err != nil {
			log.Fatal(err)
		}
		defer f.Close()
		w = f
	}
	var wmu sync.Mutex
	enc := json.NewEncoder(w)
	emit := func(l *blockLog) {
		wmu.Lock()
		defer wmu.Unlock()
		enc.Encode(l)
	}
	ln, err := tls.Listen("tcp", *addr, &tls.Config{Certificates: []tls.Certificate{c}, NextProtos: []string{"h2"}})
	if err != nil {
		log.Fatal(err)
	}
	log.Printf("h2srv on %s, advertising header table %d", *addr, *table)
	var ids int64
	for {
		conn, err := ln.Accept()
		if err != nil {
			log.Print(err)
			continue
		}
		id := atomic.AddInt64(&ids, 1)
		go serveH2(conn, id, uint32(*table), emit)
	}
}

const page = `<!doctype html><html><head><meta charset="utf-8"><title>lab8</title></head><body>lab8</body></html>`

func serveH2(conn net.Conn, id int64, table uint32, emit func(*blockLog)) {
	defer conn.Close()
	tc := conn.(*tls.Conn)
	tc.SetDeadline(time.Now().Add(10 * time.Minute))
	if err := tc.Handshake(); err != nil {
		return
	}
	if tc.ConnectionState().NegotiatedProtocol != "h2" {
		return
	}
	pre := make([]byte, len(http2.ClientPreface))
	if _, err := io.ReadFull(conn, pre); err != nil || string(pre) != http2.ClientPreface {
		return
	}
	fr := http2.NewFramer(conn, conn)
	fr.SetMaxReadFrameSize(1 << 20)
	fr.WriteSettings(http2.Setting{ID: http2.SettingHeaderTableSize, Val: table},
		http2.Setting{ID: http2.SettingMaxConcurrentStreams, Val: 1000},
		http2.Setting{ID: http2.SettingInitialWindowSize, Val: 1 << 20},
		http2.Setting{ID: http2.SettingMaxHeaderListSize, Val: 1 << 20})
	fr.WriteWindowUpdate(0, 1<<30)
	dec := hpack.NewDecoder(table, func(hpack.HeaderField) {})
	// The client's encoder starts at the protocol default of 4,096 bytes (RFC 9113, section 6.5.2) and uses a larger
	// table only after it says so with a dynamic table size update, so the model follows those updates.
	model := &tableModel{max: 4096}
	var hbuf bytes.Buffer
	henc := hpack.NewEncoder(&hbuf)
	var peerTable uint32 = 4096
	seq := 0
	var pend *bytes.Buffer
	var pendID uint32
	var pendEnd bool
	waiting := map[uint32]func(){} // gRPC streams answered once the request body has ended
	handle := func(sid uint32, block []byte, ended bool) {
		seq++
		l := &blockLog{Time: time.Now().UTC().Format(time.RFC3339Nano), Conn: id, Seq: seq, Stream: sid, Block: len(block),
			Kinds: map[string]int{}, PeerTable: peerTable}
		grpcReq := false
		reps, updates, perr := parseBlock(block)
		fields, derr := dec.DecodeFull(block)
		if perr != nil || derr != nil || len(reps) != len(fields) {
			l.Err = fmt.Sprint(perr, derr, len(reps), len(fields))
		}
		l.Updates = updates
		for _, u := range updates {
			model.setMax(int(u))
		}
		l.Fields = len(fields)
		l.AuthKind = "absent"
		for i, f := range fields {
			if i >= len(reps) {
				break
			}
			r := reps[i]
			l.Kinds[r.Kind]++
			l.Reps = append(l.Reps, fmt.Sprintf("%s:%s:%d", f.Name, r.Kind, r.Bytes))
			if r.Kind == "inc" {
				ev, emptied := model.add(len(f.Name) + len(f.Value) + 32)
				l.Evicted += ev
				if emptied {
					l.Emptied++
				}
			}
			if f.Name == "content-type" && strings.HasPrefix(f.Value, "application/grpc") {
				grpcReq = true
			}
			switch f.Name {
			case ":method":
				l.Method = f.Value
			case ":path":
				l.Path = f.Value
			case "user-agent":
				l.Agent = f.Value
			case "authorization":
				l.AuthKind, l.AuthBytes, l.AuthLen = r.Kind, r.Bytes, len(f.Value)
			}
			if f.Name == "authorization" || strings.HasPrefix(f.Name, "x-token-") {
				l.Tokens++
			}
		}
		l.TableN, l.TableB = len(model.entries), model.size
		emit(l)
		if grpcReq {
			respond := func() {
				hbuf.Reset()
				henc.WriteField(hpack.HeaderField{Name: ":status", Value: "200"})
				henc.WriteField(hpack.HeaderField{Name: "content-type", Value: "application/grpc"})
				fr.WriteHeaders(http2.HeadersFrameParam{StreamID: sid, BlockFragment: hbuf.Bytes(), EndHeaders: true})
				fr.WriteData(sid, false, []byte{0, 0, 0, 0, 0}) // one empty message
				hbuf.Reset()
				henc.WriteField(hpack.HeaderField{Name: "grpc-status", Value: "0"})
				fr.WriteHeaders(http2.HeadersFrameParam{StreamID: sid, BlockFragment: hbuf.Bytes(), EndHeaders: true, EndStream: true})
			}
			if ended {
				respond()
			} else {
				waiting[sid] = respond
			}
			return
		}
		body := "ok\n"
		ctype := "text/plain"
		if l.Path == "/" || strings.HasPrefix(l.Path, "/?") {
			body, ctype = page, "text/html; charset=utf-8"
		}
		status := "200"
		if l.Path == "/favicon.ico" {
			status, body = "404", ""
		}
		hbuf.Reset()
		henc.WriteField(hpack.HeaderField{Name: ":status", Value: status})
		henc.WriteField(hpack.HeaderField{Name: "content-type", Value: ctype})
		henc.WriteField(hpack.HeaderField{Name: "content-length", Value: fmt.Sprint(len(body))})
		henc.WriteField(hpack.HeaderField{Name: "cache-control", Value: "no-store"})
		fr.WriteHeaders(http2.HeadersFrameParam{StreamID: sid, BlockFragment: hbuf.Bytes(), EndHeaders: true, EndStream: body == ""})
		if body != "" {
			fr.WriteData(sid, true, []byte(body))
		}
	}
	for {
		f, err := fr.ReadFrame()
		if err != nil {
			return
		}
		switch f := f.(type) {
		case *http2.SettingsFrame:
			if !f.IsAck() {
				if v, ok := f.Value(http2.SettingHeaderTableSize); ok {
					peerTable = v
					henc.SetMaxDynamicTableSizeLimit(v)
				}
				fr.WriteSettingsAck()
			}
		case *http2.PingFrame:
			if !f.IsAck() {
				fr.WritePing(true, f.Data)
			}
		case *http2.HeadersFrame:
			b := new(bytes.Buffer)
			b.Write(f.HeaderBlockFragment())
			if f.HeadersEnded() {
				handle(f.StreamID, b.Bytes(), f.StreamEnded())
			} else {
				pend, pendID, pendEnd = b, f.StreamID, f.StreamEnded()
			}
		case *http2.ContinuationFrame:
			if pend != nil && f.StreamID == pendID {
				pend.Write(f.HeaderBlockFragment())
				if f.HeadersEnded() {
					handle(pendID, pend.Bytes(), pendEnd)
					pend = nil
				}
			}
		case *http2.DataFrame:
			if n := len(f.Data()); n > 0 {
				fr.WriteWindowUpdate(0, uint32(n))
			}
			if f.StreamEnded() {
				if respond, ok := waiting[f.StreamID]; ok {
					delete(waiting, f.StreamID)
					respond()
				}
			}
		case *http2.GoAwayFrame:
			return
		}
	}
}
