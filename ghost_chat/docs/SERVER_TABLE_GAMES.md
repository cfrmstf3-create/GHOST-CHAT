# Sunucu masa oyunları

Masa oyunları Windows, Linux ve macOS yerel masaüstü istemcilerinde sunucu etkinlikleri altında açılır. Web ve mobil istemcilerde oyun girişi gösterilmez. Her masa en fazla dört Okey veya iki Tavla oyuncusu alır.

## Oyun kuralları

### Düz Okey

- 106 taş kullanılır: gösterge, iki gerçek okey ve iki sahte okey dâhil.
- Başlayan oyuncu 15, diğer oyuncular 14 taş alır.
- Sıra çekme/atmayla ilerler; sunucu taşları ve sırayı doğrular.
- Bitiş, 14 taşın geçerli seri/gruplara ayrılması veya yedi çift koşuluyla doğrulanır.

### 101 Okey

- İlk oyuncu 22, diğer oyuncular 21 taş alır.
- Oyuncu, toplamı en az 101 olan seri/gruplarla açabilir veya en az beş çiftle çift açabilir.
- Açan oyuncular yeni seri/grup indirebilir, masadaki uygun gruplara taş işleyebilir ve temsil ettiği taşla jokeri geri alabilir.
- Açılış/işleme hamlelerinde son taşı tutma kuralı korunur; bitiş son taş atıldığında olur.
- Tur sonu puanlamasında açmamış oyuncuya 202 ceza, açmış oyuncuya elindeki sayıların toplamı yazılır; joker 25 sayılır.

### Tavla

- Standart 24 nokta ve her oyuncuya 15 pul ile başlar.
- Zarlar sunucuda üretilir; rakip pulu kırma, bar üzerinden giriş, kapı ve toplama sunucuda doğrulanır.
- Oyuncu mümkün olan en fazla zarı oynamalı; yalnız bir zar oynanabiliyorsa daha yüksek zar kullanılmalı.
- Normal bitiş 1, mars 2, katmerli mars 3 puan olarak kaydedilir. Bu sürümde katlama küpü ve seri maç hedefi yoktur.

## Güvenlik ve veri akışı

- Oyuncu, sunucu üyeliği ve masadaki koltuk için doğrulanır.
- Hamleler Firestore transaction içinde, tek yetkili oyun motorunda uygulanır.
- Gizli Okey elleri/deste istemciye gönderilmez; masa durumu `game_data` altında istemci okuma/yazmasına kapalıdır.
- İstemci masa durumunu iki saniyede bir yeniler. Her oyuncu yalnızca kendi Okey elini görür.
- Firestore kuralları için `firebase deploy --only firestore:rules` kullanılır.
- `serverGameAction` Cloud Function dağıtımı Firebase Blaze planı ister: `firebase deploy --only functions:serverGameAction`.

## Doğrulama

Function oyun motoru testleri `functions/src/__tests__/server_games_engine.test.ts` içinde tutulur. Masaüstü paketini `flutter build windows --release` ile üretin. Üretim uçtan uca doğrulaması için Functions dağıtımından sonra en az dört ayrı Okey hesabı ve iki ayrı Tavla hesabıyla test masası açın.
