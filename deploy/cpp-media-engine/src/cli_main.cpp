#include <iostream>
#include "ghost_media_engine.hpp"

int main() {
  const std::string sample_sdp =
      "v=0\r\n"
      "m=audio 9 UDP/TLS/RTP/SAVPF 111\r\n"
      "a=rtpmap:111 opus/48000/2\r\n"
      "m=video 9 UDP/TLS/RTP/SAVPF 96 98 100\r\n"
      "a=rtpmap:96 VP8/90000\r\n"
      "a=rtpmap:98 VP9/90000\r\n"
      "a=rtpmap:100 AV1/90000\r\n";

  const auto opus_tuned = ghost::media::optimize_opus_sdp(sample_sdp);
  const auto video_tuned = ghost::media::prioritize_video_codecs(opus_tuned);
  std::cout << video_tuned << "\n";
  return 0;
}
