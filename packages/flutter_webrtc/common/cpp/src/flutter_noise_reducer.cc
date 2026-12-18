#include "flutter_noise_reducer.h"

#include <algorithm>
#include <cmath>

#include "rnnoise.h"

namespace flutter_webrtc_plugin {

namespace {

constexpr int kFrameSize = 480;
constexpr float kVoiceThreshold = 0.5f;
constexpr int kGateHoldFrames = 25;
constexpr float kGateOpenRate = 0.02f;
constexpr float kGateCloseRate = 0.0015f;
constexpr float kStrongFloor = 0.12f;

void Resample(const float* in, int in_size, float* out, int out_size) {
  if (in_size <= 1 || out_size <= 1) {
    std::fill(out, out + out_size, in_size > 0 ? in[0] : 0.0f);
    return;
  }
  const double step =
      static_cast<double>(in_size - 1) / static_cast<double>(out_size - 1);
  for (int i = 0; i < out_size; i++) {
    const double position = i * step;
    const int index = static_cast<int>(position);
    const int next = index + 1 < in_size ? index + 1 : in_size - 1;
    const float fraction = static_cast<float>(position - index);
    out[i] = in[index] * (1.0f - fraction) + in[next] * fraction;
  }
}

}

FlutterNoiseReducer::FlutterNoiseReducer()
    : state_(rnnoise_create(nullptr)), frame_(kFrameSize, 0.0f) {}

FlutterNoiseReducer::~FlutterNoiseReducer() {
  if (state_) {
    rnnoise_destroy(state_);
  }
}

void FlutterNoiseReducer::SetMode(Mode mode) {
  mode_.store(mode);
}

void FlutterNoiseReducer::Initialize(int sample_rate_hz, int num_channels) {}

void FlutterNoiseReducer::Reset(int new_rate) {}

void FlutterNoiseReducer::Release() {}

void FlutterNoiseReducer::Process(int num_bands, int num_frames,
                                  int buffer_size, float* buffer) {
  const Mode mode = mode_.load();
  if (mode == Mode::kOff || !state_ || !buffer || num_frames <= 0) {
    gate_gain_ = 1.0f;
    gate_hold_ = 0;
    return;
  }
  const bool native_rate = num_frames == kFrameSize;
  float* frame = native_rate ? buffer : frame_.data();
  if (!native_rate) {
    Resample(buffer, num_frames, frame, kFrameSize);
  }
  const float voice = rnnoise_process_frame(state_, frame, frame);
  if (mode == Mode::kVoiceOnly) {
    ApplyVoiceGate(frame, voice, 0.0f);
  } else if (mode == Mode::kStrong) {
    ApplyVoiceGate(frame, voice, kStrongFloor);
  } else {
    gate_gain_ = 1.0f;
    gate_hold_ = 0;
  }
  if (!native_rate) {
    Resample(frame, kFrameSize, buffer, num_frames);
  }
}

void FlutterNoiseReducer::ApplyVoiceGate(float* frame,
                                         float voice_probability,
                                         float floor) {
  if (voice_probability >= kVoiceThreshold) {
    gate_hold_ = kGateHoldFrames;
  } else if (gate_hold_ > 0) {
    gate_hold_--;
  }
  const float target = gate_hold_ > 0 ? 1.0f : floor;
  const float rate = target > gate_gain_ ? kGateOpenRate : kGateCloseRate;
  for (int i = 0; i < kFrameSize; i++) {
    gate_gain_ += (target - gate_gain_) * rate;
    frame[i] *= gate_gain_;
  }
}

}
