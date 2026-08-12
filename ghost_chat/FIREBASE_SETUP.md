# GHOST CHAT - Firebase Setup Guide

## 🔥 Firebase Data Connect Kurulumu Tamamlandı!

### ✅ Yapılanlar:
1. Firebase Data Connect servisi oluşturuldu
2. PostgreSQL database schema tanımlandı
3. GraphQL queries ve mutations hazırlandı
4. Flutter projesi Firebase'e bağlandı

## 📊 Database Yapısı

### Tablolar:
- **User**: Kullanıcı profilleri
- **Post**: Sosyal medya gönderileri
- **Follow**: Takip ilişkileri
- **Like**: Beğeni sistemi
- **Comment**: Yorum sistemi
- **Story**: 24 saatlik hikayeler
- **StoryView**: Hikaye görüntülemeleri
- **Notification**: Bildirimler
- **Hashtag**: Hashtag'ler
- **PostHashtag**: Post-Hashtag ilişkileri
- **ChatRoom**: Chat odaları
- **ChatParticipant**: Chat katılımcıları

## 🚀 Sonraki Adımlar

### 1. Firebase Console'da SQL Schema'yı Uygula

Firebase Console'a git:
https://console.firebase.google.com/project/ghost-chat-ae9f9/dataconnect

**Şu adımları takip et:**
1. "Data Connect" bölümüne git
2. "us-east4/ghost-chat-ae9f9-service" servisini aç
3. "Schema" sekmesine git
4. "Deploy Schema" butonuna tıkla
5. Schema değişikliklerini onayla

### 2. Flutter SDK'yı Generate Et

Terminal'de:
```bash
cd ghost_chat
flutter pub get
firebase dataconnect:sdk:generate --flutter
```

### 3. Flutter Uygulamayı Çalıştır

```bash
flutter run
```

## 📱 Özellikler

### Mevcut Özellikler:
- ✅ Splash Screen (animasyonlu)
- ✅ Login Page (Email + Google)
- ✅ Home Page (Bottom Navigation)
- ✅ Neon Mor & Gri Tema
- ✅ Firebase Auth Hazır
- ✅ PostgreSQL Database Schema

### Yakında:
- 🔜 Gerçek veri ile post feed
- 🔜 Kullanıcı profilleri
- 🔜 Real-time mesajlaşma
- 🔜 Story sistemi
- 🔜 Fotoğraf/video paylaşma
- 🔜 Push notifications

## 🎨 Tema Renkleri

- **Primary Neon Purple**: #8A2BE2
- **Secondary Neon Purple**: #9370DB
- **Dark Gray**: #1C1C1E
- **Medium Gray**: #2C2C2E
- **Light Gray**: #3A3A3C

## 📞 API Endpoints

Firebase Data Connect otomatik olarak GraphQL API oluşturur:
- **Endpoint**: `https://firebasedataconnect.googleapis.com/v1beta/projects/ghost-chat-ae9f9/locations/us-east4/services/ghost-chat-ae9f9-service`

### Örnek Query:
```graphql
query GetFeedPosts {
  posts(orderBy: { createdAt: DESC }, limit: 20) {
    id
    content
    likesCount
    author {
      username
      photoUrl
    }
  }
}
```

### Örnek Mutation:
```graphql
mutation CreatePost($content: String!) {
  post_insert(data: {
    authorId: "user-id"
    content: $content
  }) {
    id
    createdAt
  }
}
```

## 🔒 Authentication Flow

1. Kullanıcı Email veya Google ile giriş yapar (Firebase Auth)
2. Firebase Auth UID alınır
3. User tablosunda profil oluşturulur
4. JWT token ile GraphQL queries yapılır

## 📚 Dokümantasyon

- [Firebase Data Connect Docs](https://firebase.google.com/docs/data-connect)
- [Flutter Firebase Docs](https://firebase.flutter.dev/)
- [GraphQL Docs](https://graphql.org/learn/)

---

**GHOST CHAT** - Yerli Sosyal Medya Platformu 🇹🇷
Made with ❤️ using Flutter & Firebase
