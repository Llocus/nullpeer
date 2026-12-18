#ifndef FLUTTER_WEBRTC_NOISE_REDUCER_HXX
#define FLUTTER_WEBRTC_NOISE_REDUCER_HXX

#include <atomic>
#include <vector>

#include "rtc_audio_processing.h"

struct DenoiseState;

namespace flutter_webrtc_plugin {

class FlutterNoiseReducer
    : public libwebrtc::RTCAudioProcessing::CustomProcessing {
 public:
  enum class Mode { kOff = 0, kRemoveNoise = 1, kVoiceOnly = 2, kStrong = 3 };

  FlutterNoiseReducer();
  ~FlutterNoiseReducer() override;

  void SetMode(Mode mode);
  Mode mode() const { return mode_.load(); }

  void Initialize(int sample_rate_hz, int num_channels) override;
  void Process(int num_bands, int num_frames, int buffer_size,
               float* buffer) override;
  void Reset(int new_rate) override;
  void Release() override;

 private:
  void ApplyVoiceGate(float* frame, float voice_probability, float floor);

  std::atomic<Mode> mode_{Mode::kOff};
  DenoiseState* state_ = nullptr;
  std::vector<float> frame_;
  float gate_gain_ = 1.0f;
  int gate_hold_ = 0;
};

}

#endif
