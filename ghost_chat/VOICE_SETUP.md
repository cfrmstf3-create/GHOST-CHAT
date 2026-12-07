# Sesli görüşme token servisi (Cloudflare Workers Free)

Firebase Functions dağıtımı Blaze planı ve faturalandırma hesabı istediği için bu proje ücretsiz Worker seçeneğini kullanır. Firebase projesine secret veya function dağıtılmaz.

## 1. LiveKit bilgileri

LiveKit Cloud projesinden `wss://...livekit.cloud` adresi, API key ve API secret gerekir. API key/secret uygulamaya veya Git'e konmamalıdır. API anahtarının kullandığın `LIVEKIT_URL` ile aynı LiveKit projesine ait olduğunu kontrol et.

## 2. Worker'ı hazırla ve dağıt

CMD'yi bu klasörde aç: `ghost_chat/workers/livekit-token`.

Cloudflare Wrangler, güncel/desteklenen Node.js sürümlerini destekler; mevcut Node.js 26 sürümün Wrangler için kullanılabilir. Ardından:

```cmd
npm install --save-dev wrangler@latest
npx wrangler login
npm test
npx wrangler deploy
```

`wrangler.jsonc` içindeki `LIVEKIT_URL` değerini LiveKit URL'n ile, `ALLOWED_ORIGINS` değerini web uygulamanın tam origin'i ile eşleştir. Birden fazla web origin'i virgülle ayır. Flutter yerel uygulamaları Origin başlığı göndermediği için bu listeyi CORS amacıyla kullanır.

Worker dağıtıldı ve şu an secrets eksik olduğu için kimlik doğrulanmış token isteklerine 503 döndürür. CMD'de Worker klasörüne geç; önce API key komutunu çalıştır ve terminalde istenince key'i gir:

```cmd
npx wrangler secret put LIVEKIT_API_KEY
```

Komut tamamlanınca API secret komutunu **ayrı** çalıştır; terminalde istenince secret'ı gir:

```cmd
npx wrangler secret put LIVEKIT_API_SECRET
```

Her komut yeni Worker sürümünü dağıtır. Değerleri sohbete veya kaynak dosyalarına yapıştırma. İlk deploy çıktısındaki Worker adresini sakla; bu adres gizli değildir.

## 3. Uygulamayı bu Worker'a bağla

Uygulama varsayılan token adresi olarak dağıtılmış Worker URL'sini kullanıyor. Başka bir Worker kullanacaksan `ghost_chat` klasöründe şu opsiyonel override ile çalıştır; `accountname` kısmını kendi Workers alt alan adınla değiştir:

```cmd
flutter run --dart-define=GHOST_LIVEKIT_TOKEN_ENDPOINT=https://ghost-chat-livekit-token.accountname.workers.dev
```

Bu değer derleme zamanında verilir. Dağıtılacak Android/Windows/web paketi de aynı `--dart-define` ile yeniden derlenmelidir. Varsayılan Firebase URL'si Worker dağıtılana kadar 404 vermeye devam eder.

## Güvenlik ve sınırlar

Worker Firebase ID token'ını Google imza anahtarlarıyla doğrular. Firestore REST çağrılarını kullanıcının ID token'ıyla yapar; böylece Firestore Security Rules uygulanır. Çağrı odasında caller/receiver, kanal odasında sunucu üyeliği/yasak/oda kuralları kontrol edilir. LiveKit API secret yalnızca Cloudflare Worker secret olarak tutulur. Testler yerel sahte yanıtlarla çalışır; dağıtımdan sonra iki hesap ve iki gerçek cihazla ayrıca çağrı testi yapılmalıdır.

Güncel Workers Free limiti 100.000 gelen istek/gün ve istek başına 10 ms CPU'dur. Her yeni LiveKit token isteği bir gelen Worker isteğidir; yeniden bağlanma da yeni token ister. Örneğin kullanıcı başına günde ortalama 2 token isteğinde yaklaşık 50.000 kullanıcı-günü; iki kişilik her aramada 2 token isteği varsayımıyla yaklaşık 50.000 bire bir arama oturumu/gün eder. Bu yalnızca token servisi kotası hesabıdır; eşzamanlı arama kapasitesi veya LiveKit medya kapasitesi garantisi değildir.
