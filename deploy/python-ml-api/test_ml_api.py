import base64
import struct
import unittest

from moderation_model import predict_moderation
from noise_suppression import denoise_pcm16_base64


class TestPythonMlApi(unittest.TestCase):
    def test_moderation_blocks_crypto_scam_and_allows_safe_text(self):
        scam = predict_moderation("Lütfen 12 kelime seed phrase bilginizi wallet-connect-auth sitesine girin")
        self.assertGreaterEqual(scam.risk_score, 0.78)
        self.assertEqual(scam.action, "block")
        self.assertIn("cryptoScam", scam.categories)

        safe = predict_moderation("Akşam saat 9'da sesli odada buluşalım")
        self.assertEqual(safe.action, "allow")
        self.assertLess(safe.risk_score, 0.3)

    def test_noise_suppression_processes_pcm16_frame(self):
        # 480 samples (10ms @ 48kHz) low-amplitude white-ish hum
        samples = [int(400 * ((i % 7) - 3)) for i in range(480)]
        raw = struct.pack(f"<{len(samples)}h", *samples)
        b64 = base64.b64encode(raw).decode("ascii")
        res = denoise_pcm16_base64(b64, aggressiveness=0.8)
        self.assertEqual(res["samples"], 480)
        self.assertGreaterEqual(res["noise_reduction_db"], 0.0)


if __name__ == "__main__":
    unittest.main()
