// Added to EchoWarp's internal/app at build time as a new file. Keep the
// upstream authenticator, server controls, signalling and peer lifecycle.
package app

import (
	"context"
	"strconv"
	"time"

	"github.com/lHumaNl/echowarp/pkg/echowarp/audio"
	"github.com/pion/webrtc/v4"
)

type VoiceCapture func(context.Context, func([]byte) error) error

func (c *ClientApp) RunVoice(ctx context.Context, onHandshake func(), capture VoiceCapture) error {
	sig, sigCtx, stop, err := c.initializeSignaler(ctx, c.cfg.Address+":"+strconv.Itoa(c.cfg.Port))
	if err != nil {
		return err
	}
	defer stop()
	defer sig.Close()
	proto, result, err := c.authenticate(ctx, sig)
	if err != nil {
		return err
	}
	if result != nil {
		c.sessionID = result.SessionID
	}
	peer, closePeer, err := c.initializePeer(sig)
	if err != nil {
		return err
	}
	defer closePeer()
	send, err := peer.AddAudioTrack(c.cfg.SampleRate, c.cfg.Channels)
	if err != nil {
		return err
	}
	session, cancel := context.WithCancel(sigCtx)
	defer cancel()
	connected := make(chan struct{}, 1)
	peer.OnConnectionStateChange(func(s webrtc.PeerConnectionState) {
		switch s {
		case webrtc.PeerConnectionStateConnected:
			select {
			case connected <- struct{}{}:
			default:
			}
		case webrtc.PeerConnectionStateClosed, webrtc.PeerConnectionStateDisconnected, webrtc.PeerConnectionStateFailed:
			cancel()
		}
	})
	if err = proto.HandleHandshake(session, sig, peer); err != nil {
		return err
	}
	onHandshake()
	done := make(chan error, 1)
	go func() {
		select {
		case <-session.Done():
			return
		case <-connected:
		}
		done <- capture(session, func(packet []byte) error {
			if c.capturePaused.Load() || c.serverMutedIncoming.Load() {
				audio.PutOpusOutput(packet)
				return nil
			}
			err := safeSend(session, send, packet)
			if err != nil {
				audio.PutOpusOutput(packet)
			}
			return err
		})
	}()
	return c.runMessageLoop(session, sig, peer, done, time.Now())
}
