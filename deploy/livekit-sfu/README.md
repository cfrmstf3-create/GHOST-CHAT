# Kendi LiveKit SFU sunucunu kurmak

Uygulama şu an LiveKit Cloud kullanıyor (`wss://ghost-chat-9ek9qk4e.livekit.cloud`).
Kendi sunucuna geçmek isteğe bağlıdır; LiveKit Cloud planın yetmediğinde bu klasörü kullan.

## Gerekenler
- Ubuntu/Debian VPS (en az 2 vCPU, 4 GB RAM; 100+ kişi için 4 vCPU)
- Bir alan adı (ör. `sfu.ornek.com`) ve TLS (Caddy/Nginx ile `wss://`)
- Açık portlar: TCP 7880 (TLS arkasında), TCP 7881, UDP 50000-60000, TURN için UDP/TCP 3478 ve UDP 49152-49999

## Kurulum
```bash
cp .env.example .env
docker run --rm livekit/livekit-server:v1.13.11 generate-keys   # çıktıyı .env'deki LIVEKIT_KEYS'e yaz
docker compose up -d
```

## Uygulamayı ve token worker'ını yeni sunucuya bağlamak
1. Token worker'ına (`ghost_chat/workers/livekit-token`) aynı anahtarı gizli olarak ver:
   `npx wrangler secret put LIVEKIT_API_KEY` ve `npx wrangler secret put LIVEKIT_API_SECRET`,
   `wrangler.jsonc` içindeki `LIVEKIT_URL` değerini `wss://sfu.ornek.com` yap ve `npx wrangler deploy` çalıştır.
2. Uygulamayı `--dart-define=GHOST_LIVEKIT_URL=wss://sfu.ornek.com` ile derle.

Anahtarlar hiçbir zaman bu klasördeki dosyalara yazılmaz; `.env` git'e girmez.
