#pragma once

#include <cstdint>
#include <string>
#include <vector>

namespace ghost::media {

struct OpusConfig {
  int sample_rate_hz = 48000;
  int min_ptime_ms = 10;
  int max_average_bitrate_bps = 64000;
  bool inband_fec = true;
  bool dtx = true;
  bool stereo = false;
};

/// WebRTC SDP içinde Opus düşük gecikme + FEC/DTX parametrelerini optimize eder.
std::string optimize_opus_sdp(const std::string& sdp, const OpusConfig& cfg = {});

/// WebRTC SDP video m-line üzerinde AV1 -> VP9 -> VP8 tercih sırasını öne alır.
std::string prioritize_video_codecs(
    const std::string& sdp,
    const std::vector<std::string>& preferred_order = {"AV1", "VP9", "VP8"});

/// Krisp / RNNoise ilhamlı düşük gecikmeli 48kHz PCM16 uyarlamalı gürültü kapısı + yüksek geçiren filtre.
void suppress_background_noise_pcm16(
    std::vector<int16_t>& frame,
    float noise_floor_threshold = 0.018f,
    float attenuation = 0.12f);

}  // namespace ghost::media
