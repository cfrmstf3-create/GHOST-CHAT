import 'dart:io' show Platform;
import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:google_sign_in/google_sign_in.dart';
import '../../../../core/constants/app_colors.dart';
import '../../../../core/l10n/app_l10n.dart';
import '../../../../core/services/app_data_service.dart';
import '../../../../core/services/desktop_google_auth_service.dart';
import '../../../../core/services/firestore_service.dart';
import '../../../../core/services/firebase_auth_rest_service.dart';
import '../../../../core/services/mfa_service.dart';
import '../../../../core/widgets/ghost_logo.dart';
import '../../../../core/widgets/ui/ghost_ui.dart';
import 'device_unlock_page.dart';
import 'mfa_verify_page.dart';
import 'register_page.dart';

/// Hangi giriş eyleminin sürmekte olduğunu belirtir (buton yükleme durumları).
enum _LoginAction { email, google, sms, verify }

class LoginPage extends StatefulWidget {
  const LoginPage({super.key});

  @override
  State<LoginPage> createState() => _LoginPageState();
}

class _LoginPageState extends State<LoginPage> {
  final _formKey = GlobalKey<FormState>();
  final _emailController = TextEditingController();
  final _passwordController = TextEditingController();
  final _phoneController = TextEditingController();
  final _smsController = TextEditingController();
  final _passwordFocus = FocusNode();

  bool _isLoading = false;
  bool _isPasswordVisible = false;
  bool _smsSent = false;
  String? _verificationId;

  /// 0 = E-posta, 1 = Telefon
  int _method = 0;
  _LoginAction? _activeAction;

  @override
  void dispose() {
    _emailController.dispose();
    _passwordController.dispose();
    _phoneController.dispose();
    _smsController.dispose();
    _passwordFocus.dispose();
    super.dispose();
  }

  void _startLoading(_LoginAction action) {
    setState(() {
      _isLoading = true;
      _activeAction = action;
    });
  }

  bool _busy(_LoginAction action) => _isLoading && _activeAction == action;

  // ---------------------------------------------------------------
  // E-POSTA VEYA KULLANICI ADI İLE GİRİŞ
  // ---------------------------------------------------------------
  Future<void> _signInWithEmail() async {
    if (_isLoading) return;
    if (!_formKey.currentState!.validate()) return;
    _startLoading(_LoginAction.email);

    try {
      final rawInput = _emailController.text.trim();
      String effectiveEmail = rawInput;

      // Eğer kullanıcı adı girildiyse e-postayı otomatik bul
      if (!rawInput.contains('@')) {
        try {
          final users = await FirestoreService.searchUsers(rawInput);
          final matched = users.firstWhere(
            (u) => '${u['username']}'.toLowerCase() == rawInput.toLowerCase(),
            orElse: () => {},
          );
          if (matched.isNotEmpty &&
              matched['email'] != null &&
              '${matched['email']}'.contains('@')) {
            effectiveEmail = matched['email'];
          } else {
            effectiveEmail = '$rawInput@ghostchat.im';
          }
        } catch (_) {
          effectiveEmail = '$rawInput@ghostchat.im';
        }
      }

      final user = await FirebaseAuthRestService.signInWithEmail(
        email: effectiveEmail,
        password: _passwordController.text,
      );

      await _completeSignIn(user, 'Giriş başarılı. Hoş geldin!');
    } catch (e) {
      final msg = e.toString().replaceAll('Exception: ', '');
      if (msg.contains('E-posta veya şifre hatalı')) {
        _showSetPasswordDialog(
          prefilledEmail: _emailController.text.trim(),
          reason:
              'Giriş başarısız. Bu hesabı daha önce Google ile açtıysanız henüz bir şifresi yoktur.',
        );
      } else {
        _showErrorSnackBar(msg);
      }
    } finally {
      if (mounted) setState(() => _isLoading = false);
    }
  }

  // ---------------------------------------------------------------
  // LINUX: GOOGLE HESABINA ŞİFRE TANIMLAMA
  // ---------------------------------------------------------------
  void _showSetPasswordDialog(
      {String prefilledEmail = '', required String reason}) {
    final ctrl = TextEditingController(text: prefilledEmail);

    Future<void> submit(BuildContext ctx) async {
      final email = ctrl.text.trim();
      if (!email.contains('@')) {
        _showErrorSnackBar('Geçerli bir e-posta adresi girin.');
        return;
      }
      Navigator.pop(ctx);
      try {
        await FirebaseAuthRestService.sendPasswordResetEmail(email: email);
        _emailController.text = email;
        _showSuccessSnackBar(
            'Bağlantı $email adresine gönderildi. Spam klasörünü de kontrol et.');
      } catch (e) {
        _showErrorSnackBar(e.toString().replaceAll('Exception: ', ''));
      }
    }

    showDialog(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Row(
          children: [
            Container(
              width: 36,
              height: 36,
              decoration: BoxDecoration(
                color: AppColors.accentSoft,
                borderRadius: BorderRadius.circular(AppRadius.sm),
              ),
              child: Icon(Icons.key_rounded, size: 20, color: AppColors.accent),
            ),
            const SizedBox(width: AppSpacing.md),
            const Expanded(child: Text('Hesabına şifre tanımla')),
          ],
        ),
        content: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 420),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                reason,
                style: TextStyle(
                    color: AppColors.textPrimary, fontSize: 14, height: 1.5),
              ),
              const SizedBox(height: AppSpacing.sm),
              Text(
                'Google (Gmail) adresini gir, sana bir bağlantı gönderelim. '
                'Bağlantıdan şifreni belirle, sonra burada e-posta ve şifre ile giriş yap. '
                'Telefonda Google ile giriş aynı hesapla çalışmaya devam eder.',
                style: TextStyle(
                    color: AppColors.textSecondary,
                    fontSize: 13.5,
                    height: 1.5),
              ),
              const SizedBox(height: AppSpacing.lg),
              GhostTextField(
                controller: ctrl,
                label: 'Gmail adresin',
                hint: 'ornek@gmail.com',
                prefixIcon: Icons.mail_outline_rounded,
                keyboardType: TextInputType.emailAddress,
                textInputAction: TextInputAction.send,
                autofocus: prefilledEmail.isEmpty,
                onSubmitted: (_) => submit(ctx),
              ),
            ],
          ),
        ),
        actionsPadding: const EdgeInsets.fromLTRB(16, 0, 16, 16),
        actions: [
          GhostButton.ghost(
            label: 'Vazgeç',
            compact: true,
            onPressed: () => Navigator.pop(ctx),
          ),
          GhostButton(
            label: 'Bağlantı gönder',
            icon: Icons.send_rounded,
            compact: true,
            onPressed: () => submit(ctx),
          ),
        ],
      ),
    );
  }

  // ---------------------------------------------------------------
  // GOOGLE İLE GİRİŞ
  // ---------------------------------------------------------------
  Future<void> _signInWithGoogle() async {
    if (_isLoading) return;
    _startLoading(_LoginAction.google);
    try {
      if (kIsWeb) {
        final provider = GoogleAuthProvider()
          ..setCustomParameters({'prompt': 'select_account'});
        final userCred = await FirebaseAuth.instance.signInWithPopup(provider);
        if (userCred.user != null) {
          await _handleFirebaseGoogleUser(userCred.user!);
        }
        return;
      }

      if (Platform.isWindows || Platform.isLinux || Platform.isMacOS) {
        _showSuccessSnackBar(
          'Tarayıcıda Google hesabınızı seçin, giriş otomatik tamamlanacak.',
        );
        final browserResult = await DesktopGoogleAuthService.signInWithBrowser();
        if (browserResult == null || !browserResult.hasTokens) {
          if (mounted) {
            _showErrorSnackBar('Google ile giriş iptal edildi veya zaman aşımına uğradı.');
          }
          return;
        }
        final loggedInUser = await FirebaseAuthRestService.signInWithGoogleTokens(
          uid: browserResult.uid,
          firebaseIdToken: browserResult.firebaseIdToken,
          firebaseRefreshToken: browserResult.firebaseRefreshToken,
          idToken: browserResult.idToken,
          accessToken: browserResult.accessToken,
          fallbackEmail: browserResult.email,
          fallbackDisplayName: browserResult.displayName,
          fallbackPhotoUrl: browserResult.photoUrl,
        );
        await _completeSignIn(
          loggedInUser,
          'Google ile giriş başarılı. Hoş geldin, ${loggedInUser.fullName}!',
          updateOnline: true,
        );
        return;
      }

      // Android / Mobil Google Sign-In
      GoogleSignInAccount? googleUser;
      try {
        GoogleSignIn googleSignIn = GoogleSignIn(
          scopes: ['email'],
          serverClientId:
              '654170735883-kfvsejoqbhbrgtqjsfo69sid284ggjv5.apps.googleusercontent.com',
        );
        try {
          await googleSignIn.signOut();
        } catch (_) {}
        googleUser = await googleSignIn.signIn();
      } catch (e1) {
        debugPrint(
            'GoogleSignIn serverClientId hatası: $e1, standart yapı deneniyor...');
        try {
          final googleSignIn = GoogleSignIn(scopes: ['email']);
          try {
            await googleSignIn.signOut();
          } catch (_) {}
          googleUser = await googleSignIn.signIn();
        } catch (e2) {
          debugPrint(
              'Standart GoogleSignIn hatası: $e2, Firebase Provider fallback deneniyor...');
          try {
            final userCred = await FirebaseAuth.instance
                .signInWithProvider(GoogleAuthProvider());
            if (userCred.user != null) {
              await _handleFirebaseGoogleUser(userCred.user!);
              return;
            }
          } catch (e3) {
            debugPrint('Firebase Auth Provider hatası: $e3');
            rethrow;
          }
        }
      }

      if (googleUser == null) {
        if (mounted) setState(() => _isLoading = false);
        return;
      }

      final email = googleUser.email;
      final displayName = googleUser.displayName ?? email.split('@')[0];
      final photoUrl = googleUser.photoUrl;

      // 1. Firebase Auth Credential oluşturmayı dene
      UserCredential? userCred;
      try {
        final GoogleSignInAuthentication googleAuth =
            await googleUser.authentication;
        if (googleAuth.idToken != null || googleAuth.accessToken != null) {
          final credential = GoogleAuthProvider.credential(
            accessToken: googleAuth.accessToken,
            idToken: googleAuth.idToken,
          );
          userCred =
              await FirebaseAuth.instance.signInWithCredential(credential);
        }
      } catch (fbAuthErr) {
        debugPrint(
            'Firebase Auth Credential uyarısı, provider fallback deneniyor: $fbAuthErr');
        try {
          userCred = await FirebaseAuth.instance
              .signInWithProvider(GoogleAuthProvider());
        } catch (providerErr) {
          debugPrint('Firebase Provider fallback hatası: $providerErr');
          rethrow;
        }
      }

      final fbUser = userCred?.user;
      if (fbUser == null) {
        _showErrorSnackBar(
            'Google oturumu Firebase ile doğrulanamadı. Lütfen tekrar deneyin.');
        if (mounted) setState(() => _isLoading = false);
        return;
      }

      final uid = fbUser.uid;

      final existing = await FirestoreService.getUserByUid(uid);
      if (existing == null) {
        await FirestoreService.createUser(
          uid: uid,
          username: displayName.replaceAll(' ', '_').toLowerCase(),
          email: email,
          profileImageUrl: photoUrl,
        );
      }

      final loggedInUser = GhostUserModel(
        uid: uid,
        username: existing?['username'] as String? ??
            displayName.replaceAll(' ', '_').toLowerCase(),
        fullName: existing?['fullName'] as String? ?? displayName,
        email: email,
        profileImageUrl: photoUrl ?? existing?['profileImageUrl'] as String?,
        isOnline: true,
      );

      await _completeSignIn(
        loggedInUser,
        'Google ile giriş başarılı. Hoş geldin, ${loggedInUser.fullName}!',
        updateOnline: true,
      );
    } on FirebaseAuthException catch (e) {
      _showErrorSnackBar(_authErrorToTurkish(e.code));
    } catch (e) {
      final errStr = e.toString();
      debugPrint('Google giriş hatası: $errStr');
      if (errStr.contains('10') ||
          errStr.contains('12500') ||
          errStr.contains('DEVELOPER_ERROR')) {
        _showErrorSnackBar(
            'Google girişi şu anda doğrulanamadı (Google Play Hizmetleri SHA-1 kontrolü). E-posta ve şifre ile giriş yapabilirsiniz.');
      } else {
        _showErrorSnackBar('Google girişi hatası: $e');
      }
    } finally {
      if (mounted) setState(() => _isLoading = false);
    }
  }

  Future<void> _handleFirebaseGoogleUser(User fbUser) async {
    final email = fbUser.email ?? '${fbUser.uid}@gmail.com';
    final displayName = fbUser.displayName ?? email.split('@')[0];
    final photoUrl = fbUser.photoURL;

    final existing = await FirestoreService.getUserByUid(fbUser.uid);
    if (existing == null) {
      await FirestoreService.createUser(
        uid: fbUser.uid,
        username: displayName.replaceAll(' ', '_').toLowerCase(),
        email: email,
        profileImageUrl: photoUrl,
      );
    }

    final loggedInUser = GhostUserModel(
      uid: fbUser.uid,
      username: existing?['username'] as String? ??
          displayName.replaceAll(' ', '_').toLowerCase(),
      fullName: existing?['fullName'] as String? ?? displayName,
      email: email,
      profileImageUrl: photoUrl ?? existing?['profileImageUrl'] as String?,
      isOnline: true,
    );

    await _completeSignIn(
      loggedInUser,
      'Google ile giriş başarılı. Hoş geldin, ${loggedInUser.fullName}!',
      updateOnline: true,
    );
  }

  // ---------------------------------------------------------------
  // TELEFON İLE GİRİŞ - SMS GÖNDERİMİ
  // ---------------------------------------------------------------
  Future<void> _sendSmsCode() async {
    if (_isLoading) return;
    final rawPhone = _phoneController.text.trim();
    if (rawPhone.isEmpty || rawPhone.length < 7) {
      _showErrorSnackBar(
          'Geçerli bir telefon numarası girin (Örn: 0555 123 4567)');
      return;
    }

    // Uluslararası E.164 standardına otomatik çevir (+90...)
    String formattedPhone = rawPhone.replaceAll(RegExp(r'[\s\-\(\)]'), '');
    if (formattedPhone.startsWith('00')) {
      formattedPhone = '+${formattedPhone.substring(2)}';
    } else if (formattedPhone.startsWith('0')) {
      formattedPhone = '+90${formattedPhone.substring(1)}';
    } else if (!formattedPhone.startsWith('+')) {
      formattedPhone = '+90$formattedPhone';
    }

    if (!kIsWeb && (Platform.isLinux || Platform.isWindows)) {
      _showErrorSnackBar(
          'SMS doğrulaması mobil platformlar (Android ve iOS) için optimize edilmiştir. Masaüstünde e-posta ile giriş yapabilirsiniz.');
      return;
    }

    _startLoading(_LoginAction.sms);

    try {
      await FirebaseAuth.instance.verifyPhoneNumber(
        phoneNumber: formattedPhone,
        verificationCompleted: (PhoneAuthCredential credential) async {
          final userCred =
              await FirebaseAuth.instance.signInWithCredential(credential);
          if (userCred.user != null) {
            await _onPhoneUserSuccess(userCred.user!);
          }
        },
        verificationFailed: (FirebaseAuthException e) {
          _showErrorSnackBar(_authErrorToTurkish(e.code));
          if (mounted) setState(() => _isLoading = false);
        },
        codeSent: (String verId, int? resendToken) {
          if (!mounted) return;
          setState(() {
            _verificationId = verId;
            _smsSent = true;
            _isLoading = false;
          });
          _showSuccessSnackBar('SMS doğrulama kodu gönderildi.');
        },
        codeAutoRetrievalTimeout: (String verId) {
          _verificationId = verId;
        },
      );
    } catch (e) {
      _showErrorSnackBar('SMS gönderim hatası: $e');
      if (mounted) setState(() => _isLoading = false);
    }
  }

  // ---------------------------------------------------------------
  // SMS KODUNU DOĞRULA
  // ---------------------------------------------------------------
  Future<void> _verifySmsCode() async {
    if (_isLoading) return;
    if (_verificationId == null || _smsController.text.trim().isEmpty) {
      _showErrorSnackBar('Lütfen SMS kodunu girin.');
      return;
    }
    // M-1: SMS kodu 6 haneli olmalı
    if (_smsController.text.trim().length != 6) {
      _showErrorSnackBar('SMS kodu 6 haneli olmalıdır.');
      return;
    }
    _startLoading(_LoginAction.verify);
    try {
      final credential = PhoneAuthProvider.credential(
        verificationId: _verificationId!,
        smsCode: _smsController.text.trim(),
      );
      final userCred =
          await FirebaseAuth.instance.signInWithCredential(credential);
      if (userCred.user != null) {
        await _onPhoneUserSuccess(userCred.user!);
      }
    } on FirebaseAuthException catch (e) {
      _showErrorSnackBar(_authErrorToTurkish(e.code));
    } catch (e) {
      _showErrorSnackBar('Doğrulama hatası: $e');
    } finally {
      if (mounted) setState(() => _isLoading = false);
    }
  }

  Future<void> _onPhoneUserSuccess(User fbUser) async {
    final existing = await FirestoreService.getUserByUid(fbUser.uid);
    final username =
        existing?['username'] ?? 'ghost_${fbUser.uid.substring(0, 6)}';
    final fullName = existing?['fullName'] ?? 'Telefon Kullanıcısı';
    final email = existing?['email'] ??
        fbUser.email ??
        '${fbUser.phoneNumber ?? fbUser.uid}@ghostchat.im';
    final profileImageUrl = existing?['profileImageUrl'] ?? fbUser.photoURL;

    if (existing == null) {
      await FirestoreService.createUser(
        uid: fbUser.uid,
        username: username,
        email: email,
        fullName: fullName,
        profileImageUrl: profileImageUrl,
      );
    }

    final model = GhostUserModel(
      uid: fbUser.uid,
      username: username,
      fullName: fullName,
      email: email,
      profileImageUrl: profileImageUrl,
      isOnline: true,
    );

    await _completeSignIn(
      model,
      'Telefon doğrulaması başarılı. Hoş geldin!',
      updateOnline: true,
    );
  }

  /// MFA aktifse önce [MfaVerifyPage] doğrulamasını zorunlu kılar,
  /// doğrulama tamamlandıktan sonra kullanıcı oturumunu açar.
  Future<void> _completeSignIn(
    GhostUserModel user,
    String successMessage, {
    bool updateOnline = false,
  }) async {
    final mfaEnabled = await MfaService.instance.isMfaEnabled(user.uid);
    if (!mounted) return;

    if (mfaEnabled) {
      var verified = false;
      await Navigator.of(context).push(
        MaterialPageRoute(
          builder: (ctx) => MfaVerifyPage(
            uid: user.uid,
            onSuccess: () {
              verified = true;
              Navigator.of(ctx).pop();
            },
          ),
        ),
      );
      if (!verified) {
        try {
          await FirebaseAuth.instance.signOut();
        } catch (_) {}
        if (mounted) {
          _showErrorSnackBar(
              'İki faktörlü doğrulama tamamlanmadığı için giriş iptal edildi.');
        }
        return;
      }
    }

    AppDataService.instance.setCurrentUser(user);
    if (updateOnline) {
      await FirestoreService.updateOnlineStatus(true);
    }
    if (!mounted) return;
    _showSuccessSnackBar(successMessage);
    _goToHome();
  }

  void _goToHome() {
    Future.delayed(const Duration(milliseconds: 400), () {
      if (mounted) {
        openAuthenticatedHome(context);
      }
    });
  }

  String _authErrorToTurkish(String code) {
    switch (code) {
      case 'user-not-found':
        return 'Bu e-posta ile kayıtlı hesap bulunamadı.';
      case 'wrong-password':
        return 'Şifre hatalı. Lütfen tekrar deneyin.';
      case 'invalid-email':
        return 'Geçersiz e-posta formatı.';
      case 'user-disabled':
        return 'Bu hesap devre dışı bırakılmış.';
      case 'too-many-requests':
        return 'Çok fazla deneme yaptınız. Lütfen bekleyin.';
      case 'email-already-in-use':
        return 'Bu e-posta adresi zaten kullanımda.';
      case 'network-request-failed':
        return 'İnternet bağlantısı yok. Masaüstü moduna geçiliyor...';
      case 'invalid-verification-code':
        return 'Hatalı SMS kodu. Lütfen kontrol edin.';
      case 'invalid-phone-number':
        return 'Geçersiz telefon numarası. Örn: +905XXXXXXXXX şeklinde girin.';
      case 'missing-client-identifier':
      case 'app-not-authorized':
        return 'Uygulama doğrulaması başarısız ($code). Güncel APK ile tekrar deneyin.';
      case 'billing-not-enabled':
      case 'quota-exceeded':
        return 'Firebase SMS kotası/faturalandırma limiti aşıldı ($code).';
      case 'session-expired':
        return 'SMS doğrulama kodunun süresi doldu. Yeni kod isteyin.';
      default:
        return 'Bir hata oluştu ($code). Lütfen tekrar deneyin.';
    }
  }

  void _showErrorSnackBar(String message) {
    if (!mounted) return;
    showGhostToast(context, message,
        type: GhostToastType.error, duration: const Duration(seconds: 5));
  }

  void _showSuccessSnackBar(String message) {
    if (!mounted) return;
    showGhostToast(context, message, type: GhostToastType.success);
  }

  // ŞİFREMİ UNUTTUM
  Future<void> _sendPasswordResetEmail() async {
    final email = _emailController.text.trim();
    if (email.isEmpty || !email.contains('@')) {
      _showErrorSnackBar('Şifre sıfırlama için önce e-posta adresini girin.');
      return;
    }
    try {
      await FirebaseAuthRestService.sendPasswordResetEmail(email: email);
      _showSuccessSnackBar(
          'Şifre sıfırlama bağlantısı $email adresine gönderildi.');
    } catch (e) {
      _showErrorSnackBar(e.toString().replaceAll('Exception: ', ''));
    }
  }

  // HIZLI MASAÜSTÜ GİRİŞİ (SIFIR YAPILANDIRMA)
  void _quickDesktopLogin() {
    if (kDebugMode) {
      if (_isLoading) return;
      final user = GhostUserModel(
        uid: 'desktop_user_${DateTime.now().millisecondsSinceEpoch % 100000}',
        username: 'hayalet_user',
        fullName: 'Hayalet Kullanıcı',
        email: 'hayalet@ghostchat.desktop',
        bio: 'GHOST CHAT Masaüstü kullanıcısı 👻',
        isOnline: true,
      );
      AppDataService.instance.setCurrentUser(user);
      _showSuccessSnackBar('Masaüstü modunda giriş yapıldı.');
      _goToHome();
    }
  }

  // ---------------------------------------------------------------
  // BUILD
  // ---------------------------------------------------------------
  @override
  Widget build(BuildContext context) {
    return GhostAuthLayout(
      title: 'Tekrar hoş geldin',
      subtitle: 'Hesabına giriş yap ve sohbetlerine kaldığın yerden devam et.',
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          _MethodSwitch(
            index: _method,
            enabled: !_isLoading,
            onChanged: (i) => setState(() => _method = i),
          ),
          const SizedBox(height: AppSpacing.xl),
          AnimatedSize(
            duration: const Duration(milliseconds: 200),
            curve: Curves.easeOutCubic,
            alignment: Alignment.topCenter,
            child: AnimatedSwitcher(
              duration: const Duration(milliseconds: 180),
              child: KeyedSubtree(
                key: ValueKey('method_${_method}_$_smsSent'),
                child: _method == 0 ? _buildEmailTab() : _buildPhoneTab(),
              ),
            ),
          ),
          const SizedBox(height: AppSpacing.xl),
          const _OrDivider(),
          const SizedBox(height: AppSpacing.xl),
          _GoogleButton(
            loading: _busy(_LoginAction.google),
            onPressed: _isLoading ? null : _signInWithGoogle,
          ),
          const SizedBox(height: AppSpacing.sm),
          if (kDebugMode)
            GhostButton.ghost(
              label: 'Hızlı giriş (masaüstü modu)',
              icon: Icons.bolt_rounded,
              expand: true,
              onPressed: _isLoading ? null : _quickDesktopLogin,
            ),
          const SizedBox(height: AppSpacing.xl),
          _FooterLink(
            prompt: 'Hesabın yok mu?',
            action: 'Kayıt ol',
            onTap: _isLoading
                ? null
                : () => Navigator.push(
                      context,
                      MaterialPageRoute(
                          builder: (context) => const RegisterPage()),
                    ),
          ),
        ],
      ),
    );
  }

  // E-POSTA SEKMESİ
  Widget _buildEmailTab() {
    return Form(
      key: _formKey,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          GhostTextField(
            controller: _emailController,
            label: 'Kullanıcı adı veya e-posta',
            hint: 'hayalet_99 ya da ornek@mail.com',
            prefixIcon: Icons.person_outline_rounded,
            keyboardType: TextInputType.emailAddress,
            textInputAction: TextInputAction.next,
            enabled: !_isLoading,
            onSubmitted: (_) => _passwordFocus.requestFocus(),
            validator: (val) {
              if (val == null || val.trim().isEmpty) {
                return 'Kullanıcı adı veya e-posta girin';
              }
              if (val.trim().length < 3) {
                return 'En az 3 karakter girin';
              }
              return null;
            },
          ),
          const SizedBox(height: AppSpacing.lg),
          GhostTextField(
            controller: _passwordController,
            focusNode: _passwordFocus,
            label: 'Şifre',
            hint: 'Şifreni gir',
            prefixIcon: Icons.lock_outline_rounded,
            obscure: !_isPasswordVisible,
            textInputAction: TextInputAction.done,
            enabled: !_isLoading,
            onSubmitted: (_) => _signInWithEmail(),
            suffix: _PasswordToggle(
              visible: _isPasswordVisible,
              onPressed: () =>
                  setState(() => _isPasswordVisible = !_isPasswordVisible),
            ),
            validator: (val) {
              if (val == null || val.isEmpty) return 'Şifre gerekli';
              return null;
            },
          ),
          const SizedBox(height: AppSpacing.sm),
          Align(
            alignment: Alignment.centerRight,
            child: _TextLink(
              label: 'Şifremi unuttum',
              onTap: _isLoading ? null : _sendPasswordResetEmail,
            ),
          ),
          const SizedBox(height: AppSpacing.lg),
          GhostButton(
            label: 'Giriş yap',
            icon: Icons.arrow_forward_rounded,
            expand: true,
            loading: _busy(_LoginAction.email),
            onPressed: _isLoading ? null : _signInWithEmail,
          ),
        ],
      ),
    );
  }

  // TELEFON SEKMESİ
  Widget _buildPhoneTab() {
    if (_smsSent) {
      return Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          const _InfoBanner(
            icon: Icons.sms_outlined,
            color: AppColors.successColor,
            text:
                'Doğrulama kodu gönderildi. Telefonuna gelen 6 haneli kodu gir.',
          ),
          const SizedBox(height: AppSpacing.lg),
          TextField(
            controller: _smsController,
            keyboardType: TextInputType.number,
            maxLength: 6,
            autofocus: true,
            enabled: !_isLoading,
            textAlign: TextAlign.center,
            textInputAction: TextInputAction.done,
            onSubmitted: (_) => _verifySmsCode(),
            cursorColor: AppColors.accent,
            style: TextStyle(
              color: AppColors.textPrimary,
              fontSize: 22,
              fontWeight: FontWeight.w600,
              letterSpacing: 10,
            ),
            decoration: InputDecoration(
              hintText: '••••••',
              hintStyle: TextStyle(
                  color: AppColors.textMuted, letterSpacing: 10, fontSize: 22),
              counterText: '',
            ),
          ),
          const SizedBox(height: AppSpacing.lg),
          GhostButton(
            label: 'Kodu doğrula ve giriş yap',
            icon: Icons.verified_outlined,
            expand: true,
            loading: _busy(_LoginAction.verify),
            onPressed: _isLoading ? null : _verifySmsCode,
          ),
          const SizedBox(height: AppSpacing.sm),
          GhostButton.ghost(
            label: 'Numarayı değiştir',
            icon: Icons.arrow_back_rounded,
            expand: true,
            onPressed:
                _isLoading ? null : () => setState(() => _smsSent = false),
          ),
        ],
      );
    }

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        GhostTextField(
          controller: _phoneController,
          label: 'Telefon numarası',
          hint: '+90 5XX XXX XX XX',
          prefixIcon: Icons.phone_outlined,
          keyboardType: TextInputType.phone,
          textInputAction: TextInputAction.send,
          enabled: !_isLoading,
          onSubmitted: (_) => _sendSmsCode(),
        ),
        const SizedBox(height: AppSpacing.sm),
        Padding(
          padding: const EdgeInsets.only(left: 2),
          child: Text(
            'Uluslararası formatta gir. Örn: +90 505 123 45 67',
            style: TextStyle(color: AppColors.textMuted, fontSize: 12.5),
          ),
        ),
        const SizedBox(height: AppSpacing.xl),
        GhostButton(
          label: 'SMS kodu gönder',
          icon: Icons.send_rounded,
          expand: true,
          loading: _busy(_LoginAction.sms),
          onPressed: _isLoading ? null : _sendSmsCode,
        ),
      ],
    );
  }
}

// =====================================================================
// ORTAK KİMLİK DOĞRULAMA DÜZENİ (giriş ve kayıt ekranları)
// =====================================================================

/// Giriş / kayıt ekranları için duyarlı düzen.
///
/// Geniş ekranlarda (>= 900px) solda marka paneli, sağda form; dar
/// ekranlarda tek sütun, ortalanmış ve kaydırılabilir form gösterir.
class GhostAuthLayout extends StatelessWidget {
  final String title;
  final String? subtitle;
  final Widget child;
  final VoidCallback? onBack;

  const GhostAuthLayout({
    super.key,
    required this.title,
    this.subtitle,
    required this.child,
    this.onBack,
  });

  static const double wideBreakpoint = 900;

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: AppColors.background,
      body: LayoutBuilder(
        builder: (context, constraints) {
          final wide = constraints.maxWidth >= wideBreakpoint;
          final form = _AuthFormArea(
            title: title,
            subtitle: subtitle,
            onBack: onBack,
            wide: wide,
            child: child,
          );
          if (!wide) return SafeArea(child: form);
          final panelWidth = (constraints.maxWidth * 0.42).clamp(380.0, 560.0);
          return Row(
            children: [
              SizedBox(width: panelWidth, child: const _BrandPanel()),
              Expanded(child: SafeArea(child: form)),
            ],
          );
        },
      ),
    );
  }
}

String _editionLabel() {
  if (!kIsWeb && (Platform.isAndroid || Platform.isIOS)) return 'Mobil sürüm';
  if (kIsWeb) return 'Web sürümü';
  return 'Masaüstü sürümü';
}

class _AuthFormArea extends StatelessWidget {
  final String title;
  final String? subtitle;
  final Widget child;
  final VoidCallback? onBack;
  final bool wide;

  const _AuthFormArea({
    required this.title,
    required this.subtitle,
    required this.child,
    required this.onBack,
    required this.wide,
  });

  @override
  Widget build(BuildContext context) {
    final align = wide ? CrossAxisAlignment.start : CrossAxisAlignment.center;
    final textAlign = wide ? TextAlign.start : TextAlign.center;

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        if (onBack != null)
          Padding(
            padding: const EdgeInsets.fromLTRB(12, 12, 12, 0),
            child: Align(
              alignment: Alignment.centerLeft,
              child: GhostIconButton(
                icon: Icons.arrow_back_rounded,
                tooltip: 'Geri',
                onPressed: onBack,
              ),
            ),
          ),
        Expanded(
          child: LayoutBuilder(
            builder: (context, constraints) {
              final pad = EdgeInsets.symmetric(
                horizontal: AppSpacing.xl,
                vertical: wide ? 32 : 20,
              );
              final minHeight =
                  (constraints.maxHeight - pad.vertical).clamp(0.0, 10000.0);
              return SingleChildScrollView(
              keyboardDismissBehavior: ScrollViewKeyboardDismissBehavior.onDrag,
              padding: pad,
              child: Align(
                alignment: Alignment.topCenter,
                child: ConstrainedBox(
                constraints: BoxConstraints(
                  maxWidth: 400,
                  minHeight: minHeight,
                ),
                child: Column(
                  mainAxisAlignment: MainAxisAlignment.center,
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    if (!wide) ...[
                      const Center(
                          child: GhostLogo(
                              size: 56, showText: false, glow: false)),
                      const SizedBox(height: AppSpacing.md),
                      Text(
                        'GHOST CHAT',
                        textAlign: TextAlign.center,
                        style: TextStyle(
                          color: AppColors.textSecondary,
                          fontSize: 12,
                          fontWeight: FontWeight.w700,
                          letterSpacing: 1.6,
                        ),
                      ),
                      const SizedBox(height: AppSpacing.lg),
                    ],
                    Column(
                      crossAxisAlignment: align,
                      children: [
                        Text(
                          AppL10n.of(context).s(title),
                          textAlign: textAlign,
                          style: TextStyle(
                            color: AppColors.textPrimary,
                            fontSize: 26,
                            fontWeight: FontWeight.w700,
                            letterSpacing: -0.5,
                            height: 1.2,
                          ),
                        ),
                        if (subtitle != null) ...[
                          const SizedBox(height: AppSpacing.sm),
                          Text(
                            AppL10n.of(context).s(subtitle!),
                            textAlign: textAlign,
                            style: TextStyle(
                              color: AppColors.textSecondary,
                              fontSize: 14.5,
                              height: 1.5,
                            ),
                          ),
                        ],
                      ],
                    ),
                    const SizedBox(height: AppSpacing.lg),
                    if (wide)
                      GhostCard(
                        padding: const EdgeInsets.all(24),
                        child: child,
                      )
                    else
                      child,
                  ],
                ),
              ),
              ),
            );
            },
          ),
        ),
      ],
    );
  }
}

class _BrandPanel extends StatelessWidget {
  const _BrandPanel();

  @override
  Widget build(BuildContext context) {
    return Container(
      decoration: BoxDecoration(
        color: AppColors.surface,
        gradient: LinearGradient(
          colors: [
            AppColors.accent.withOpacity(0.12),
            AppColors.surface,
          ],
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
        ),
        border: Border(right: BorderSide(color: AppColors.border)),
      ),
      child: SafeArea(
        right: false,
        child: LayoutBuilder(
          builder: (context, constraints) => SingleChildScrollView(
            padding: const EdgeInsets.symmetric(horizontal: 40, vertical: 32),
            child: ConstrainedBox(
              constraints: BoxConstraints(
                minHeight: (constraints.maxHeight - 64).clamp(0, 10000),
              ),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                mainAxisAlignment: MainAxisAlignment.center,
                children: [
                  Row(
                    children: [
                      const GhostLogo(size: 36, showText: false, glow: false),
                      const SizedBox(width: AppSpacing.md),
                      Text(
                        'GHOST CHAT',
                        style: TextStyle(
                          color: AppColors.textPrimary,
                          fontSize: 15,
                          fontWeight: FontWeight.w800,
                          letterSpacing: 1.3,
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 36),
                  Text(
                    AppL10n.of(context).s('Güvenli iletişim, sade arayüz.'),
                    style: TextStyle(
                      color: AppColors.textPrimary,
                      fontSize: 28,
                      fontWeight: FontWeight.w800,
                      letterSpacing: -0.6,
                      height: 1.2,
                    ),
                  ),
                  const SizedBox(height: AppSpacing.md),
                  Text(
                    AppL10n.of(context).s(
                        'Şifreli mesajlaşma, sesli aramalar ve topluluk sunucuları tek uygulamada.'),
                    style: TextStyle(
                      color: AppColors.textSecondary,
                      fontSize: 14.5,
                      height: 1.5,
                    ),
                  ),
                  const SizedBox(height: 28),
                  const _FeatureRow(
                    icon: Icons.lock_outline_rounded,
                    title: 'Uçtan uca şifreleme',
                    text: 'Mesajlar ve aramalar yalnızca cihazlar arasında çözülür.',
                  ),
                  const SizedBox(height: AppSpacing.lg),
                  const _FeatureRow(
                    icon: Icons.shield_outlined,
                    title: 'Bağlantı koruması',
                    text:
                        'Oltalama bağlantıları ve sahte dosya uzantıları otomatik engellenir.',
                  ),
                  const SizedBox(height: AppSpacing.lg),
                  const _FeatureRow(
                    icon: Icons.forum_outlined,
                    title: 'Topluluk sunucuları',
                    text: 'Kanallar oluştur, ses odasına katıl ve ekibinle kal.',
                  ),
                  const SizedBox(height: 36),
                  Row(
                    children: [
                      GhostChip(
                          label: _editionLabel(), icon: Icons.devices_rounded),
                      const SizedBox(width: AppSpacing.md),
                      Text(
                        '© GHOSTECH',
                        style: TextStyle(
                            color: AppColors.textMuted, fontSize: 12.5),
                      ),
                    ],
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}

class _FeatureRow extends StatelessWidget {
  final IconData icon;
  final String title;
  final String text;
  const _FeatureRow(
      {required this.icon, required this.title, required this.text});

  @override
  Widget build(BuildContext context) {
    return Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Container(
          width: 36,
          height: 36,
          decoration: BoxDecoration(
            color: AppColors.accentSoft,
            borderRadius: BorderRadius.circular(AppRadius.sm),
          ),
          child: Icon(icon, size: 18, color: AppColors.accent),
        ),
        const SizedBox(width: AppSpacing.lg),
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                AppL10n.of(context).s(title),
                style: TextStyle(
                  color: AppColors.textPrimary,
                  fontSize: 14.5,
                  fontWeight: FontWeight.w600,
                ),
              ),
              const SizedBox(height: 3),
              Text(
                AppL10n.of(context).s(text),
                style: TextStyle(
                    color: AppColors.textSecondary,
                    fontSize: 13.5,
                    height: 1.45),
              ),
            ],
          ),
        ),
      ],
    );
  }
}

// =====================================================================
// KÜÇÜK YARDIMCI BİLEŞENLER
// =====================================================================

/// E-posta / Telefon segment seçici.
class _MethodSwitch extends StatelessWidget {
  final int index;
  final bool enabled;
  final ValueChanged<int> onChanged;

  const _MethodSwitch(
      {required this.index, required this.enabled, required this.onChanged});

  @override
  Widget build(BuildContext context) {
    Widget item(int i, IconData icon, String label) {
      final selected = index == i;
      return Expanded(
        child: Material(
          color: selected ? AppColors.surfaceHover : Colors.transparent,
          borderRadius: BorderRadius.circular(AppRadius.sm),
          clipBehavior: Clip.antiAlias,
          child: InkWell(
            onTap: enabled && !selected ? () => onChanged(i) : null,
            child: SizedBox(
              height: 36,
              child: Row(
                mainAxisAlignment: MainAxisAlignment.center,
                children: [
                  Icon(icon,
                      size: 16,
                      color: selected
                          ? AppColors.textPrimary
                          : AppColors.textMuted),
                  const SizedBox(width: 6),
                  Text(
                    label,
                    style: TextStyle(
                      color: selected
                          ? AppColors.textPrimary
                          : AppColors.textSecondary,
                      fontSize: 13.5,
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                ],
              ),
            ),
          ),
        ),
      );
    }

    return Container(
      padding: const EdgeInsets.all(4),
      decoration: BoxDecoration(
        color: AppColors.surface,
        borderRadius: BorderRadius.circular(AppRadius.md),
        border: Border.all(color: AppColors.border),
      ),
      child: Row(
        children: [
          item(0, Icons.mail_outline_rounded, 'E-posta'),
          const SizedBox(width: 4),
          item(1, Icons.phone_iphone_rounded, 'Telefon'),
        ],
      ),
    );
  }
}

/// Şifre görünürlüğü düğmesi.
class _PasswordToggle extends StatelessWidget {
  final bool visible;
  final VoidCallback onPressed;
  const _PasswordToggle({required this.visible, required this.onPressed});

  @override
  Widget build(BuildContext context) {
    return IconButton(
      tooltip: visible ? 'Şifreyi gizle' : 'Şifreyi göster',
      icon: Icon(
        visible ? Icons.visibility_off_outlined : Icons.visibility_outlined,
        size: 20,
      ),
      onPressed: onPressed,
    );
  }
}

class _OrDivider extends StatelessWidget {
  const _OrDivider();

  @override
  Widget build(BuildContext context) {
    return Row(
      children: [
        Expanded(child: Divider(color: AppColors.border, height: 1)),
        Padding(
          padding: const EdgeInsets.symmetric(horizontal: AppSpacing.md),
          child: Text(
            'veya',
            style: TextStyle(color: AppColors.textMuted, fontSize: 12.5),
          ),
        ),
        Expanded(child: Divider(color: AppColors.border, height: 1)),
      ],
    );
  }
}

class _GoogleButton extends StatelessWidget {
  final VoidCallback? onPressed;
  final bool loading;
  const _GoogleButton({required this.onPressed, required this.loading});

  @override
  Widget build(BuildContext context) {
    final disabled = onPressed == null;
    return Opacity(
      opacity: disabled && !loading ? 0.5 : 1,
      child: SizedBox(
        height: 46,
        child: Material(
          color: AppColors.surfaceAlt,
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(AppRadius.md),
            side: BorderSide(color: AppColors.border),
          ),
          clipBehavior: Clip.antiAlias,
          child: InkWell(
            onTap: onPressed,
            child: Row(
              mainAxisAlignment: MainAxisAlignment.center,
              children: [
                if (loading)
                  SizedBox(
                    width: 18,
                    height: 18,
                    child: CircularProgressIndicator(
                        strokeWidth: 2, color: AppColors.textPrimary),
                  )
                else
                  Container(
                    width: 20,
                    height: 20,
                    alignment: Alignment.center,
                    decoration: const BoxDecoration(
                        color: Colors.white, shape: BoxShape.circle),
                    child: const Text(
                      'G',
                      style: TextStyle(
                        color: Color(0xFF4285F4),
                        fontWeight: FontWeight.w800,
                        fontSize: 13,
                        height: 1,
                      ),
                    ),
                  ),
                const SizedBox(width: 10),
                Text(
                  'Google ile devam et',
                  style: TextStyle(
                    color: AppColors.textPrimary,
                    fontWeight: FontWeight.w600,
                    fontSize: 14,
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

class _InfoBanner extends StatelessWidget {
  final IconData icon;
  final Color color;
  final String text;
  const _InfoBanner(
      {required this.icon, required this.color, required this.text});

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.all(AppSpacing.md),
      decoration: BoxDecoration(
        color: color.withOpacity(0.08),
        borderRadius: BorderRadius.circular(AppRadius.md),
        border: Border.all(color: color.withOpacity(0.25)),
      ),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Icon(icon, color: color, size: 18),
          const SizedBox(width: AppSpacing.sm),
          Expanded(
            child: Text(
              text,
              style: TextStyle(
                  color: AppColors.textPrimary, fontSize: 13.5, height: 1.45),
            ),
          ),
        ],
      ),
    );
  }
}

class _TextLink extends StatelessWidget {
  final String label;
  final VoidCallback? onTap;
  const _TextLink({required this.label, this.onTap});

  @override
  Widget build(BuildContext context) {
    return MouseRegion(
      cursor:
          onTap != null ? SystemMouseCursors.click : SystemMouseCursors.basic,
      child: GestureDetector(
        onTap: onTap,
        behavior: HitTestBehavior.opaque,
        child: Padding(
          padding: const EdgeInsets.symmetric(vertical: 4, horizontal: 2),
          child: Text(
            label,
            style: TextStyle(
              color: AppColors.accent,
              fontSize: 13.5,
              fontWeight: FontWeight.w600,
            ),
          ),
        ),
      ),
    );
  }
}

/// "Hesabın yok mu? Kayıt ol" gibi alt bağlantı satırı.
class _FooterLink extends StatelessWidget {
  final String prompt;
  final String action;
  final VoidCallback? onTap;
  const _FooterLink({required this.prompt, required this.action, this.onTap});

  @override
  Widget build(BuildContext context) {
    return Wrap(
      alignment: WrapAlignment.center,
      crossAxisAlignment: WrapCrossAlignment.center,
      spacing: 4,
      runSpacing: 2,
      children: [
        Text(prompt,
            style: TextStyle(color: AppColors.textSecondary, fontSize: 14)),
        _TextLink(label: action, onTap: onTap),
      ],
    );
  }
}

/// Kayıt ekranının da kullandığı alt bağlantı satırı.
class GhostAuthFooterLink extends StatelessWidget {
  final String prompt;
  final String action;
  final VoidCallback? onTap;
  const GhostAuthFooterLink(
      {super.key, required this.prompt, required this.action, this.onTap});

  @override
  Widget build(BuildContext context) =>
      _FooterLink(prompt: prompt, action: action, onTap: onTap);
}

/// Kayıt ekranının da kullandığı şifre görünürlük düğmesi.
class GhostPasswordToggle extends StatelessWidget {
  final bool visible;
  final VoidCallback onPressed;
  const GhostPasswordToggle(
      {super.key, required this.visible, required this.onPressed});

  @override
  Widget build(BuildContext context) =>
      _PasswordToggle(visible: visible, onPressed: onPressed);
}
