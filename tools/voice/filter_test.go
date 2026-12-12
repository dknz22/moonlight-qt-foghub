package main

import (
	"math"
	"testing"
	"time"
)

func TestInputGate(t *testing.T) {
	data := []byte{0, 64, 0, 192} // two signed 16-bit samples at half volume
	s := controls{updated: time.Now()}
	muted := s.inputSamples(data, true)
	s.Open = true
	live := s.inputSamples(data, true)
	if muted[0] != 0 || muted[1] != 0 || live[0] != 0.5 || live[1] != -0.5 {
		t.Fatal("only samples captured while open may enter the frame")
	}
	s.Paused = true
	if s.inputSamples(data, true)[0] != 0 {
		t.Fatal("paused capture")
	}
	s.Paused = false
	s.updated = time.Now().Add(-time.Second)
	if s.inputSamples(data, true)[0] != 0 || s.inputSamples(data, false)[0] != 0.5 {
		t.Fatal("lost tray heartbeat must close the stream, but not the local meter")
	}
}

func TestControls(t *testing.T) {
	f := newFilter(48000)
	defer f.close()
	x := make([]float32, 960)
	for i := range x {
		x[i] = 0.5
	}
	f.process(x, 50, false, true)
	if x[7] != 0.25 {
		t.Fatal("gain")
	}
	f.process(x, 100, true, false)
	for _, s := range x {
		if s != 0 {
			t.Fatal("mute")
		}
	}
	for i := 0; i < 80; i++ {
		for j := range x {
			x[j] = float32(math.Sin(float64(j)*2)) * 0.01
		}
		f.process(x, 100, true, true)
	}
	if math.Abs(float64(x[1])) > 0.005 {
		t.Fatal("noise reduction")
	}
}
