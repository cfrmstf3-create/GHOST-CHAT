#include "ghost_media_engine.hpp"

#include <algorithm>
#include <cmath>
#include <sstream>

namespace ghost::media {

namespace {

std::vector<std::string> split_lines(const std::string& sdp) {
  std::vector<std::string> out;
  std::istringstream iss(sdp);
  std::string line;
  while (std::getline(iss, line)) {
    if (!line.empty() && line.back() == '\r') line.pop_back();
    out.push_back(line);
  }
  return out;
}

std::string join_lines(const std::vector<std::string>& lines) {
  std::ostringstream oss;
  for (size_t i = 0; i < lines.size(); ++i) {
    oss << lines[i];
    if (i + 1 < lines.size()) oss << "\r\n";
  }
  return oss.str();
}

}  // namespace

std::string optimize_opus_sdp(const std::string& sdp, const OpusConfig& cfg) {
  auto lines = split_lines(sdp);
  std::string opus_pt;
  for (const auto& line : lines) {
    if (line.rfind("a=rtpmap:", 0) == 0 && line.find("opus/48000") != std::string::npos) {
      auto colon = line.find(':');
      auto space = line.find(' ', colon);
      if (space != std::string::npos) {
        opus_pt = line.substr(colon + 1, space - colon - 1);
        break;
      }
    }
  }
  if (opus_pt.empty()) return sdp;

  const std::string fmtp_prefix = "a=fmtp:" + opus_pt + " ";
  const std::string extra =
      "minptime=" + std::to_string(cfg.min_ptime_ms) +
      ";useinbandfec=" + std::string(cfg.inband_fec ? "1" : "0") +
      ";usedtx=" + std::string(cfg.dtx ? "1" : "0") +
      ";stereo=" + std::string(cfg.stereo ? "1" : "0") +
      ";maxaveragebitrate=" + std::to_string(cfg.max_average_bitrate_bps);

  bool patched = false;
  for (auto& line : lines) {
    if (line.rfind(fmtp_prefix, 0) == 0) {
      if (line.find("usedtx=") == std::string::npos) {
        line += ";" + extra;
      }
      patched = true;
      break;
    }
  }
  if (!patched) {
    for (size_t i = 0; i < lines.size(); ++i) {
      if (lines[i].rfind("a=rtpmap:" + opus_pt + " ", 0) == 0) {
        lines.insert(lines.begin() + static_cast<long>(i + 1), fmtp_prefix + extra);
        break;
      }
    }
  }
  return join_lines(lines);
}

std::string prioritize_video_codecs(
    const std::string& sdp,
    const std::vector<std::string>& preferred_order) {
  auto lines = split_lines(sdp);
  int video_m_idx = -1;
  for (size_t i = 0; i < lines.size(); ++i) {
    if (lines[i].rfind("m=video ", 0) == 0) {
      video_m_idx = static_cast<int>(i);
      break;
    }
  }
  if (video_m_idx < 0) return sdp;

  std::vector<std::pair<std::string, std::string>> pt_codec;
  for (size_t i = static_cast<size_t>(video_m_idx) + 1; i < lines.size(); ++i) {
    if (lines[i].rfind("m=", 0) == 0) break;
    if (lines[i].rfind("a=rtpmap:", 0) == 0) {
      auto space = lines[i].find(' ');
      if (space != std::string::npos) {
        auto pt = lines[i].substr(9, space - 9);
        auto slash = lines[i].find('/', space);
        auto codec = lines[i].substr(space + 1, slash - space - 1);
        pt_codec.emplace_back(pt, codec);
      }
    }
  }

  std::istringstream iss(lines[video_m_idx]);
  std::vector<std::string> tokens;
  std::string tok;
  while (iss >> tok) tokens.push_back(tok);
  if (tokens.size() <= 4) return sdp;

  std::vector<std::string> header(tokens.begin(), tokens.begin() + 3);
  std::vector<std::string> pts(tokens.begin() + 3, tokens.end());
  std::vector<std::string> ordered;

  for (const auto& wanted : preferred_order) {
    for (const auto& [pt, codec] : pt_codec) {
      if (codec == wanted && std::find(pts.begin(), pts.end(), pt) != pts.end() &&
          std::find(ordered.begin(), ordered.end(), pt) == ordered.end()) {
        ordered.push_back(pt);
      }
    }
  }
  for (const auto& pt : pts) {
    if (std::find(ordered.begin(), ordered.end(), pt) == ordered.end()) {
      ordered.push_back(pt);
    }
  }

  std::ostringstream rebuilt;
  for (const auto& h : header) rebuilt << h << ' ';
  for (size_t i = 0; i < ordered.size(); ++i) {
    rebuilt << ordered[i];
    if (i + 1 < ordered.size()) rebuilt << ' ';
  }
  lines[video_m_idx] = rebuilt.str();
  return join_lines(lines);
}

void suppress_background_noise_pcm16(
    std::vector<int16_t>& frame,
    float noise_floor_threshold,
    float attenuation) {
  if (frame.empty()) return;

  // 1. Birinci derece yüksek geçiren filtre (~85 Hz uğultu/fan bastırma)
  float prev_in = 0.0f;
  float prev_out = 0.0f;
  constexpr float alpha = 0.965f;

  double sum_sq = 0.0;
  std::vector<float> filtered(frame.size(), 0.0f);
  for (size_t i = 0; i < frame.size(); ++i) {
    const float x = static_cast<float>(frame[i]) / 32768.0f;
    const float y = alpha * (prev_out + x - prev_in);
    prev_in = x;
    prev_out = y;
    filtered[i] = y;
    sum_sq += static_cast<double>(y) * static_cast<double>(y);
  }

  const float rms = static_cast<float>(std::sqrt(sum_sq / static_cast<double>(frame.size())));
  const float gain = rms < noise_floor_threshold ? attenuation : 1.0f;

  for (size_t i = 0; i < frame.size(); ++i) {
    const float sample = std::clamp(filtered[i] * gain * 32768.0f, -32768.0f, 32767.0f);
    frame[i] = static_cast<int16_t>(sample);
  }
}

}  // namespace ghost::media
