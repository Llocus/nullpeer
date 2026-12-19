#include "video_compressor.h"

#include <windows.h>
#include <codecapi.h>
#include <mfapi.h>
#include <mferror.h>
#include <mfidl.h>
#include <mfreadwrite.h>
#include <propvarutil.h>
#include <wincodec.h>
#include <wrl/client.h>

#include <algorithm>
#include <cmath>
#include <cstring>

#pragma comment(lib, "mfplat.lib")
#pragma comment(lib, "mfreadwrite.lib")
#pragma comment(lib, "mfuuid.lib")
#pragma comment(lib, "windowscodecs.lib")
#pragma comment(lib, "ole32.lib")
#pragma comment(lib, "propsys.lib")
#pragma comment(lib, "oleaut32.lib")

using Microsoft::WRL::ComPtr;

namespace nullpeer {
namespace {

class MediaFoundation {
 public:
  MediaFoundation() {
    com_ = SUCCEEDED(CoInitializeEx(nullptr, COINIT_MULTITHREADED));
    started_ = SUCCEEDED(MFStartup(MF_VERSION, MFSTARTUP_LITE));
  }
  ~MediaFoundation() {
    if (started_) MFShutdown();
    if (com_) CoUninitialize();
  }
  bool ok() const { return started_; }

 private:
  bool com_ = false;
  bool started_ = false;
};

int Even(double value) { return std::max(2, static_cast<int>(std::lround(value)) & ~1); }

bool Turned(UINT32 rotation) { return rotation == 90 || rotation == 270; }

void Rotate(const BYTE* source, LONG source_pitch, int width, int height, BYTE* target, LONG target_pitch, int element,
            UINT32 rotation) {
  for (int y = 0; y < height; ++y) {
    const BYTE* row = source + static_cast<ptrdiff_t>(y) * source_pitch;
    for (int x = 0; x < width; ++x) {
      int tx = x;
      int ty = y;
      if (rotation == 90) {
        tx = height - 1 - y;
        ty = x;
      } else if (rotation == 180) {
        tx = width - 1 - x;
        ty = height - 1 - y;
      } else if (rotation == 270) {
        tx = y;
        ty = width - 1 - x;
      }
      std::memcpy(target + static_cast<ptrdiff_t>(ty) * target_pitch + static_cast<ptrdiff_t>(tx) * element,
                  row + static_cast<ptrdiff_t>(x) * element, element);
    }
  }
}

struct Streams {
  DWORD video = MAXDWORD;
  DWORD audio = MAXDWORD;
  UINT32 width = 0;
  UINT32 height = 0;
  UINT32 rotation = 0;
  UINT32 rate_numerator = 30;
  UINT32 rate_denominator = 1;
  UINT32 channels = 0;
  UINT32 sample_rate = 0;
  LONGLONG duration = 0;
};

ComPtr<IMFSourceReader> OpenReader(const std::wstring& path, Streams* streams) {
  ComPtr<IMFAttributes> attributes;
  if (FAILED(MFCreateAttributes(&attributes, 2))) return nullptr;
  attributes->SetUINT32(MF_SOURCE_READER_ENABLE_ADVANCED_VIDEO_PROCESSING, TRUE);
  attributes->SetUINT32(MF_READWRITE_ENABLE_HARDWARE_TRANSFORMS, TRUE);
  ComPtr<IMFSourceReader> reader;
  if (FAILED(MFCreateSourceReaderFromURL(path.c_str(), attributes.Get(), &reader))) return nullptr;
  reader->SetStreamSelection(static_cast<DWORD>(MF_SOURCE_READER_ALL_STREAMS), FALSE);
  for (DWORD index = 0;; ++index) {
    ComPtr<IMFMediaType> type;
    if (FAILED(reader->GetNativeMediaType(index, 0, &type))) break;
    GUID major{};
    type->GetGUID(MF_MT_MAJOR_TYPE, &major);
    if (major == MFMediaType_Video && streams->video == MAXDWORD) {
      streams->video = index;
      MFGetAttributeSize(type.Get(), MF_MT_FRAME_SIZE, &streams->width, &streams->height);
      MFGetAttributeRatio(type.Get(), MF_MT_FRAME_RATE, &streams->rate_numerator, &streams->rate_denominator);
      if (streams->rate_numerator == 0 || streams->rate_denominator == 0) {
        streams->rate_numerator = 30;
        streams->rate_denominator = 1;
      }
      streams->rotation = MFGetAttributeUINT32(type.Get(), MF_MT_VIDEO_ROTATION, 0);
    } else if (major == MFMediaType_Audio && streams->audio == MAXDWORD) {
      streams->audio = index;
      streams->channels = MFGetAttributeUINT32(type.Get(), MF_MT_AUDIO_NUM_CHANNELS, 2);
      streams->sample_rate = MFGetAttributeUINT32(type.Get(), MF_MT_AUDIO_SAMPLES_PER_SECOND, 48000);
    }
  }
  if (streams->video == MAXDWORD || streams->width == 0 || streams->height == 0) return nullptr;
  PROPVARIANT duration;
  PropVariantInit(&duration);
  if (SUCCEEDED(reader->GetPresentationAttribute(static_cast<DWORD>(MF_SOURCE_READER_MEDIASOURCE), MF_PD_DURATION, &duration))) {
    streams->duration = static_cast<LONGLONG>(duration.uhVal.QuadPart);
  }
  PropVariantClear(&duration);
  return reader;
}

ComPtr<IMFMediaType> VideoType(const GUID& subtype, UINT32 width, UINT32 height, const Streams& streams) {
  ComPtr<IMFMediaType> type;
  if (FAILED(MFCreateMediaType(&type))) return nullptr;
  type->SetGUID(MF_MT_MAJOR_TYPE, MFMediaType_Video);
  type->SetGUID(MF_MT_SUBTYPE, subtype);
  type->SetUINT32(MF_MT_INTERLACE_MODE, MFVideoInterlace_Progressive);
  MFSetAttributeSize(type.Get(), MF_MT_FRAME_SIZE, width, height);
  MFSetAttributeRatio(type.Get(), MF_MT_FRAME_RATE, streams.rate_numerator, streams.rate_denominator);
  MFSetAttributeRatio(type.Get(), MF_MT_PIXEL_ASPECT_RATIO, 1, 1);
  return type;
}

ComPtr<IMFMediaType> PcmType(UINT32 channels, UINT32 rate) {
  ComPtr<IMFMediaType> type;
  if (FAILED(MFCreateMediaType(&type))) return nullptr;
  type->SetGUID(MF_MT_MAJOR_TYPE, MFMediaType_Audio);
  type->SetGUID(MF_MT_SUBTYPE, MFAudioFormat_PCM);
  type->SetUINT32(MF_MT_AUDIO_BITS_PER_SAMPLE, 16);
  type->SetUINT32(MF_MT_AUDIO_NUM_CHANNELS, channels);
  type->SetUINT32(MF_MT_AUDIO_SAMPLES_PER_SECOND, rate);
  type->SetUINT32(MF_MT_AUDIO_BLOCK_ALIGNMENT, channels * 2);
  type->SetUINT32(MF_MT_AUDIO_AVG_BYTES_PER_SECOND, channels * 2 * rate);
  type->SetUINT32(MF_MT_ALL_SAMPLES_INDEPENDENT, TRUE);
  return type;
}

ComPtr<IMFSample> Upright(IMFSample* sample, UINT32 width, UINT32 height, UINT32 rotation) {
  ComPtr<IMFMediaBuffer> buffer;
  if (FAILED(sample->GetBufferByIndex(0, &buffer))) return nullptr;
  const UINT32 target_width = Turned(rotation) ? height : width;
  const UINT32 target_height = Turned(rotation) ? width : height;
  const DWORD size = target_width * target_height * 3 / 2;
  ComPtr<IMFMediaBuffer> output;
  if (FAILED(MFCreateMemoryBuffer(size, &output))) return nullptr;
  BYTE* target = nullptr;
  if (FAILED(output->Lock(&target, nullptr, nullptr))) return nullptr;
  bool copied = false;
  ComPtr<IMF2DBuffer> planes;
  BYTE* source = nullptr;
  LONG pitch = 0;
  if (SUCCEEDED(buffer.As(&planes)) && SUCCEEDED(planes->Lock2D(&source, &pitch)) && pitch > 0) {
    BYTE* chroma = target + target_width * target_height;
    Rotate(source, pitch, width, height, target, target_width, 1, rotation);
    Rotate(source + static_cast<ptrdiff_t>(pitch) * height, pitch, width / 2, height / 2, chroma, target_width, 2, rotation);
    planes->Unlock2D();
    copied = true;
  } else {
    DWORD length = 0;
    if (SUCCEEDED(buffer->Lock(&source, nullptr, &length))) {
      if (length >= width * height * 3 / 2) {
        Rotate(source, width, width, height, target, target_width, 1, rotation);
        Rotate(source + width * height, width, width / 2, height / 2, target + target_width * target_height, target_width, 2, rotation);
        copied = true;
      }
      buffer->Unlock();
    }
  }
  output->Unlock();
  if (!copied) return nullptr;
  output->SetCurrentLength(size);
  ComPtr<IMFSample> result;
  if (FAILED(MFCreateSample(&result))) return nullptr;
  result->AddBuffer(output.Get());
  LONGLONG value = 0;
  if (SUCCEEDED(sample->GetSampleTime(&value))) result->SetSampleTime(value);
  if (SUCCEEDED(sample->GetSampleDuration(&value))) result->SetSampleDuration(value);
  return result;
}

bool EncodeJpeg(const BYTE* pixels, UINT width, UINT height, float quality, std::vector<uint8_t>* jpeg) {
  ComPtr<IWICImagingFactory> factory;
  if (FAILED(CoCreateInstance(CLSID_WICImagingFactory, nullptr, CLSCTX_INPROC_SERVER, IID_PPV_ARGS(&factory)))) return false;
  ComPtr<IWICBitmap> bitmap;
  if (FAILED(factory->CreateBitmapFromMemory(width, height, GUID_WICPixelFormat32bppBGR, width * 4, width * height * 4,
                                             const_cast<BYTE*>(pixels), &bitmap))) {
    return false;
  }
  ComPtr<IStream> stream;
  if (FAILED(CreateStreamOnHGlobal(nullptr, TRUE, &stream))) return false;
  ComPtr<IWICBitmapEncoder> encoder;
  if (FAILED(factory->CreateEncoder(GUID_ContainerFormatJpeg, nullptr, &encoder))) return false;
  if (FAILED(encoder->Initialize(stream.Get(), WICBitmapEncoderNoCache))) return false;
  ComPtr<IWICBitmapFrameEncode> frame;
  ComPtr<IPropertyBag2> options;
  if (FAILED(encoder->CreateNewFrame(&frame, &options))) return false;
  PROPBAG2 option{};
  option.pstrName = const_cast<LPOLESTR>(L"ImageQuality");
  VARIANT value;
  VariantInit(&value);
  value.vt = VT_R4;
  value.fltVal = quality;
  options->Write(1, &option, &value);
  if (FAILED(frame->Initialize(options.Get()))) return false;
  frame->SetSize(width, height);
  WICPixelFormatGUID format = GUID_WICPixelFormat24bppBGR;
  frame->SetPixelFormat(&format);
  ComPtr<IWICFormatConverter> converter;
  if (FAILED(factory->CreateFormatConverter(&converter))) return false;
  if (FAILED(converter->Initialize(bitmap.Get(), format, WICBitmapDitherTypeNone, nullptr, 0, WICBitmapPaletteTypeCustom))) return false;
  if (FAILED(frame->WriteSource(converter.Get(), nullptr)) || FAILED(frame->Commit()) || FAILED(encoder->Commit())) return false;
  STATSTG stat{};
  if (FAILED(stream->Stat(&stat, STATFLAG_NONAME))) return false;
  LARGE_INTEGER start{};
  stream->Seek(start, STREAM_SEEK_SET, nullptr);
  jpeg->resize(static_cast<size_t>(stat.cbSize.QuadPart));
  ULONG read = 0;
  return SUCCEEDED(stream->Read(jpeg->data(), static_cast<ULONG>(jpeg->size()), &read)) && read == jpeg->size();
}

}

bool EncodeJpegRgba(const std::vector<uint8_t>& rgba, int width, int height, int quality, std::vector<uint8_t>* jpeg) {
  if (width <= 0 || height <= 0 || rgba.size() < static_cast<size_t>(width) * height * 4) return false;
  const bool com = SUCCEEDED(CoInitializeEx(nullptr, COINIT_MULTITHREADED));
  std::vector<BYTE> bgra(static_cast<size_t>(width) * height * 4);
  for (size_t index = 0; index < bgra.size(); index += 4) {
    bgra[index] = rgba[index + 2];
    bgra[index + 1] = rgba[index + 1];
    bgra[index + 2] = rgba[index];
    bgra[index + 3] = 255;
  }
  const bool done = EncodeJpeg(bgra.data(), width, height, std::clamp(quality, 1, 100) / 100.0f, jpeg);
  if (com) CoUninitialize();
  return done;
}

bool CompressVideo(const std::wstring& input, const std::wstring& output, int short_side, int bitrate,
                   const std::function<void(double)>& progress, const std::atomic<bool>& cancelled) {
  MediaFoundation media;
  if (!media.ok()) return false;
  Streams streams;
  ComPtr<IMFSourceReader> reader = OpenReader(input, &streams);
  if (!reader) return false;
  const UINT32 shown_width = Turned(streams.rotation) ? streams.height : streams.width;
  const UINT32 shown_height = Turned(streams.rotation) ? streams.width : streams.height;
  const double shortest = static_cast<double>(std::min(shown_width, shown_height));
  const double scale = shortest > short_side ? short_side / shortest : 1.0;
  const UINT32 target_width = Even(shown_width * scale);
  const UINT32 target_height = Even(shown_height * scale);

  reader->SetStreamSelection(streams.video, TRUE);
  ComPtr<IMFMediaType> raw = VideoType(MFVideoFormat_NV12, target_width, target_height, streams);
  if (raw) raw->SetUINT32(MF_MT_VIDEO_ROTATION, MFVideoRotationFormat_0);
  if (!raw || FAILED(reader->SetCurrentMediaType(streams.video, nullptr, raw.Get()))) return false;

  ComPtr<IMFAttributes> attributes;
  if (FAILED(MFCreateAttributes(&attributes, 2))) return false;
  attributes->SetUINT32(MF_READWRITE_ENABLE_HARDWARE_TRANSFORMS, TRUE);
  attributes->SetGUID(MF_TRANSCODE_CONTAINERTYPE, MFTranscodeContainerType_MPEG4);
  DeleteFileW(output.c_str());
  ComPtr<IMFSinkWriter> writer;
  if (FAILED(MFCreateSinkWriterFromURL(output.c_str(), nullptr, attributes.Get(), &writer))) return false;

  ComPtr<IMFMediaType> encoded = VideoType(MFVideoFormat_H264, target_width, target_height, streams);
  if (!encoded) return false;
  encoded->SetUINT32(MF_MT_AVG_BITRATE, static_cast<UINT32>(bitrate));
  encoded->SetUINT32(MF_MT_MPEG2_PROFILE, eAVEncH264VProfile_Main);
  DWORD video_out = 0;
  if (FAILED(writer->AddStream(encoded.Get(), &video_out))) return false;
  ComPtr<IMFMediaType> frames = VideoType(MFVideoFormat_NV12, target_width, target_height, streams);
  if (!frames || FAILED(writer->SetInputMediaType(video_out, frames.Get(), nullptr))) return false;

  DWORD audio_out = MAXDWORD;
  if (streams.audio != MAXDWORD) {
    const UINT32 channels = std::clamp<UINT32>(streams.channels, 1, 2);
    const UINT32 rate = streams.sample_rate == 44100 ? 44100 : 48000;
    reader->SetStreamSelection(streams.audio, TRUE);
    ComPtr<IMFMediaType> pcm = PcmType(channels, rate);
    ComPtr<IMFMediaType> aac;
    bool ready = pcm && SUCCEEDED(reader->SetCurrentMediaType(streams.audio, nullptr, pcm.Get())) && SUCCEEDED(MFCreateMediaType(&aac));
    if (ready) {
      aac->SetGUID(MF_MT_MAJOR_TYPE, MFMediaType_Audio);
      aac->SetGUID(MF_MT_SUBTYPE, MFAudioFormat_AAC);
      aac->SetUINT32(MF_MT_AUDIO_BITS_PER_SAMPLE, 16);
      aac->SetUINT32(MF_MT_AUDIO_NUM_CHANNELS, channels);
      aac->SetUINT32(MF_MT_AUDIO_SAMPLES_PER_SECOND, rate);
      aac->SetUINT32(MF_MT_AUDIO_AVG_BYTES_PER_SECOND, 12000);
      DWORD index = 0;
      ready = SUCCEEDED(writer->AddStream(aac.Get(), &index)) && SUCCEEDED(writer->SetInputMediaType(index, pcm.Get(), nullptr));
      if (ready) audio_out = index;
    }
    if (!ready) reader->SetStreamSelection(streams.audio, FALSE);
  }

  if (FAILED(writer->BeginWriting())) return false;
  bool video_done = false;
  bool audio_done = audio_out == MAXDWORD;
  bool wrote = false;
  while (!video_done || !audio_done) {
    if (cancelled.load()) return false;
    DWORD index = 0;
    DWORD flags = 0;
    LONGLONG timestamp = 0;
    ComPtr<IMFSample> sample;
    if (FAILED(reader->ReadSample(static_cast<DWORD>(MF_SOURCE_READER_ANY_STREAM), 0, &index, &flags, &timestamp, &sample))) return false;
    if (flags & MF_SOURCE_READERF_ERROR) return false;
    const bool video = index == streams.video;
    const DWORD out = video ? video_out : audio_out;
    if (flags & MF_SOURCE_READERF_ENDOFSTREAM) {
      if (video) video_done = true;
      else audio_done = true;
      continue;
    }
    if (flags & MF_SOURCE_READERF_STREAMTICK) writer->SendStreamTick(out, timestamp);
    if (!sample) continue;
    if (video) {
      ComPtr<IMFSample> upright = Upright(sample.Get(), target_width, target_height, 0);
      if (!upright || FAILED(writer->WriteSample(video_out, upright.Get()))) return false;
      wrote = true;
      if (streams.duration > 0) progress(std::clamp(static_cast<double>(timestamp) / streams.duration, 0.0, 1.0));
    } else if (FAILED(writer->WriteSample(audio_out, sample.Get()))) {
      return false;
    }
  }
  return wrote && SUCCEEDED(writer->Finalize());
}

bool ProbeVideo(const std::wstring& path, int side, int limit, VideoInfo* info) {
  MediaFoundation media;
  if (!media.ok()) return false;
  Streams streams;
  ComPtr<IMFSourceReader> reader = OpenReader(path, &streams);
  if (!reader) return false;
  info->duration_ms = streams.duration / 10000;
  info->width = static_cast<int>(Turned(streams.rotation) ? streams.height : streams.width);
  info->height = static_cast<int>(Turned(streams.rotation) ? streams.width : streams.height);
  const double scale = std::min(1.0, static_cast<double>(side) / std::max(info->width, info->height));
  const UINT32 thumb_width = Even(info->width * scale);
  const UINT32 thumb_height = Even(info->height * scale);
  const UINT32 read_width = thumb_width;
  const UINT32 read_height = thumb_height;
  reader->SetStreamSelection(streams.video, TRUE);
  ComPtr<IMFMediaType> rgb = VideoType(MFVideoFormat_RGB32, read_width, read_height, streams);
  if (rgb) rgb->SetUINT32(MF_MT_VIDEO_ROTATION, MFVideoRotationFormat_0);
  if (!rgb || FAILED(reader->SetCurrentMediaType(streams.video, nullptr, rgb.Get()))) return true;
  PROPVARIANT position;
  InitPropVariantFromInt64(std::min<LONGLONG>(streams.duration / 10, 10000000), &position);
  reader->SetCurrentPosition(GUID_NULL, position);
  PropVariantClear(&position);
  for (int attempt = 0; attempt < 30; ++attempt) {
    DWORD flags = 0;
    ComPtr<IMFSample> sample;
    if (FAILED(reader->ReadSample(streams.video, 0, nullptr, &flags, nullptr, &sample))) return true;
    if (flags & (MF_SOURCE_READERF_ENDOFSTREAM | MF_SOURCE_READERF_ERROR)) return true;
    if (!sample) continue;
    ComPtr<IMFMediaBuffer> buffer;
    if (FAILED(sample->ConvertToContiguousBuffer(&buffer))) return true;
    BYTE* source = nullptr;
    DWORD length = 0;
    if (FAILED(buffer->Lock(&source, nullptr, &length))) return true;
    std::vector<BYTE> pixels(static_cast<size_t>(thumb_width) * thumb_height * 4);
    if (length >= read_width * read_height * 4) {
      Rotate(source, read_width * 4, read_width, read_height, pixels.data(), thumb_width * 4, 4, 0);
    }
    buffer->Unlock();
    if (length < read_width * read_height * 4) return true;
    for (float quality : {0.75f, 0.6f, 0.45f, 0.3f}) {
      std::vector<uint8_t> jpeg;
      if (EncodeJpeg(pixels.data(), thumb_width, thumb_height, quality, &jpeg) && static_cast<int>(jpeg.size()) <= limit) {
        info->jpeg = std::move(jpeg);
        break;
      }
    }
    return true;
  }
  return true;
}

}
