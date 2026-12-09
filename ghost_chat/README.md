# GHOST CHAT — Flutter İstemci Uygulaması

Windows, Android ve Linux için tek kod tabanıyla geliştirilen **GHOST CHAT** Flutter istemcisi.

## Gereksinimler
- Flutter `3.50+` / Dart `3.14+`
- Android derlemeleri için JDK 17 + Android SDK (API 36)
- Windows masaüstü derlemeleri için Visual Studio 2022 C++ Build Tools

## Hızlı Geliştirici Kurulumu
```bash
cd ghost_chat
flutter pub get
flutter analyze --no-pub
flutter test --no-pub
```

## Çalıştırma & Derleme
```bash
# Windows Masaüstü
flutter run -d windows
flutter build windows --release

# Android Release APK & Google Play AAB (android/keystore.properties gerekir)
flutter build apk --release
flutter build appbundle --release
```

## Güvenlik & Yapılandırma
- İmza anahtarı şablonu: `android/keystore.properties.example` (`keystore.properties` ve `*.jks` repoya eklenmez).
- Güvenlik kapsamı ve bilinen sınırlamalar: [../SECURITY.md](../SECURITY.md) · [SECURITY.md](SECURITY.md)
