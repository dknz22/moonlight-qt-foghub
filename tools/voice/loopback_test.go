package main

import (
	"context"
	"encoding/json"
	"log/slog"
	"math"
	"net"
	"strconv"
	"sync/atomic"
	"testing"
	"time"

	"github.com/lHumaNl/echowarp/internal/app"
	"github.com/lHumaNl/echowarp/internal/config"
	"github.com/lHumaNl/echowarp/pkg/echowarp/audio"
	"github.com/lHumaNl/echowarp/pkg/echowarp/auth"
	"github.com/lHumaNl/echowarp/pkg/echowarp/transport"
	"github.com/pion/webrtc/v4"
)

// Use real EchoWarp auth, signalling, WebRTC and Opus without opening any
// input/output device, using an account or contacting a public STUN server.
func TestVoiceLoopback(t *testing.T) {
	ctx, cancel := context.WithTimeout(context.Background(), 15*time.Second)
	defer cancel()
	check := func(err error) {
		t.Helper()
		if err != nil {
			t.Fatal(err)
		}
	}
	server := transport.NewTCPSignaler(transport.RoleServer, "127.0.0.1:0")
	defer server.Close()
	ready := make(chan error, 1)
	go func() { ready <- server.Start(ctx) }()
	select {
	case <-server.ListenerReady():
	case err := <-ready:
		t.Fatalf("listener: %v", err)
	case <-ctx.Done():
		t.Fatal(ctx.Err())
	}

	host, port, err := net.SplitHostPort(server.ListenAddr())
	check(err)
	cfg := config.DefaultConfig()
	cfg.Mode = config.ModeClient
	cfg.StreamMode = config.AudioModeReverse
	cfg.SyncFromStreamMode()
	cfg.Address = host
	cfg.Port, err = strconv.Atoi(port)
	check(err)
	cfg.Channels, cfg.SampleRate = 1, 48000
	cfg.STUNServers = nil
	cfg.Password, cfg.Nickname = "loopback-only", "user"
	client := app.NewClientApp(cfg, slog.New(slog.DiscardHandler), nil)
	previous := settings.Load()
	defer settings.Store(previous)
	var muted atomic.Bool
	done := make(chan error, 1)
	go func() {
		done <- client.RunVoice(ctx, func() {}, func(ctx context.Context, send func([]byte) error) error {
			enc, err := audio.NewOpusEncoder(48000, 1, "voip")
			if err != nil {
				return err
			}
			// Substitute only the device callback. Use the same frame accumulator,
			// gain, push-to-talk gate and encoder as the deployed helper.
			pcm := make(chan []float32)
			go func() {
				tick := time.NewTicker(10 * time.Millisecond)
				defer tick.Stop()
				for {
					select {
					case <-ctx.Done():
						return
					case <-tick.C:
						samples := make([]float32, 480)
						for i := range samples {
							samples[i] = 0.4 * float32(math.Sin(2*math.Pi*500*float64(i)/48000))
						}
						settings.Store(&controls{Gain: 100, Open: !muted.Load(), updated: time.Now()})
						select {
						case pcm <- samples:
						case <-ctx.Done():
							return
						}
					}
				}
			}()
			return processPCM(ctx, "", 48000, 1, enc, send, pcm)
		})
	}()
	select {
	case err := <-ready:
		check(err)
	case err := <-done:
		t.Fatalf("connect: %v", err)
	case <-ctx.Done():
		t.Fatal(ctx.Err())
	}
	proto := transport.NewServerSignalingProtocol(auth.NewAuthHandler(false, cfg.Password))
	check(proto.HandleAuth(ctx, server, cfg.Password))
	meta, err := proto.ReceiveClientMeta(ctx, server)
	check(err)
	if meta.Nickname != cfg.Nickname {
		t.Fatal("wrong login")
	}
	check(proto.SendAuthResult(server, transport.AuthResultMessage{Success: true, SessionID: "local"}))

	receiver := transport.NewWebRTCPeer(transport.DirectionReceive)
	check(receiver.CreatePeerConnection(transport.ICEConfig{}))
	defer receiver.Close()
	check(receiver.AddAudioTransceiver())
	tracks := make(chan (<-chan []byte), 1)
	receiver.OnAudioTrack(func(track <-chan []byte) { tracks <- track })
	check(proto.HandleHandshake(ctx, server, receiver))
	dec, err := audio.NewOpusDecoder(48000, 1)
	check(err)
	var track <-chan []byte
	frames, quiet := 0, 0
	for quiet < 5 {
		select {
		case <-ctx.Done():
			t.Fatalf("received %d tone frames and %d consecutive muted frames", frames, quiet)
		case err := <-done:
			t.Fatalf("client disconnected: %v", err)
		case track = <-tracks:
		case msg, ok := <-server.Receive():
			if !ok {
				t.Fatal("signaler stopped")
			}
			if msg.Type == "candidate" {
				var candidate webrtc.ICECandidateInit
				check(json.Unmarshal(proto.DecryptPayload(msg.Payload), &candidate))
				check(receiver.AddICECandidate(candidate))
			}
		case pkt, ok := <-track:
			if !ok {
				t.Fatal("audio stopped")
			}
			samples, err := dec.Decode(pkt)
			check(err)
			var peak float64
			for _, x := range samples {
				peak = max(peak, math.Abs(float64(x)))
			}
			if peak > 0.05 {
				frames++
				if frames == 5 {
					muted.Store(true)
				}
			}
			if muted.Load() && peak < 0.005 {
				quiet++
			} else {
				quiet = 0
			}
		}
	}
	cancel()
	select {
	case <-done:
	case <-time.After(2 * time.Second):
		t.Fatal("client did not stop")
	}
}
