<div align="center">
  <img src="ghost_chat/website/assets/logo.png" alt="GHOST CHAT Official Logo" width="132" height="132" style="border-radius:28px;" />
  <h1>GHOST CHAT</h1>
  <p><strong>Uçtan Uca Şifreli Mesajlaşma, Canlı Ses/Görüntü ve Topluluk Platformu</strong></p>
  <p><em>End-to-End Encrypted Messaging, Real-Time Voice/Video & Community Platform for Windows, Android & Linux</em></p>

  <p>
    <a href="https://ghost-chat-ae9f9.web.app"><img src="https://img.shields.io/badge/Website-Live-7C3AED?style=for-the-badge&logo=firebase&logoColor=white" alt="Live Website" /></a>
    <img src="https://img.shields.io/badge/Release-v4.5.5-22D3EE?style=for-the-badge" alt="Release" />
    <img src="https://img.shields.io/badge/E2EE-X25519%20%2B%20AES--256--GCM-10B981?style=for-the-badge" alt="E2EE" />
    <img src="https://img.shields.io/badge/k6%20Stress%20Test-2.65ms%20P95%20%C2%B7%200%25%20Err-F59E0B?style=for-the-badge" alt="k6 Load Test" />
    <img src="https://img.shields.io/badge/GHOST%20GUARD-OWASP%20WAF%20%2B%20Casbin%20%2B%20AI-EF4444?style=for-the-badge" alt="GHOST GUARD" />
  </p>
</div>

---

## Öne Çıkan Özellikler

| Modül | Yetenekler |
|---|---|
| **🔐 Sıfır Bilgi E2EE** | `X25519` anahtar değişimi + `AES-256-GCM` şifreleme, Safety Number doğrulama, Kendini İmha + `FLAG_SECURE` ekran görüntüsü koruması |
| **🛡️ GHOST GUARD** | Cihaz içi + AI Vision (NSFW & Gore), OWASP SQLi/XSS/Path Traversal WAF, Casbin RBAC/IDOR, Session Hijacking & HMAC Replay koruması, OpenPhish + YARA RAT/Trojan tarayıcı |
| **🎙️ Canlı Ses & Görüntü** | Frankfurt **LiveKit Cloud SFU** + WebRTC P2P, tek kişiye **Fısıltı (Whisper)**, **Ortak Spotify / YouTube Dinleme**, canlı konuşma halkası |
| **🎵 Hikayeler & Sosyal** | Instagram kalitesinde gradient hikaye stüdyosu, global **Deezer + Apple iTunes** durum müziği, WhatsApp tarzı canlı oylamalar, otomatik oyun/müzik aktivitesi (`VALORANT`, `LoL`, `Spotify`) |
| **🚀 Performans (Yerel HTTP Testi)** | Yerel backend Grafana k6 koşusunda **11.708 istek · %0.000 hata · 2.65 ms P95** *(49 VU tepe değeri, `/health` & `/metrics` uçları; kimlik doğrulamalı mesaj/ses/ödeme akışlarını kapsamaz — bkz. `tests/load/results/`)* |

---

## Platformlar & Kurulum

- **Web Sitesi & İndirme Merkezi:** https://ghost-chat-ae9f9.web.app
- **Windows (64-bit):** Inno Setup Kurulum Sihirbazı (`GHOST_CHAT_V1.0_Windows_Kurulum.exe`)
- **Android (8.0+ arm64):** R8 optimize & Android 15/16 Edge-to-Edge `.apk` / Play Store `.aab`
- **Linux (x86_64):** Tek komut kurulum betiği (`./run_linux.sh`)

---

## Mimari

```text
Flutter Client (Windows / Android / Linux)
  ├── GHOST GUARD Client (RASP · FLAG_SECURE · Explicit/Gore Guard · E2EE X25519)
  ├── LiveKit Cloud SFU (Frankfurt) & WebRTC Media Engine
  ├── Global Music Engine (iTunes TR/US + Deezer) & Rich Presence (Games/Music)
  └── Render Cloud Backend (iyzico-backend · Node.js 22)
        ├── OWASP WAF + Casbin RBAC/IDOR + Session Hijacking Guard
        ├── OpenPhish (300+ URLs) + YARA RAT/Stealer Scanner + ClamAV
        ├── AI Vision Moderation (NudeNet v3 ONNX / Gemini Vision / OpenAI Omni)
        └── Recommendation Engine (Gorse + PostgreSQL/pgvector + Redis + Qdrant)
```

---

<div align="center">
  <sub>© 2026 Ghostech · GHOST CHAT — Built with security, privacy and speed first.</sub>
</div>
