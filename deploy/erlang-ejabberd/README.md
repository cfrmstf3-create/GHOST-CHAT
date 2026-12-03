# Ghost Chat — Erlang/BEAM + Ejabberd Dağıtım Paketi

Bu dizin, WhatsApp benzeri yüksek ölçekli mesaj yönlendirme mimarisini kendi VPS sunucunuzda çalıştırmak için hazır **Erlang/BEAM + Ejabberd + Mnesia** yapılandırmasını içerir.

## Mimari Özellikler
- **Erlang / BEAM Sanal Makinesi:** Milyonlarca hafif izole işlem (process), otomatik hata kurtarma ve sıfır kesintiyle canlı kod güncelleme (*hot code swapping*).
- **Mnesia (RAM Yönlendirme):** `default_ram_db: mnesia` ile çevrimiçi kullanıcıların yönlendirme tabloları ağ/disk gecikmesi olmadan RAM'den okunur.
- **Geçici Depolama (Ephemeral Delivery):** `mod_mam` (sunucu tarafı arşiv) kapalıdır; yalnızca `mod_offline` ile çevrimdışı alıcılar için geçici kuyruk tutulur ve teslim sonrası silinir. Sohbet geçmişi cihazdaki yerel depoda saklanır.
- **Hızlı Medya Aktarımı:** `mod_http_upload` ile fotoğraf, video ve sesli mesajlar doğrudan HTTP üzerinden aktarılır.
- **WebRTC:** Sesli ve görüntülü aramalar uçtan uca şifreli WebRTC + LiveKit SFU (`deploy/livekit-sfu`) üzerinden çalışır.

## Başlatma
```bash
cd deploy/erlang-ejabberd
ERLANG_COOKIE="$(openssl rand -hex 24)" docker compose up -d
```
