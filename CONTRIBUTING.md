# Ghost Chat'e Katkıda Bulunma Rehberi (Contributing)

Ghost Chat'e katkıda bulunmak istediğiniz için teşekkürler!

## Geliştirme Ortamı

- **Flutter / Dart:** Flutter `>= 3.24` (Dart `>= 3.5.0`)
- **Node.js Backend:** Node.js `>= 20.0.0`

## Katkı Adımları

1. Depoyu fork'layın ve yeni bir özellik/hata dalı oluşturun (`git checkout -b fix/kisa-aciklama`).
2. Kodunuzu mevcut stil kurallarına uygun yazın (`flutter_lints` / `flutter analyze` 0 uyarı).
3. Değişikliğinizi kapsayan birim/widget testleri ekleyin.
4. Pull Request açmadan önce şu doğrulamaları çalıştırın:
   ```bash
   cd ghost_chat
   flutter analyze
   flutter test

   cd ../iyzico-backend
   npm test
   ```
5. Pull Request açıklamasında neyin, neden değiştiğini ve nasıl test edildiğini kısaca özetleyin.

## Güvenlik ve Davranış Kuralları

- Güvenlik açıkları için [SECURITY.md](SECURITY.md) dosyasını izleyin.
- Tüm katılımcılar [CODE_OF_CONDUCT.md](CODE_OF_CONDUCT.md) kurallarına uymakla yükümlüdür.
