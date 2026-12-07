# GHOST CHAT - Veri katmanı

Uygulamanın çalışan verisi **Cloud Firestore** üzerindedir. Sohbet, akış, hikaye, bildirim kuyruğu ve sunucular bu veritabanını kullanır.

`dataconnect/` altındaki PostgreSQL şeması uygulamaya bağlı değildir ve `firebase.json` içinden çıkarıldı. İkinci bir veritabanı olarak deploy edilmez.

## Bildirim

Kapalı mobil uygulama bildirimi FCM ile gider:

1. Uygulama jetonu `users/{uid}/private/push` belgesine yazar.
2. Mesaj gönderimi `push_queue` belgesi oluşturur.
3. `dispatchPushQueue` Cloud Function jetonlara bildirimi yollar ve kuyruğu siler.

Masaüstünde FCM yoktur. Uygulama açıkken yerel bildirim çalışır. Uygulama süreci kapalıyken masaüstü işletim sistemi dışarıdan uyandırılamaz.

## Hikaye

Akışın üstünde 24 saatlik hikaye vardır. Süre `StoryPolicy` ile hem istemcide hem Firestore kuralında sınırlıdır.
