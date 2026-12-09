// Lab 12: a minimal WebRTC answerer on pion/webrtc (the Go stack under LiveKit and other media servers).
// POST an offer SDP to /offer (?role=server makes pion the DTLS server instead of the default client);
// it answers, echoes data channel messages and reads any incoming audio.
package main

import (
	"io"
	"log"
	"net/http"

	"github.com/pion/webrtc/v4"
)

func main() {
	http.HandleFunc("/offer", func(w http.ResponseWriter, r *http.Request) {
		body, _ := io.ReadAll(r.Body)
		se := webrtc.SettingEngine{}
		if r.URL.Query().Get("role") == "server" {
			_ = se.SetAnsweringDTLSRole(webrtc.DTLSRoleServer)
		}
		m := &webrtc.MediaEngine{}
		if err := m.RegisterDefaultCodecs(); err != nil {
			http.Error(w, err.Error(), 500)
			return
		}
		api := webrtc.NewAPI(webrtc.WithMediaEngine(m), webrtc.WithSettingEngine(se))
		pc, err := api.NewPeerConnection(webrtc.Configuration{})
		if err != nil {
			http.Error(w, err.Error(), 500)
			return
		}
		pc.OnDataChannel(func(d *webrtc.DataChannel) {
			d.OnMessage(func(msg webrtc.DataChannelMessage) { _ = d.Send(msg.Data) })
		})
		pc.OnTrack(func(t *webrtc.TrackRemote, _ *webrtc.RTPReceiver) {
			go func() {
				buf := make([]byte, 1500)
				for {
					if _, _, e := t.Read(buf); e != nil {
						return
					}
				}
			}()
		})
		if err := pc.SetRemoteDescription(webrtc.SessionDescription{Type: webrtc.SDPTypeOffer, SDP: string(body)}); err != nil {
			http.Error(w, err.Error(), 400)
			return
		}
		ans, err := pc.CreateAnswer(nil)
		if err != nil {
			http.Error(w, err.Error(), 500)
			return
		}
		done := webrtc.GatheringCompletePromise(pc)
		if err := pc.SetLocalDescription(ans); err != nil {
			http.Error(w, err.Error(), 500)
			return
		}
		<-done
		_, _ = w.Write([]byte(pc.LocalDescription().SDP))
	})
	log.Println("pion answerer on :8080")
	log.Fatal(http.ListenAndServe(":8080", nil))
}
