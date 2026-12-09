# Cloudflare LiveKit Token Worker — Kurulum ve Doğrulama Raporu

Tarih: 2026-12-04 (Europe/Istanbul)
Proje: GHOST-CHAT

## Tamamlanan kurulum

- Cloudflare'ın resmî `cloudflare/skills` becerileri Codex genel beceri dizinine kuruldu (`%USERPROFILE%\.agents\skills`). Cloudflare MCP `https://mcp.cloudflare.com/mcp` olarak eklendi; OAuth login başarılı ve `codex mcp list` içinde enabled görünüyor. MCP kullanımı için Codex'i yeniden başlatmak gerekir.
- Wrangler 4.171.0 hesabı doğrulandı.
- Worker `ghost-chat-livekit-token` dağıtıldı: `https://ghost-chat-livekit-token.cfrmstf.workers.dev`
- Deployed version ID: `4f1d26ca-285e-4c2d-8843-dd69a904b6a4`
- Wrangler dry-run başarılı (11.33 KiB, gzip 3.56 KiB).
- Uygulamanın varsayılan LiveKit token endpoint'i bu Worker URL'sine yönlendirildi.
- Wrangler config bugünün compatibility date'ini, logs/traces gözlemlenebilirliğini ve Firebase/LiveKit/CORS değişkenlerini içeriyor.

## Test kanıtı

- Worker yerel birim testleri: 9/9 geçti. JWT imza doğrulama, oda/üyelik/ban kontrolleri, auth ve CORS durumları sınandı.
- Flutter `call_sfu_recovery_test.dart`: 9/9 geçti.
- Dağıtılmış Worker'a kimliksiz POST: HTTP 401 `unauthenticated`; public endpoint cevap veriyor ve auth kontrolünü uyguluyor.

Bu testler gerçek Firebase kullanıcı token'ı, LiveKit kimlik bilgileri veya iki cihaz arasındaki gerçek medya akışını doğrulamaz.

## Gerekli kalan adım

`LIVEKIT_API_KEY` ve `LIVEKIT_API_SECRET` Worker secrets henüz eklenmedi. Değerler kullanıcıdan alınmadı ve rapora/kaynak koda eklenmedi. Bu iki secret Wrangler terminalinden girilince kimlik doğrulanmış istek token üretebilir. API key/secret, `wrangler.jsonc` içindeki `LIVEKIT_URL` ile aynı LiveKit projesine ait olmalıdır. Secret'lar eklendikten sonra iki farklı hesap ve iki gerçek cihazla çağrı testi yapılmalıdır.

## Kota hesabı

Workers Free kotası 100.000 gelen istek/gün ve istek başına 10 ms CPU'dur. Her token mint isteği bir gelen Worker isteği sayılır. Ortalama 2 token isteği/kullanıcı-gün varsayımında yaklaşık 50.000 kullanıcı-gün; bir bire bir oturumda iki katılımcının birer token aldığı varsayımında teorik olarak yaklaşık 50.000 oturum/gün eder. Yeniden bağlantı istekleri kotayı tüketir. Bu eşzamanlı ses kapasitesi garantisi değildir; LiveKit proje limiti ve gerçek medya testi belirleyicidir.

## Resmî belgeler

- https://developers.cloudflare.com/agent-setup/prompt.md
- https://developers.cloudflare.com/workers/platform/limits/
- https://developers.cloudflare.com/workers/configuration/secrets/
- https://firebase.google.com/docs/auth/admin/verify-id-tokens
- https://firebase.google.com/docs/firestore/use-rest-api
- https://docs.livekit.io/frontends/build/authentication/
