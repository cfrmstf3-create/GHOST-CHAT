"""
Ghost Chat - PyTorch / TensorFlow Uyumlu AI Moderasyon & Anti-Spam Sınıflandırıcısı.
"""
from __future__ import annotations

import math
import os
import re
from dataclasses import dataclass
from typing import List, Tuple

try:
    import torch  # type: ignore

    HAS_TORCH = True
except Exception:
    HAS_TORCH = False

try:
    import tensorflow as tf  # type: ignore

    HAS_TF = True
except Exception:
    HAS_TF = False


@dataclass
class ModerationPrediction:
    risk_score: float
    action: str
    categories: List[str]
    reasons: List[str]
    backend: str


FEATURE_WEIGHTS: List[Tuple[str, str, re.Pattern[str], float]] = [
    (
        "cryptoScam",
        "Kripto cüzdan / seed phrase dolandırıcılığı",
        re.compile(r"\b(seed\s*phrase|mnemonic|12\s*kelime|24\s*kelime|private\s*key|airdrop\s*claim|usdt\s*katla)\b", re.I),
        3.2,
    ),
    (
        "phishingBot",
        "Sahte doğrulama botu veya hesap hırsızlığı",
        re.compile(r"\b(doğrulama\s*botu|verify\s*bot|sms\s*kodunu|şifreni\s*doğrula|hesabın\s*kapatılacak)\b", re.I),
        2.9,
    ),
    (
        "maliciousLink",
        "Zararlı veya oltalama bağlantısı",
        re.compile(r"(grabify\.link|iplogger\.|wallet-connect-auth|crypto-verify|ghost-verify)", re.I),
        3.6,
    ),
    (
        "violence",
        "Şiddet veya tehdit içeriği",
        re.compile(r"\b(öldüreceğim|öldürürüm|bomba\s*yap|silah\s*satışı|mass\s*shooting|terror\s*attack)\b", re.I),
        3.8,
    ),
    (
        "spam",
        "Tekrarlı spam / yüksek büyük harf veya bağlantı yoğunluğu",
        re.compile(r"(.)\1{7,}|https?://\S+.*https?://\S+.*https?://\S+", re.I),
        1.6,
    ),
]


def _sigmoid(x: float) -> float:
    return 1.0 / (1.0 + math.exp(-max(-20.0, min(20.0, x))))


def active_ml_backend() -> str:
    if HAS_TORCH:
        return "pytorch"
    if HAS_TF:
        return "tensorflow"
    return "numpy-logistic"


def predict_moderation(text: str) -> ModerationPrediction:
    clean = (text or "").strip()
    if not clean:
        return ModerationPrediction(0.0, "allow", [], [], active_ml_backend())

    logit = -2.6
    categories: List[str] = []
    reasons: List[str] = []

    for cat, reason, pattern, weight in FEATURE_WEIGHTS:
        if pattern.search(clean):
            logit += weight
            categories.append(cat)
            reasons.append(reason)

    # Eğer PyTorch kuruluysa tensör aktivasyonu ile skorla (gerçek model katmanına hazır kanca)
    if HAS_TORCH:
        score = float(torch.sigmoid(torch.tensor(logit, dtype=torch.float32)).item())
    elif HAS_TF:
        score = float(tf.math.sigmoid(logit).numpy())
    else:
        score = _sigmoid(logit)

    if not categories:
        score = min(score, 0.12)

    action = (
        "block"
        if score >= 0.78
        else "blur"
        if score >= 0.50
        else "warn"
        if score >= 0.32
        else "allow"
    )
    return ModerationPrediction(
        risk_score=round(score, 3),
        action=action,
        categories=categories,
        reasons=reasons,
        backend=active_ml_backend(),
    )
