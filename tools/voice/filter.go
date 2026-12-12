package main

/*
#cgo pkg-config: speexdsp
#include <speex/speex_preprocess.h>
static SpeexPreprocessState* create_filter(int samples, int rate) {
    SpeexPreprocessState* state = speex_preprocess_state_init(samples, rate);
    if (state) {
        int enabled = 1, attenuation = -22;
        speex_preprocess_ctl(state, SPEEX_PREPROCESS_SET_DENOISE, &enabled);
        speex_preprocess_ctl(state, SPEEX_PREPROCESS_SET_NOISE_SUPPRESS, &attenuation);
    }
    return state;
}
*/
import "C"

import (
	"math"
	"unsafe"
)

// Capture is mono. Process a 20 ms frame before duplicating for stereo hosts.
type filter struct {
	state *C.SpeexPreprocessState
	pcm   []int16
}

func newFilter(rate int) *filter {
	n := rate / 50
	return &filter{C.create_filter(C.int(n), C.int(rate)), make([]int16, n)}
}
func (f *filter) close() {
	if f.state != nil {
		C.speex_preprocess_state_destroy(f.state)
	}
}
func (f *filter) process(frame []float32, level int, denoise, open bool) float64 {
	if !open {
		clear(frame)
		return 0
	}
	if denoise {
		for i, s := range frame {
			f.pcm[i] = int16(max(-1, min(1, s)) * 32767)
		}
		C.speex_preprocess_run(f.state, (*C.spx_int16_t)(unsafe.Pointer(&f.pcm[0])))
		for i, s := range f.pcm {
			frame[i] = float32(s) / 32768
		}
	}
	peak := float32(0)
	for i, s := range frame {
		frame[i] = max(-1, min(1, s*float32(level)/100))
		peak = max(peak, frame[i], -frame[i])
	}
	return math.Sqrt(float64(peak))
}
