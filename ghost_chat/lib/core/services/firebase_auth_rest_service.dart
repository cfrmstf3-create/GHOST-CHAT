import 'dart:convert';
import 'dart:io' show Platform;
import 'package:flutter/foundation.dart';
import 'package:firebase_auth/firebase_auth.dart';
import '../security/auth_token_manager.dart';
import '../security/pinned_http_client.dart';
import 'app_data_service.dart';
import 'firestore_service.dart';
import 'token_service.dart';
import 'session_service.dart';
import 'mfa_service.dart';
import '../security/e2ee_service.dart';
import '../security/secure_storage_service.dart';

class FirebaseAuthRestService {
  static const String _apiKey = 'AIzaSyCck-ZZg8qWRthly8gs4JSQbF9M8_AYkIQ';
  static const String _projectId = 'ghost-chat-ae9f9';

  /// E-posta ve şifre ile giriş yap.
  /// Linux ortamında veya yerel plugin eksikliğinde doğrudan Firebase Auth REST API'sini kullanır.
  static Future<GhostUserModel> signInWithEmail({
    required String email,
    required String password,
  }) async {
    // 1. Yalnızca mobilde (Android/iOS) native FirebaseAuth kullan;
    // Windows/Linux'ta C++ FirebaseAuth plugin'i unknown-error/takılma üretebildiği
    // için doğrudan saf HTTP REST API kullanılır.
    if (!kIsWeb && !Platform.isLinux && !Platform.isWindows) {
      try {
        final cred = await FirebaseAuth.instance.signInWithEmailAndPassword(
          email: email.trim(),
          password: password,
        );
        if (cred.user != null) {
          final user = await _fetchOrInitFirestoreUser(
            uid: cred.user!.uid,
            email: cred.user!.email ?? email.trim(),
            displayName: cred.user!.displayName,
            photoUrl: cred.user!.photoURL,
          );
          return user;
        }
      } catch (e) {
        if (e is FirebaseAuthException) rethrow;
        debugPrint('Standart FirebaseAuth başarısız, REST fallback deneniyor: $e');
      }
    }

    // 2. Firebase Auth REST API (Linux & Desktop Fallback)
    final url = Uri.parse(
        'https://identitytoolkit.googleapis.com/v1/accounts:signInWithPassword?key=$_apiKey');
    final response = await SecureHttp.client.post(
      url,
      headers: {'Content-Type': 'application/json'},
      body: jsonEncode({
        'email': email.trim(),
        'password': password,
        'returnSecureToken': true,
      }),
    );

    final data = jsonDecode(response.body);

    if (response.statusCode != 200) {
      final errorMsg = data['error']?['message'] as String? ?? 'UNKNOWN_ERROR';
      throw Exception(_translateFirebaseError(errorMsg));
    }

    // Token'ları güvenli kasada sakla
    if (data is Map) {
      await AuthTokenManager.instance.saveFromAuthResponse(Map<String, dynamic>.from(data));
    }

    final String uid = data['localId'] ?? '';
    final String userEmail = data['email'] ?? email.trim();
    final String displayName = data['displayName'] ?? '';

    // Firestore'dan kullanıcı profilini al veya oluştur
    final user = await _fetchOrInitFirestoreUser(
      uid: uid,
      email: userEmail,
      displayName: displayName.isNotEmpty ? displayName : null,
    );

    return user;
  }

  /// Masaüstü tarayıcı OAuth2 akışından dönen Google `idToken` / `accessToken` ile
  /// Firebase Auth (`accounts:signInWithIdp`) oturumu açar.
  static Future<GhostUserModel> signInWithGoogleTokens({
    String? uid,
    String? firebaseIdToken,
    String? firebaseRefreshToken,
    String? idToken,
    String? accessToken,
    String? fallbackEmail,
    String? fallbackDisplayName,
    String? fallbackPhotoUrl,
  }) async {
    // 0. Masaüstü tarayıcı Firebase signInWithPopup'tan doğrudan doğrulanmış
    //    Firebase ID Token + UID geldiyse, C++ SDK veya ek IDP turu olmadan
    //    anında oturumu kaydet ve kullanıcı profilini yükle.
    if (firebaseIdToken != null &&
        firebaseIdToken.isNotEmpty &&
        uid != null &&
        uid.isNotEmpty) {
      await AuthTokenManager.instance.saveFromAuthResponse({
        'idToken': firebaseIdToken,
        if (firebaseRefreshToken != null && firebaseRefreshToken.isNotEmpty)
          'refreshToken': firebaseRefreshToken,
        'localId': uid,
        'expiresIn': '3600',
      });
      final email = (fallbackEmail != null && fallbackEmail.isNotEmpty)
          ? fallbackEmail
          : '$uid@gmail.com';
      return _fetchOrInitFirestoreUser(
        uid: uid,
        email: email,
        displayName: (fallbackDisplayName != null && fallbackDisplayName.isNotEmpty)
            ? fallbackDisplayName
            : null,
        photoUrl: fallbackPhotoUrl,
      );
    }

    // 1. Yalnızca mobil (Android/iOS) native FirebaseAuth credential kullanır;
    // Windows/Linux C++ Firebase SDK web Google token'ında kilitlenebildiği için
    // masaüstünde doğrudan güvenli HTTP REST `accounts:signInWithIdp` kullanılır.
    if (!kIsWeb && !Platform.isLinux && !Platform.isWindows) {
      try {
        final credential = GoogleAuthProvider.credential(
          idToken: idToken,
          accessToken: accessToken,
        );
        final cred = await FirebaseAuth.instance
            .signInWithCredential(credential)
            .timeout(const Duration(seconds: 12));
        final fbUser = cred.user;
        if (fbUser != null) {
          return await _fetchOrInitFirestoreUser(
            uid: fbUser.uid,
            email: fbUser.email ?? fallbackEmail ?? '${fbUser.uid}@gmail.com',
            displayName: fbUser.displayName ?? fallbackDisplayName,
            photoUrl: fbUser.photoURL ?? fallbackPhotoUrl,
          );
        }
      } catch (e) {
        debugPrint('Native signInWithCredential(Google) başarısız, REST signInWithIdp deneniyor: $e');
      }
    }

    // 2. Firebase Auth REST API: accounts:signInWithIdp (Windows / Linux / Fallback)
    final postParts = <String>['providerId=google.com'];
    if (idToken != null && idToken.isNotEmpty) {
      postParts.add('id_token=${Uri.encodeQueryComponent(idToken)}');
    }
    if (accessToken != null && accessToken.isNotEmpty) {
      postParts.add('access_token=${Uri.encodeQueryComponent(accessToken)}');
    }

    final url = Uri.parse(
        'https://identitytoolkit.googleapis.com/v1/accounts:signInWithIdp?key=$_apiKey');
    final response = await SecureHttp.client
        .post(
          url,
          headers: {'Content-Type': 'application/json'},
          body: jsonEncode({
            'postBody': postParts.join('&'),
            'requestUri': 'http://localhost',
            'returnIdpCredential': true,
            'returnSecureToken': true,
          }),
        )
        .timeout(const Duration(seconds: 15));

    final data = jsonDecode(response.body);
    if (response.statusCode != 200) {
      final errorMsg = data['error']?['message'] as String? ?? 'GOOGLE_IDP_ERROR';
      throw Exception(_translateFirebaseError(errorMsg));
    }

    if (data is Map) {
      await AuthTokenManager.instance
          .saveFromAuthResponse(Map<String, dynamic>.from(data));
    }

    final resolvedUid = (data['localId'] ?? '').toString();
    final email = (data['email'] ?? fallbackEmail ?? '$resolvedUid@gmail.com').toString();
    final displayName =
        (data['displayName'] ?? data['fullName'] ?? fallbackDisplayName ?? '').toString();
    final photoUrl = (data['photoUrl'] ?? fallbackPhotoUrl)?.toString();

    return _fetchOrInitFirestoreUser(
      uid: resolvedUid,
      email: email,
      displayName: displayName.isNotEmpty ? displayName : null,
      photoUrl: photoUrl,
    );
  }

  /// Yeni kullanıcı kaydı oluştur (Email & Password).
  static Future<GhostUserModel> registerWithEmail({
    required String email,
    required String password,
    required String username,
    String? fullName,
  }) async {
    // 1. Yalnızca mobilde (Android/iOS) native FirebaseAuth kullan;
    // Windows/Linux'ta C++ FirebaseAuth plugin'i unknown-error/takılma üretebildiği
    // için doğrudan saf HTTP REST API kullanılır.
    if (!kIsWeb && !Platform.isLinux && !Platform.isWindows) {
      try {
        final cred = await FirebaseAuth.instance.createUserWithEmailAndPassword(
          email: email.trim(),
          password: password,
        );
        if (cred.user != null) {
          final user = GhostUserModel(
            uid: cred.user!.uid,
            username: username.trim(),
            fullName: (fullName?.trim().isNotEmpty ?? false) ? fullName!.trim() : username.trim(),
            email: email.trim(),
            bio: 'Merhaba, ben de artık Ghost Chat topluluğundayım! 👻',
            isOnline: true,
          );
          await _saveFirestoreUser(user);
          await _createSessionAndTokens(user.uid);
          return user;
        }
      } catch (e) {
        if (e is FirebaseAuthException) rethrow;
        debugPrint('Standart FirebaseAuth register başarısız, REST fallback: $e');
      }
    }

    // 2. Firebase Auth REST API ile kayıt
    final url = Uri.parse(
        'https://identitytoolkit.googleapis.com/v1/accounts:signUp?key=$_apiKey');
    final response = await SecureHttp.client.post(
      url,
      headers: {'Content-Type': 'application/json'},
      body: jsonEncode({
        'email': email.trim(),
        'password': password,
        'returnSecureToken': true,
      }),
    );

    final data = jsonDecode(response.body);

    if (response.statusCode != 200) {
      final errorMsg = data['error']?['message'] as String? ?? 'UNKNOWN_ERROR';
      throw Exception(_translateFirebaseError(errorMsg));
    }

    // Token'ları güvenli kasada sakla
    if (data is Map) {
      await AuthTokenManager.instance.saveFromAuthResponse(Map<String, dynamic>.from(data));
    }

    final String uid = data['localId'] ?? '';
    final String idToken = data['idToken'] ?? '';

    // E-posta doğrulama linki gönder (REST API)
    if (idToken.isNotEmpty) {
      try {
        final verifyUrl = Uri.parse(
            'https://identitytoolkit.googleapis.com/v1/accounts:sendOobCode?key=$_apiKey');
        await SecureHttp.client.post(
          verifyUrl,
          headers: {'Content-Type': 'application/json'},
          body: jsonEncode({
            'requestType': 'VERIFY_EMAIL',
            'idToken': idToken,
          }),
        );
      } catch (_) {}
    }

    final user = GhostUserModel(
      uid: uid,
      username: username.trim(),
      fullName: (fullName?.trim().isNotEmpty ?? false) ? fullName!.trim() : username.trim(),
      email: email.trim(),
      bio: 'Merhaba, ben de artık Ghost Chat topluluğundayım! 👻',
      isOnline: true,
    );

    // Firestore'a kaydet
    await _saveFirestoreUser(user);
    if (uid.isNotEmpty) {
      await _createSessionAndTokens(uid);
    }

    return user;
  }

  /// Şifre sıfırlama bağlantısı gönder (REST API)
  static Future<void> sendPasswordResetEmail({required String email}) async {
    final url = Uri.parse(
        'https://identitytoolkit.googleapis.com/v1/accounts:sendOobCode?key=$_apiKey');
    final response = await SecureHttp.client.post(
      url,
      headers: {'Content-Type': 'application/json'},
      body: jsonEncode({
        'requestType': 'PASSWORD_RESET',
        'email': email.trim(),
      }),
    );

    if (response.statusCode != 200) {
      final data = jsonDecode(response.body);
      final errorMsg = data['error']?['message'] as String? ?? 'UNKNOWN_ERROR';
      throw Exception(_translateFirebaseError(errorMsg));
    }
  }

  /// Resolves a Firebase ID token from the native SDK first, falling back to [AuthTokenManager].
  static Future<String?> _resolveIdToken() async {
    try {
      final fbUser = FirebaseAuth.instance.currentUser;
      if (fbUser != null) {
        final token = await fbUser.getIdToken();
        if (token != null && token.isNotEmpty) return token;
      }
    } catch (_) {}
    try {
      final token = await AuthTokenManager.instance.getValidIdToken();
      if (token != null && token.isNotEmpty) return token;
    } catch (_) {}
    return null;
  }

  /// Firestore REST API üzerinden kullanıcı profilini getirir, yoksa oluşturur.
  static Future<GhostUserModel> _fetchOrInitFirestoreUser({
    required String uid,
    required String email,
    String? displayName,
    String? photoUrl,
  }) async {
    try {
      final url = Uri.parse(
          'https://firestore.googleapis.com/v1/projects/$_projectId/databases/(default)/documents/users/$uid?key=$_apiKey');
      final idToken = await _resolveIdToken();
      final response = await SecureHttp.client.get(
        url,
        headers: (idToken != null && idToken.isNotEmpty)
            ? {'Authorization': 'Bearer $idToken'}
            : null,
      );

      if (response.statusCode == 200) {
        final data = jsonDecode(response.body);
        final fields = data['fields'] as Map<String, dynamic>? ?? {};

        final username = fields['username']?['stringValue'] ?? email.split('@')[0];
        final fullName = fields['displayName']?['stringValue'] ??
            fields['fullName']?['stringValue'] ??
            displayName ??
            username;
        final profileImageUrl =
            fields['profileImageUrl']?['stringValue'] ?? photoUrl;
        final bio = fields['bio']?['stringValue'] ?? '';
        final isOnline = fields['isOnline']?['booleanValue'] ?? true;
        final badge = fields['badge']?['stringValue'] ?? '';
        final followersCount =
            int.tryParse('${fields['followersCount']?['integerValue'] ?? 0}') ?? 0;
        final followingCount =
            int.tryParse('${fields['followingCount']?['integerValue'] ?? 0}') ?? 0;
        final postsCount =
            int.tryParse('${fields['postsCount']?['integerValue'] ?? 0}') ?? 0;

        // Check MFA status
        final mfaEnabled = fields['mfaEnabled']?['booleanValue'] ?? false;
        if (mfaEnabled) {
          // MFA verification would be handled in the UI layer
          debugPrint('MFA is enabled for user $uid');
        }

        // Create session and tokens after successful authentication
        await _createSessionAndTokens(uid);

        return GhostUserModel(
          uid: uid,
          username: username,
          fullName: fullName,
          email: email,
          profileImageUrl: profileImageUrl,
          bio: bio,
          isOnline: isOnline,
          followersCount: followersCount,
          followingCount: followingCount,
          postsCount: postsCount,
          badge: badge,
        );
      }
    } catch (e) {
      debugPrint('Firestore fetch user error: $e');
    }

    // Kullanıcı Firestore'da henüz yoksa yeni model oluşturup kaydet
    final fallbackUsername = email.split('@')[0];
    final newUser = GhostUserModel(
      uid: uid,
      username: fallbackUsername,
      fullName: displayName ?? fallbackUsername,
      email: email,
      profileImageUrl: photoUrl,
      bio: 'GHOST CHAT kullanıcısı 👻',
      isOnline: true,
    );

    await _saveFirestoreUser(newUser);
    await _createSessionAndTokens(uid);
    return newUser;
  }

  /// Creates session and tokens after successful authentication
  static Future<void> _createSessionAndTokens(String uid) async {
    try {
      // Generate and store tokens
      final accessToken = TokenService.instance.generateAccessToken(uid);
      final refreshToken = TokenService.instance.generateRefreshToken();
      await TokenService.instance.storeTokens(
        accessToken,
        refreshToken,
        uid: uid,
      );

      // Create session with the same refreshToken so its SHA-256 hash matches
      final sessionId = await SessionService.instance.createSession(
        uid,
        refreshToken: refreshToken,
      );
      debugPrint('Session created: $sessionId');
    } catch (e) {
      debugPrint('Error creating session and tokens: $e');
      // Non-critical error, continue with login
    }
  }

  /// Firestore REST API ile kullanıcı dokümanını kaydeder/günceller.
  static Future<void> _saveFirestoreUser(GhostUserModel user) async {
    try {
      final url = Uri.parse(
          'https://firestore.googleapis.com/v1/projects/$_projectId/databases/(default)/documents/users/${user.uid}?key=$_apiKey');
      final idToken = await _resolveIdToken();
      await SecureHttp.client.patch(
        url,
        headers: {
          'Content-Type': 'application/json',
          if (idToken != null && idToken.isNotEmpty)
            'Authorization': 'Bearer $idToken',
        },
        body: jsonEncode({
          'fields': {
            'uid': {'stringValue': user.uid},
            'username': {'stringValue': user.username},
            'displayName': {'stringValue': user.fullName},
            'fullName': {'stringValue': user.fullName},
            'email': {'stringValue': user.email},
            if (user.profileImageUrl != null)
              'profileImageUrl': {'stringValue': user.profileImageUrl!},
            'bio': {'stringValue': user.bio},
            'isOnline': {'booleanValue': true},
            'followersCount': {'integerValue': user.followersCount.toString()},
            'followingCount': {'integerValue': user.followingCount.toString()},
            'postsCount': {'integerValue': user.postsCount.toString()},
            'createdAt': {'timestampValue': DateTime.now().toUtc().toIso8601String()},
          }
        }),
      );
    } catch (e) {
      debugPrint('Firestore save user error: $e');
    }
  }

  /// Şifre güncelleme (Hem Native hem de Linux REST destekli)
  static Future<void> changePassword({
    required String email,
    required String currentPassword,
    required String newPassword,
  }) async {
    // 1. Yalnızca mobilde native FirebaseAuth reauth/updatePassword kullan
    if (!kIsWeb && !Platform.isLinux && !Platform.isWindows) {
      try {
        final currentUser = FirebaseAuth.instance.currentUser;
        if (currentUser != null && currentUser.email != null) {
          final credential = EmailAuthProvider.credential(
            email: currentUser.email!,
            password: currentPassword,
          );
          await currentUser.reauthenticateWithCredential(credential);
          await currentUser.updatePassword(newPassword);
          return;
        }
      } catch (e) {
        if (e is FirebaseAuthException) rethrow;
        debugPrint('Standart reauth/updatePassword başarısız, REST fallback deneniyor: $e');
      }
    }

    // 2. Firebase Auth REST API (Linux & Desktop Fallback)
    // Adım A: Mevcut şifre ile doğrula ve idToken al
    final verifyUrl = Uri.parse(
        'https://identitytoolkit.googleapis.com/v1/accounts:signInWithPassword?key=$_apiKey');
    final verifyResponse = await SecureHttp.client.post(
      verifyUrl,
      headers: {'Content-Type': 'application/json'},
      body: jsonEncode({
        'email': email.trim(),
        'password': currentPassword,
        'returnSecureToken': true,
      }),
    );

    final verifyData = jsonDecode(verifyResponse.body);
    if (verifyResponse.statusCode != 200) {
      final errorMsg =
          verifyData['error']?['message'] as String? ?? 'INVALID_PASSWORD';
      throw Exception(_translateFirebaseError(errorMsg));
    }

    final idToken = verifyData['idToken'] as String?;
    if (idToken == null || idToken.isEmpty) {
      throw Exception('Kimlik doğrulama belirteci alınamadı.');
    }

    // Adım B: Yeni şifreyi güncelle
    final updateUrl = Uri.parse(
        'https://identitytoolkit.googleapis.com/v1/accounts:update?key=$_apiKey');
    final updateResponse = await SecureHttp.client.post(
      updateUrl,
      headers: {'Content-Type': 'application/json'},
      body: jsonEncode({
        'idToken': idToken,
        'password': newPassword,
        'returnSecureToken': true,
      }),
    );

    final updateData = jsonDecode(updateResponse.body);
    if (updateResponse.statusCode != 200) {
      final errorMsg =
          updateData['error']?['message'] as String? ?? 'WEAK_PASSWORD';
      throw Exception(_translateFirebaseError(errorMsg));
    }

    if (updateData is Map) {
      await AuthTokenManager.instance.saveFromAuthResponse(Map<String, dynamic>.from(updateData));
    }
  }

  static String _translateFirebaseError(String code) {
    if (code.contains('INVALID_LOGIN_CREDENTIALS') ||
        code.contains('EMAIL_NOT_FOUND') ||
        code.contains('INVALID_PASSWORD')) {
      return 'E-posta veya şifre hatalı. Lütfen bilgilerinizi kontrol edin.';
    }
    if (code.contains('EMAIL_EXISTS')) {
      return 'Bu e-posta adresi zaten kullanımda. Giriş yapmayı deneyin.';
    }
    if (code.contains('TOO_MANY_ATTEMPTS_TRY_LATER')) {
      return 'Çok fazla başarısız deneme yapıldı. Lütfen birkaç dakika sonra tekrar deneyin.';
    }
    if (code.contains('WEAK_PASSWORD')) {
      return 'Şifre çok zayıf. En az 6 karakter olmalıdır.';
    }
    if (code.contains('USER_DISABLED')) {
      return 'Bu hesap devre dışı bırakılmış.';
    }
    if (code.contains('INVALID_EMAIL')) {
      return 'Geçersiz e-posta formatı girdiniz.';
    }
    return 'Giriş yapılamadı: $code';
  }

  /// Checks if MFA is enabled for a user (called before completing login)
  static Future<bool> isMfaEnabled(String uid) async {
    try {
      return await MfaService.instance.isMfaEnabled(uid);
    } catch (e) {
      debugPrint('Error checking MFA status: $e');
      return false;
    }
  }

  /// Revokes session on logout
  static Future<void> revokeCurrentSession(String uid) async {
    try {
      final sessionId = SessionService.instance.currentSessionId;
      if (sessionId != null) {
        await SessionService.instance.revokeSession(uid, sessionId);
      }
      await TokenService.instance.clearTokens();
      SessionService.instance.clearCurrentSession();
    } catch (e) {
      debugPrint('Error revoking session: $e');
    }
  }

  /// Hesabı ve ilişkili verileri kalıcı olarak siler
  /// (Google Play & App Store hesap silme politikası uyumu).
  static Future<void> deleteAccountPermanently({
    required String uid,
    String? email,
    String? password,
  }) async {
    // 1. İsteğe bağlı yeniden doğrulama (taze ID token için)
    if (email != null &&
        email.isNotEmpty &&
        password != null &&
        password.isNotEmpty) {
      await signInWithEmail(email: email, password: password);
    }

    final idToken = await AuthTokenManager.instance.getValidIdToken();

    // 2. Firestore üzerindeki kullanıcı, özel MFA/E2EE ve gönderi verilerini sil
    await FirestoreService.deleteUserData(uid);
    await revokeCurrentSession(uid);

    // 3. Firebase Auth kaydını sil (önce native SDK, olmazsa REST accounts:delete)
    var authDeleted = false;
    if (!kIsWeb && !Platform.isLinux && !Platform.isWindows) {
      try {
        final fbUser = FirebaseAuth.instance.currentUser;
        if (fbUser != null && fbUser.uid == uid) {
          await fbUser.delete();
          authDeleted = true;
        }
      } catch (e) {
        debugPrint('Native FirebaseAuth delete fallback to REST: $e');
      }
    }

    if (!authDeleted && idToken != null && idToken.isNotEmpty) {
      final url = Uri.parse(
        'https://identitytoolkit.googleapis.com/v1/accounts:delete?key=$_apiKey',
      );
      final res = await SecureHttp.client.post(
        url,
        headers: {'Content-Type': 'application/json'},
        body: jsonEncode({'idToken': idToken}),
      );
      if (res.statusCode != 200) {
        final body = jsonDecode(res.body);
        final code = body['error']?['message'] as String? ?? 'DELETE_FAILED';
        if (code.contains('CREDENTIAL_TOO_OLD_LOGIN_AGAIN')) {
          throw Exception(
            'Güvenlik gereği hesabınızı silmek için şifrenizi girerek yeniden doğrulama yapmalısınız.',
          );
        }
        throw Exception('Hesap silinemedi: $code');
      }
    }

    // 4. Yerel şifreli kasayı ve oturumu tamamen sıfırla
    await AuthTokenManager.instance.clear();
    await SecureStorageService.instance.deleteByPrefix('e2ee.');
    E2EEService.instance.reset();
  }
}
