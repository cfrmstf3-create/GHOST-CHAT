# Yerel doğrulama özeti — 4 Aralık 2026

## Authenticated messaging flow (Grafana k6 OSS)

- Hedef: yalnızca `127.0.0.1:3000`; Firebase Auth Emulator `127.0.0.1:9099`; demo project `demo-ghost-chat`.
- Yük: 1 VU, 30 saniye; 6 tamamlanan iterasyon, 30 HTTP isteği.
- Sonuç: 36/36 check geçti; HTTP hata oranı %0; enqueue/drain/ack akışı 6/6 (%100); WebSocket auth 2/2 (%100); k6 tanımlı işlev eşikleri geçti.
- P95 HTTP: yaklaşık 5.017 saniye. Bu test işlev koşusudur; flow profilinde performans gecikme eşiği uygulanmadı. 1 VU sonucu kapasite/ölçek sertifikası değildir.
- Canlı servis, gerçek kullanıcı hesabı, gerçek ödeme, gerçek dosya deposu veya gerçek WebRTC medya akışı kullanılmadı.

## Flutter client verification

- Analyzer: `dart analyze --format machine lib test` (working directory: `ghost_chat`), exit code 0, 0 diagnostic lines.
- Full Flutter test suite: exit code 0, 197 passed, 0 failed; `flutter_test.log` is the captured runner output.
- Test harness fixes: REST routing test now exercises the production participant-presence update; login test injects deterministic test device metadata to avoid hanging on native device-info plugins. Production device metadata behavior is unchanged.

## Limitations

This is locally reproducible test evidence, not an independent audit, accredited laboratory report, or product certification. The flow does not cover Firestore message persistence, real WebRTC audio/video, file storage, or payment completion.
