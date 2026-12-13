// A writable video frame hook for the Agora engine.
//
// The Flutter plugin hands raw frames to Dart, but only as a read-only copy: its own docs say a
// processed frame cannot be sent back to the SDK. So the frame is reached here instead, where the
// engine object actually lives, through the SDK's C++ media engine. The hook registers itself on
// the engine the plugin already created, paints a solid band across the top of every captured
// frame, and returns it to the SDK to be encoded and published. The peer receiving the call is the
// proof: if the band shows up on their screen, the app can filter the video it sends.

#include <jni.h>
#include <android/log.h>

#include <algorithm>
#include <atomic>
#include <chrono>
#include <cstdio>
#include <cstring>
#include <cstdint>

#include "agora_rtc/IAgoraRtcEngine.h"
#include "agora_rtc/IAgoraMediaEngine.h"

#define TAG "FrameProbe"
#define LOGI(...) __android_log_print(ANDROID_LOG_INFO, TAG, __VA_ARGS__)
#define LOGE(...) __android_log_print(ANDROID_LOG_ERROR, TAG, __VA_ARGS__)

namespace {

using agora::media::base::VideoFrame;

std::atomic<bool> g_enabled{false};
std::atomic<long long> g_frames{0};
std::atomic<int> g_width{0};
std::atomic<int> g_height{0};
std::atomic<int> g_format{-1};
std::atomic<double> g_fps{0.0};
std::atomic<long long> g_windowStartMs{0};
std::atomic<long long> g_windowFrames{0};

long long nowMs() {
  using namespace std::chrono;
  return duration_cast<milliseconds>(steady_clock::now().time_since_epoch()).count();
}

// A solid red band across the top tenth of the frame. Red in I420 is Y=81, U=90, V=240; nothing
// the camera produces looks like it, so a band on the peer's screen cannot be mistaken for a
// coincidence of lighting.
void paintBand(VideoFrame& frame) {
  if (frame.type != agora::media::base::VIDEO_PIXEL_I420) return;
  if (frame.yBuffer == nullptr || frame.uBuffer == nullptr || frame.vBuffer == nullptr) return;
  if (frame.width <= 0 || frame.height <= 0) return;

  const int bandRows = std::min(std::max(8, frame.height / 10), frame.height);
  for (int row = 0; row < bandRows; ++row) {
    std::memset(frame.yBuffer + static_cast<size_t>(row) * frame.yStride, 81,
                static_cast<size_t>(frame.width));
  }
  const int chromaRows = std::min(std::max(4, bandRows / 2), frame.height / 2);
  const int chromaWidth = frame.width / 2;
  for (int row = 0; row < chromaRows; ++row) {
    std::memset(frame.uBuffer + static_cast<size_t>(row) * frame.uStride, 90,
                static_cast<size_t>(chromaWidth));
    std::memset(frame.vBuffer + static_cast<size_t>(row) * frame.vStride, 240,
                static_cast<size_t>(chromaWidth));
  }
}

class ProbeObserver : public agora::media::IVideoFrameObserver {
 public:
  bool onCaptureVideoFrame(agora::rtc::VIDEO_SOURCE_TYPE sourceType, VideoFrame& videoFrame) override {
    if (!g_enabled.load(std::memory_order_relaxed)) return true;
    g_width.store(videoFrame.width, std::memory_order_relaxed);
    g_height.store(videoFrame.height, std::memory_order_relaxed);
    g_format.store(static_cast<int>(videoFrame.type), std::memory_order_relaxed);
    paintBand(videoFrame);
    countFrame();
    return true;
  }

  bool onPreEncodeVideoFrame(agora::rtc::VIDEO_SOURCE_TYPE, VideoFrame&) override { return true; }
  bool onMediaPlayerVideoFrame(VideoFrame&, int) override { return true; }
  bool onRenderVideoFrame(const char*, agora::rtc::uid_t, VideoFrame&) override { return true; }
  bool onTranscodedVideoFrame(VideoFrame&) override { return true; }

  VIDEO_FRAME_PROCESS_MODE getVideoFrameProcessMode() override { return PROCESS_MODE_READ_WRITE; }
  agora::media::base::VIDEO_PIXEL_FORMAT getVideoFormatPreference() override {
    return agora::media::base::VIDEO_PIXEL_I420;
  }
  // post-capturer is the frame before the SDK's own preprocessing: the place a filter belongs.
  uint32_t getObservedFramePosition() override { return agora::media::base::POSITION_POST_CAPTURER; }

 private:
  void countFrame() {
    g_frames.fetch_add(1, std::memory_order_relaxed);
    const long long inWindow = g_windowFrames.fetch_add(1, std::memory_order_relaxed) + 1;
    const long long now = nowMs();
    const long long start = g_windowStartMs.load(std::memory_order_relaxed);
    if (start == 0) {
      g_windowStartMs.store(now, std::memory_order_relaxed);
      return;
    }
    const long long span = now - start;
    if (span >= 1000) {
      g_fps.store(static_cast<double>(inWindow) * 1000.0 / static_cast<double>(span),
                  std::memory_order_relaxed);
      g_windowFrames.store(0, std::memory_order_relaxed);
      g_windowStartMs.store(now, std::memory_order_relaxed);
    }
  }
};

ProbeObserver g_observer;
agora::util::AutoPtr<agora::media::IMediaEngine> g_mediaEngine;

}  // namespace

extern "C" JNIEXPORT jint JNICALL
Java_site_alsrori_app_FrameProbe_install(JNIEnv*, jobject, jlong handle, jboolean on) {
  if (handle == 0) {
    LOGE("no engine handle");
    return -1;
  }
  if (g_mediaEngine.get() == nullptr) {
    auto* engine = reinterpret_cast<agora::rtc::IRtcEngine*>(static_cast<intptr_t>(handle));
    if (!g_mediaEngine.queryInterface(engine, agora::rtc::AGORA_IID_MEDIA_ENGINE)) {
      LOGE("the engine did not hand out a media engine");
      return -2;
    }
    const int registered = g_mediaEngine->registerVideoFrameObserver(&g_observer);
    if (registered != 0) {
      LOGE("registering the frame observer failed: %d", registered);
      g_mediaEngine.reset();
      return -3;
    }
    LOGI("frame observer registered");
  }
  g_enabled.store(on == JNI_TRUE);
  if (on != JNI_TRUE) {
    g_frames.store(0);
    g_windowFrames.store(0);
    g_windowStartMs.store(0);
    g_fps.store(0.0);
  }
  return 0;
}

extern "C" JNIEXPORT jstring JNICALL
Java_site_alsrori_app_FrameProbe_stats(JNIEnv* env, jobject) {
  char buffer[192];
  std::snprintf(buffer, sizeof(buffer), "%s frames=%lld fps=%.1f %dx%d format=%d",
                g_enabled.load() ? "on" : "off", g_frames.load(), g_fps.load(), g_width.load(),
                g_height.load(), g_format.load());
  return env->NewStringUTF(buffer);
}
