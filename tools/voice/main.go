// FogHub's headless EchoWarp entry point. stdin is a private, parent-owned
// pipe. Only fixed state codes, device descriptors and a meter leave stdout.
package main

// #include <stdlib.h>
import "C"

import (
	"bufio"
	"context"
	"crypto/tls"
	"encoding/binary"
	"encoding/json"
	"errors"
	"fmt"
	"log/slog"
	"net"
	"os"
	"strings"
	"sync/atomic"
	"time"

	"github.com/gen2brain/malgo"
	"github.com/lHumaNl/echowarp/internal/app"
	"github.com/lHumaNl/echowarp/internal/config"
	"github.com/lHumaNl/echowarp/internal/probe"
	"github.com/lHumaNl/echowarp/internal/version"
	"github.com/lHumaNl/echowarp/pkg/echowarp/audio"
	"github.com/lHumaNl/echowarp/pkg/echowarp/auth"
	ew "github.com/lHumaNl/echowarp/pkg/echowarp/errors"
)

type endpoint struct {
	Host, User, Password string
	Port                 int
}
type controls struct {
	Device                string
	Gain                  int
	Denoise, Open, Paused bool
	updated               time.Time
}
type request struct {
	Mode     string
	Endpoint endpoint
	Controls controls
}

var settings atomic.Pointer[controls]
var deviceError = errors.New("device")

func report(state string) { fmt.Println(state) }

func main() {
	slog.SetDefault(slog.New(slog.DiscardHandler))
	auth.Version = version.Version
	in := bufio.NewScanner(os.Stdin)
	var req request
	if !in.Scan() || json.Unmarshal(in.Bytes(), &req) != nil {
		return
	}
	req.Controls.updated = time.Now()
	settings.Store(&req.Controls)
	go func() {
		for in.Scan() {
			var next controls
			if json.Unmarshal(in.Bytes(), &next) != nil {
				break
			}
			next.updated = time.Now()
			settings.Store(&next)
		}
		// Also covers the case where the parent crashed during a network call.
		os.Exit(0)
	}()
	if req.Mode == "stream" {
		report(stream(req.Endpoint))
		return
	}
	if req.Mode == "devices" {
		ctx, err := malgo.InitContext(nil, malgo.ContextConfig{}, nil)
		if err != nil {
			report("device")
			return
		}
		defer ctx.Free()
		defer ctx.Uninit()
		inputs, err := ctx.Devices(malgo.Capture)
		if err != nil {
			report("device")
			return
		}
		items := []map[string]any{}
		for _, d := range inputs {
			items = append(items, map[string]any{"name": d.Name(), "id": d.ID.String()})
		}
		json.NewEncoder(os.Stdout).Encode(items)
		return
	}
	if req.Mode == "test" {
		if capture(context.Background(), 48000, 1, 64000, nil) != nil {
			report("device")
		}
	}
}

func stream(e endpoint) string {
	if net.ParseIP(e.Host) == nil || e.Port < 1 || e.Port > 65535 || e.Password == "" || e.User == "" {
		return "invalid"
	}
	host := e.Host
	if strings.Contains(host, ":") {
		host = "[" + host + "]"
	}
	info, err := probe.ProbeServer(host, e.Port)
	if err != nil {
		return "network"
	}
	if info.ServerVersion != "" && info.ServerVersion != auth.Version {
		if info.ServerVersion == "0.9.1" {
			return "legacy"
		}
		return "version"
	}
	if info.Mode != "reverse" {
		return "mode"
	}
	cfg := config.DefaultConfig()
	cfg.Mode = config.ModeClient
	cfg.Address = host
	cfg.Port = e.Port
	cfg.Password = e.Password
	cfg.Nickname = e.User
	if probe.ApplyProbeToConfig(&cfg, info) != nil {
		return "invalid"
	}
	switch cfg.SampleRate {
	case 8000, 12000, 16000, 24000, 48000:
	default:
		return "mode"
	}
	if cfg.Channels < 1 || cfg.Channels > 2 || cfg.OpusBitrate < 6000 || cfg.OpusBitrate > 512000 {
		return "mode"
	}
	var secure *tls.Config
	if cfg.TLS {
		secure = &tls.Config{MinVersion: tls.VersionTLS12, ServerName: e.Host}
	}
	client := app.NewClientApp(cfg, slog.Default(), secure)
	failure := "network"
	err = client.RunVoice(context.Background(), func() {
		failure = "media"
		report("negotiating")
	}, func(ctx context.Context, send func([]byte) error) error {
		return capture(ctx, int(cfg.SampleRate), int(cfg.Channels), cfg.OpusBitrate, send)
	})
	if errors.Is(err, deviceError) {
		return "device"
	}
	if ew.IsErrorCode(err, ew.ErrAuthFailed) {
		return "auth"
	}
	if err == nil {
		return "stopped"
	}
	return failure
}

func capture(ctx context.Context, rate, channels, bitrate int, send func([]byte) error) error {
	var enc *audio.OpusEncoder
	if send != nil {
		var err error
		enc, err = audio.NewOpusEncoder(rate, channels, "voip")
		if err != nil || enc.SetBitrate(bitrate) != nil {
			return deviceError
		}
	}
	// Change inputs without reauthenticating with a one-time password.
	for ctx.Err() == nil {
		if settings.Load().Paused {
			// Keep the authenticated peer, but release the input device while muted.
			report("level 0")
			time.Sleep(100 * time.Millisecond)
			continue
		}
		err := listen(ctx, settings.Load().Device, rate, channels, enc, send)
		if err != nil {
			return err
		}
	}
	return ctx.Err()
}

// The tray refreshes the controls while streaming. Fail closed if it stops
// reporting key releases. The local meter has no network or key polling.
func (s *controls) transmitting(streaming bool) bool {
	return s.Open && !s.Paused && (!streaming || time.Since(s.updated) < 400*time.Millisecond)
}

func (s *controls) inputSamples(data []byte, streaming bool) []float32 {
	samples := make([]float32, len(data)/2)
	// Discard muted samples before queueing. A later key press must not
	// expose audio buffered while the push-to-talk key was released.
	if s.transmitting(streaming) {
		for i := range samples {
			samples[i] = float32(int16(binary.LittleEndian.Uint16(data[2*i:]))) / 32768
		}
	}
	return samples
}

func listen(ctx context.Context, id string, rate, channels int, enc *audio.OpusEncoder, send func([]byte) error) error {
	mc, err := malgo.InitContext(nil, malgo.ContextConfig{}, nil)
	if err != nil {
		return deviceError
	}
	defer mc.Free()
	defer mc.Uninit()
	inputs, err := mc.Devices(malgo.Capture)
	if err != nil || len(inputs) == 0 {
		return deviceError
	}
	cfg := malgo.DefaultDeviceConfig(malgo.Capture)
	cfg.Capture.Format = malgo.FormatS16
	cfg.Capture.Channels = 1
	cfg.SampleRate = uint32(rate)
	cfg.Wasapi.NoAutoStreamRouting = 1
	if id != "" {
		for _, d := range inputs {
			if d.ID.String() == id {
				cfg.Capture.DeviceID = d.ID.Pointer()
				break
			}
		}
		if cfg.Capture.DeviceID == nil {
			return deviceError
		}
		defer C.free(cfg.Capture.DeviceID)
	}
	pcm := make(chan []float32, 4)
	dev, err := malgo.InitDevice(mc.Context, cfg, malgo.DeviceCallbacks{Data: func(_, data []byte, n uint32) {
		if len(data) == 0 {
			return
		}
		samples := settings.Load().inputSamples(data, send != nil)
		select {
		case pcm <- samples:
		default:
		}
	}})
	if err != nil {
		return deviceError
	}
	defer dev.Uninit()
	if dev.Start() != nil {
		return deviceError
	}
	defer dev.Stop()
	return processPCM(ctx, id, rate, channels, enc, send, pcm)
}

func processPCM(ctx context.Context, id string, rate, channels int, enc *audio.OpusEncoder, send func([]byte) error, pcm <-chan []float32) error {
	dsp := newFilter(rate)
	if dsp.state == nil {
		return deviceError
	}
	defer dsp.close()
	acc := audio.NewFrameAccumulator(rate / 50)
	var stereo []float32
	if channels == 2 {
		stereo = make([]float32, rate/25)
	}
	var last time.Time
	var peak float64
	timeout := time.NewTimer(2 * time.Second)
	defer timeout.Stop()
	for {
		select {
		case <-ctx.Done():
			return ctx.Err()
		case <-timeout.C:
			return deviceError
		case samples, ok := <-pcm:
			if !ok {
				return deviceError
			}
			timeout.Reset(2 * time.Second)
			for _, frame := range acc.Write(samples) {
				s := settings.Load()
				if s.Device != id || s.Paused {
					return nil
				}
				open := s.transmitting(send != nil)
				level := dsp.process(frame, max(0, min(s.Gain, 150)), s.Denoise, open)
				if open {
					peak = max(peak, level)
				} else {
					peak = 0
				}
				if send != nil {
					if channels == 2 {
						for i, x := range frame {
							stereo[2*i] = x
							stereo[2*i+1] = x
						}
						frame = stereo
					}
					packet, err := enc.Encode(frame)
					if err != nil {
						return deviceError
					}
					if err = send(packet); err != nil {
						return err
					}
				}
				if time.Since(last) > 90*time.Millisecond {
					fmt.Printf("level %d\n", int(peak*100))
					peak = 0
					last = time.Now()
				}
			}
		}
	}
}
