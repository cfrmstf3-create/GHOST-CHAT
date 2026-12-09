"""
Ghost Chat - Python FastAPI İş Mantığı, AI Moderasyon (PyTorch/TF) ve Ses Gürültü Engelleme Servisi.
"""
from __future__ import annotations

import os
from typing import Optional

from fastapi import FastAPI
from fastapi.responses import PlainTextResponse
from pydantic import BaseModel, Field

from moderation_model import active_ml_backend, predict_moderation
from noise_suppression import denoise_pcm16_base64
from vision_guard import analyze_image_base64, installed_models_status

app = FastAPI(title="Ghost Chat Python ML & Business Logic API", version="4.0.0")

METRICS = {
    "moderate_requests": 0,
    "denoise_requests": 0,
    "trust_score_requests": 0,
}


class ModerateRequest(BaseModel):
    text: str = Field(default="", max_length=4000)


class ModerateImageRequest(BaseModel):
    image_b64: str = Field(..., max_length=2_000_000)


class DenoiseRequest(BaseModel):
    pcm16_b64: str = Field(..., max_length=2_000_000)
    aggressiveness: float = Field(default=0.75, ge=0.1, le=1.5)


class TrustScoreRequest(BaseModel):
    account_age_days: int = Field(default=0, ge=0)
    verified_email: bool = False
    open_reports: int = Field(default=0, ge=0)
    messages_last_minute: int = Field(default=0, ge=0)


@app.get("/health")
def health():
    return {
        "status": "ok",
        "service": "ghost-python-ml-api",
        "ml_backend": active_ml_backend(),
        "audio_dsp": "krisp-rnnoise-spectral-gate",
        "vision_models": installed_models_status(),
    }


@app.get("/metrics", response_class=PlainTextResponse)
def metrics():
    return (
        "# HELP ghost_python_ml_moderate_requests_total Total moderation inferences.\n"
        "# TYPE ghost_python_ml_moderate_requests_total counter\n"
        f"ghost_python_ml_moderate_requests_total {METRICS['moderate_requests']}\n"
        "# HELP ghost_python_ml_denoise_requests_total Total audio denoise frames.\n"
        "# TYPE ghost_python_ml_denoise_requests_total counter\n"
        f"ghost_python_ml_denoise_requests_total {METRICS['denoise_requests']}\n"
        "# HELP ghost_python_trust_score_requests_total Total trust score calculations.\n"
        "# TYPE ghost_python_trust_score_requests_total counter\n"
        f"ghost_python_trust_score_requests_total {METRICS['trust_score_requests']}\n"
    )


@app.post("/v1/moderate")
def moderate(req: ModerateRequest):
    METRICS["moderate_requests"] += 1
    pred = predict_moderation(req.text)
    return {
        "risk_score": pred.risk_score,
        "action": pred.action,
        "categories": pred.categories,
        "reasons": pred.reasons,
        "backend": pred.backend,
    }


@app.post("/v1/moderate/image")
def moderate_image(req: ModerateImageRequest):
    METRICS["moderate_requests"] += 1
    return analyze_image_base64(req.image_b64)


@app.post("/v1/audio/denoise")
def audio_denoise(req: DenoiseRequest):
    METRICS["denoise_requests"] += 1
    return denoise_pcm16_base64(req.pcm16_b64, req.aggressiveness)


@app.post("/v1/business/trust-score")
def trust_score(req: TrustScoreRequest):
    METRICS["trust_score_requests"] += 1
    score = 50.0
    score += min(30.0, req.account_age_days * 0.5)
    if req.verified_email:
        score += 15.0
    score -= req.open_reports * 18.0
    if req.messages_last_minute > 25:
        score -= (req.messages_last_minute - 25) * 1.5
    clamped = round(max(0.0, min(100.0, score)), 1)
    tier = "trusted" if clamped >= 75 else "standard" if clamped >= 40 else "restricted"
    return {"trust_score": clamped, "tier": tier}
