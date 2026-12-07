"""
Ghost Chat - Krisp / RNNoise İlhamlı Arka Plan Gürültü Engelleme DSP Modülü.

48 kHz mono PCM16 ses çerçevelerinde spektral gürültü tabanı kestirimi ve
yumuşak Wiener kazanç maskesi uygulayarak klavye/fan/ortam gürültüsünü bastırır.
"""
from __future__ import annotations

import base64
from typing import Dict

import numpy as np


def denoise_pcm16_base64(pcm16_b64: str, aggressiveness: float = 0.75) -> Dict[str, object]:
    raw = base64.b64decode(pcm16_b64)
    if len(raw) < 4 or len(raw) % 2 != 0:
        return {"pcm16_b64": pcm16_b64, "noise_reduction_db": 0.0, "samples": 0}

    samples = np.frombuffer(raw, dtype=np.int16).astype(np.float32) / 32768.0
    spectrum = np.fft.rfft(samples)
    magnitude = np.abs(spectrum)
    phase = np.angle(spectrum)

    # Uyarlamalı gürültü tabanı (düşük yüzdelik spektral kestirim)
    noise_floor = float(np.percentile(magnitude, 25)) * (1.0 + max(0.1, min(1.5, aggressiveness)))
    gain = np.clip((magnitude - noise_floor) / (magnitude + 1e-6), 0.08, 1.0)
    cleaned_spec = (magnitude * gain) * np.exp(1j * phase)
    cleaned = np.fft.irfft(cleaned_spec, n=len(samples))
    cleaned_i16 = np.clip(cleaned * 32768.0, -32768, 32767).astype(np.int16)

    in_rms = float(np.sqrt(np.mean(samples**2)) + 1e-7)
    out_rms = float(np.sqrt(np.mean(cleaned**2)) + 1e-7)
    reduction_db = round(max(0.0, 20.0 * np.log10(in_rms / out_rms)), 2)

    return {
        "pcm16_b64": base64.b64encode(cleaned_i16.tobytes()).decode("ascii"),
        "noise_reduction_db": reduction_db,
        "samples": int(len(samples)),
    }
