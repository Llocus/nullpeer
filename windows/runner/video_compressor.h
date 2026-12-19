#ifndef RUNNER_VIDEO_COMPRESSOR_H_
#define RUNNER_VIDEO_COMPRESSOR_H_

#include <atomic>
#include <cstdint>
#include <functional>
#include <string>
#include <vector>

namespace nullpeer {

struct VideoInfo {
  int64_t duration_ms = 0;
  int width = 0;
  int height = 0;
  std::vector<uint8_t> jpeg;
};

bool CompressVideo(const std::wstring& input, const std::wstring& output, int short_side, int bitrate,
                   const std::function<void(double)>& progress, const std::atomic<bool>& cancelled);

bool ProbeVideo(const std::wstring& path, int side, int limit, VideoInfo* info);

bool EncodeJpegRgba(const std::vector<uint8_t>& rgba, int width, int height, int quality, std::vector<uint8_t>* jpeg);

}

#endif
