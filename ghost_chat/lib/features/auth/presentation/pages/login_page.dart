import 'dart:io' show Platform;
import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:google_sign_in/google_sign_in.dart';
import '../../../../core/constants/app_colors.dart';
import '../../../../core/services/app_data_service.dart';
import '../../../../core/services/firestore_service.dart';
import '../../../../core/services/firebase_auth_rest_service.dart';
import '../../../../core/widgets/ghost_logo.dart';
import '../../../home/presentation/pages/home_page.dart';
import 'register_page.dart';

class LoginPage extends StatefulWidget {
  const LoginPage({super.key});

  @override
  State<LoginPage> createState() => _LoginPageState();
}

class _LoginPageState extends State<LoginPage>
    with SingleTickerProviderStateMixin {
  final _formKey = GlobalKey<FormState>();
  final _emailController = TextEditingController();
  final _passwordController = TextEditingController();
  final _phoneController = TextEditingController();
  final _smsController = TextEditingController();

  bool _isLoading = false;
  bool _isPasswordVisible = false;
  bool _smsSent = false;
  String? _verificationId;

  late TabController _tabController;

  @override
  void initState() {
    super.initState();
    _tabController = TabController(length: 2, vsync: this);
    _tabController.addListener(() => setState(() {}));
  }

  @override
  void dispose() {
    _emailController.dispose();
    _passwordController.dispose();
    _phoneController.dispose();
    _smsController.dispose();
    _tabController.dispose();
    super.dispose();
  }

  // ---------------------------------------------------------------
  // E-POSTA VEYA KULLANICI ADI İLE GİRİŞ
  // ---------------------------------------------------------------
  Future<void> _signInWithEmail() async {
    if (!_formKey.currentState!.validate()) return;
    setState(() => _isLoading = true);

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
          if (matched.isNotEmpty && matched['email'] != null && '${matched['email']}'.contains('@')) {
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

      AppDataService.instance.setCurrentUser(user);
      _showSuccessSnackBar('Giriş başarılı! Hoş geldin 👻');
      _goToHome();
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
  void _showSetPasswordDialog({String prefilledEmail = '', required String reason}) {
    final ctrl = TextEditingController(text: prefilledEmail);
    showDialog(
      context: context,
      builder: (ctx) => AlertDialog(
        backgroundColor: AppColors.surfaceColor,
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(20)),
        title: Row(
          children: [
            Icon(Icons.key_rounded, color: AppColors.lightNeonPurple),
            SizedBox(width: 10),
            Expanded(
              child: Text('Hesabına Şifre Tanımla',
                  style: TextStyle(color: Colors.white, fontSize: 18)),
            ),
          ],
        ),
        content: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              '$reason\n\nGoogle (Gmail) adresini gir, sana bir bağlantı gönderelim. '
              'Bağlantıdan şifreni belirle, sonra burada e-posta + şifre ile giriş yap. '
              'Telefonda Google ile giriş aynı hesapla çalışmaya devam eder.',
              style: const TextStyle(color: Colors.white70, height: 1.4),
            ),
            const SizedBox(height: 16),
            TextField(
              controller: ctrl,
              style: const TextStyle(color: Colors.white),
              keyboardType: TextInputType.emailAddress,
              decoration: const InputDecoration(
                labelText: 'Gmail adresin',
                prefixIcon: Icon(Icons.email_outlined),
              ),
            ),
          ],
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx),
            child: const Text('Vazgeç', style: TextStyle(color: Colors.white54)),
          ),
          ElevatedButton(
            style: ElevatedButton.styleFrom(
                backgroundColor: AppColors.primaryNeonPurple),
            onPressed: () async {
              final email = ctrl.text.trim();
              if (!email.contains('@')) return;
              Navigator.pop(ctx);
              try {
                await FirebaseAuthRestService.sendPasswordResetEmail(email: email);
                _emailController.text = email;
                _showSuccessSnackBar(
                    'Bağlantı $email adresine gönderildi ✉️ (Spam klasörünü de kontrol et)');
              } catch (e) {
                _showErrorSnackBar(e.toString().replaceAll('Exception: ', ''));
              }
            },
            child: const Text('Bağlantı Gönder',
                style: TextStyle(color: Colors.white)),
          ),
        ],
      ),
    );
  }

  // ---------------------------------------------------------------
  // GOOGLE İLE GİRİŞ
  // ---------------------------------------------------------------
  Future<void> _signInWithGoogle() async {
    setState(() => _isLoading = true);
    try {
      if (!kIsWeb && (Platform.isLinux || Platform.isWindows)) {
        setState(() => _isLoading = false);
        _showSetPasswordDialog(
          prefilledEmail: _emailController.text.trim(),
          reason: 'Masaüstünde Google Gmail adresinizle şifrenizi girerek veya sıfırlayarak anında tüm cihazlarınızla senkronize bağlanabilirsiniz.',
        );
        return;
      }

      // Android / Mobil Google Sign-In
      GoogleSignIn googleSignIn = GoogleSignIn(
        scopes: ['email'],
        serverClientId: '654170735883-kfvsejoqbhbrgtqjsfo69sid284ggjv5.apps.googleusercontent.com',
      );

      // Önceki yarım kalmış oturumu temizle
      try {
        await googleSignIn.signOut();
      } catch (_) {}

      GoogleSignInAccount? googleUser;
      try {
        googleUser = await googleSignIn.signIn();
      } catch (e1) {
        debugPrint('GoogleSignIn serverClientId hatası: $e1, standart yapı deneniyor...');
        try {
          googleSignIn = GoogleSignIn(scopes: ['email']);
          googleUser = await googleSignIn.signIn();
        } catch (e2) {
          debugPrint('Standart GoogleSignIn hatası: $e2');
          rethrow;
        }
      }

      if (googleUser == null) {
        setState(() => _isLoading = false);
        return;
      }

      final email = googleUser.email;
      final displayName = googleUser.displayName ?? email.split('@')[0];
      final photoUrl = googleUser.photoUrl;

      // 1. Firebase Auth Credential oluşturmayı dene
      UserCredential? userCred;
      try {
        final GoogleSignInAuthentication googleAuth = await googleUser.authentication;
        if (googleAuth.idToken != null || googleAuth.accessToken != null) {
          final credential = GoogleAuthProvider.credential(
            accessToken: googleAuth.accessToken,
            idToken: googleAuth.idToken,
          );
          userCred = await FirebaseAuth.instance.signInWithCredential(credential);
        }
      } catch (fbAuthErr) {
        debugPrint('Firebase Auth Credential uyarısı (Fallback devreye giriyor): $fbAuthErr');
      }

      // 2. Eğer Firebase credential başarılıysa onun UID'sini, değilse doğrulanmış Google ID'sini kullan
      final uid = userCred?.user?.uid ?? 'google_${googleUser.id}';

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
        username: existing?['username'] as String? ?? displayName.replaceAll(' ', '_').toLowerCase(),
        fullName: existing?['fullName'] as String? ?? displayName,
        email: email,
        profileImageUrl: photoUrl ?? existing?['profileImageUrl'] as String?,
        isOnline: true,
      );

      AppDataService.instance.setCurrentUser(loggedInUser);
      await FirestoreService.updateOnlineStatus(true);
      _showSuccessSnackBar('Google ile giriş başarılı! Hoş geldin ${loggedInUser.fullName} 🎉');
      _goToHome();
    } on FirebaseAuthException catch (e) {
      _showErrorSnackBar(_authErrorToTurkish(e.code));
    } catch (e) {
      final errStr = e.toString();
      debugPrint('Google giriş hatası: $errStr');
      if (errStr.contains('10') || errStr.contains('12500') || errStr.contains('DEVELOPER_ERROR')) {
        _showErrorSnackBar('Google Girişi Hatası (10): Firebase Console\'da SHA-1 veya Google sağlayıcısı kontrol edilmelidir. E-posta ve şifrenizle hemen giriş yapabilirsiniz.');
      } else {
        _showErrorSnackBar('Google girişi hatası: $e');
      }
    } finally {
      if (mounted) setState(() => _isLoading = false);
    }
  }

  // ---------------------------------------------------------------
  // TELEFON İLE GİRİŞ - SMS GÖNDERİMİ
  // ---------------------------------------------------------------
  Future<void> _sendSmsCode() async {
    final rawPhone = _phoneController.text.trim();
    if (rawPhone.isEmpty || rawPhone.length < 7) {
      _showErrorSnackBar('Geçerli bir telefon numarası girin (Örn: 0555 123 4567)');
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
          'SMS doğrulaması mobil platformlar (Android & iOS) için optimize edilmiştir. Masaüstünde e-posta ile anında giriş yapabilirsiniz.');
      return;
    }

    setState(() => _isLoading = true);

    try {
      await FirebaseAuth.instance.verifyPhoneNumber(
        phoneNumber: formattedPhone,
        verificationCompleted: (PhoneAuthCredential credential) async {
          final userCred = await FirebaseAuth.instance.signInWithCredential(credential);
          if (userCred.user != null) {
            await _onPhoneUserSuccess(userCred.user!);
          }
        },
        verificationFailed: (FirebaseAuthException e) {
          _showErrorSnackBar(_authErrorToTurkish(e.code));
          setState(() => _isLoading = false);
        },
        codeSent: (String verId, int? resendToken) {
          setState(() {
            _verificationId = verId;
            _smsSent = true;
            _isLoading = false;
          });
          _showSuccessSnackBar('SMS doğrulama kodu gönderildi! 📱');
        },
        codeAutoRetrievalTimeout: (String verId) {
          _verificationId = verId;
        },
      );
    } catch (e) {
      _showErrorSnackBar('SMS gönderim hatası: $e');
      setState(() => _isLoading = false);
    }
  }

  // ---------------------------------------------------------------
  // SMS KODUNU DOĞRULA
  // ---------------------------------------------------------------
  Future<void> _verifySmsCode() async {
    if (_verificationId == null || _smsController.text.trim().isEmpty) {
      _showErrorSnackBar('Lütfen SMS kodunu girin.');
      return;
    }
    setState(() => _isLoading = true);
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
    final username = existing?['username'] ?? 'ghost_${fbUser.uid.substring(0, 6)}';
    final fullName = existing?['fullName'] ?? 'Telefon Kullanıcısı';
    final email = existing?['email'] ?? fbUser.email ?? '${fbUser.phoneNumber ?? fbUser.uid}@ghostchat.im';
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

    AppDataService.instance.setCurrentUser(model);
    await FirestoreService.updateOnlineStatus(true);
    _showSuccessSnackBar('Telefon doğrulaması başarılı! 📱 Hoş geldin 👻');
    _goToHome();
  }


  // ---------------------------------------------------------------
  // EMAIL DOĞRULAMA DİALOĞU
  // ---------------------------------------------------------------
  void _showVerificationDialog(User user) {
    showDialog(
      context: context,
      barrierDismissible: false,
      builder: (ctx) => AlertDialog(
        backgroundColor: AppColors.surfaceColor,
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(20)),
        title: Row(
          children: [
            Icon(Icons.mark_email_unread_rounded,
                color: AppColors.lightNeonPurple),
            SizedBox(width: 10),
            Text('E-Posta Doğrulama',
                style: TextStyle(color: Colors.white, fontSize: 18)),
          ],
        ),
        content: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              'Hesabına giriş yapmak için önce e-posta adresini doğrulamalısın.',
              style: TextStyle(color: Colors.white.withOpacity(0.8)),
            ),
            const SizedBox(height: 10),
            Container(
              padding: const EdgeInsets.all(12),
              decoration: BoxDecoration(
                color: AppColors.darkGray,
                borderRadius: BorderRadius.circular(10),
                border: Border.all(
                    color: AppColors.primaryNeonPurple.withOpacity(0.4)),
              ),
              child: Row(
                children: [
                  Icon(Icons.email_outlined,
                      color: AppColors.lightNeonPurple, size: 16),
                  const SizedBox(width: 8),
                  Text(
                    user.email ?? '',
                    style: const TextStyle(
                        color: Colors.white70, fontWeight: FontWeight.bold),
                  ),
                ],
              ),
            ),
            const SizedBox(height: 8),
            Text(
              'Doğrulama e-postası göndermek için aşağıdaki butona basın.',
              style: TextStyle(color: AppColors.secondaryText, fontSize: 13),
            ),
          ],
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx),
            child: Text('İptal',
                style: TextStyle(color: AppColors.hintText)),
          ),
          ElevatedButton.icon(
            onPressed: () async {
              try {
                await user.sendEmailVerification();
                Navigator.pop(ctx);
                _showSuccessSnackBar(
                    'Doğrulama e-postası gönderildi! Lütfen gelen kutunu kontrol et. ✉️');
              } catch (e) {
                _showErrorSnackBar('E-posta gönderilemedi: $e');
              }
            },
            icon: const Icon(Icons.send_rounded, size: 16),
            label: const Text('Doğrulama E-Postası Gönder'),
            style: ElevatedButton.styleFrom(
              backgroundColor: AppColors.primaryNeonPurple,
              foregroundColor: Colors.white,
              shape: RoundedRectangleBorder(
                  borderRadius: BorderRadius.circular(10)),
            ),
          ),
        ],
      ),
    );
  }

  void _goToHome() {
    Future.delayed(const Duration(milliseconds: 400), () {
      if (mounted) {
        Navigator.of(context).pushReplacement(
          MaterialPageRoute(builder: (context) => const HomePage()),
        );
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
      default:
        return 'Bir hata oluştu ($code). Lütfen tekrar deneyin.';
    }
  }

  void _showErrorSnackBar(String message) {
    ScaffoldMessenger.of(context).showSnackBar(SnackBar(
      content: Text(message),
      backgroundColor: AppColors.errorColor,
      behavior: SnackBarBehavior.floating,
      margin: const EdgeInsets.all(16),
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(8)),
    ));
  }

  void _showSuccessSnackBar(String message) {
    ScaffoldMessenger.of(context).showSnackBar(SnackBar(
      content: Text(message),
      backgroundColor: AppColors.primaryNeonPurple,
      behavior: SnackBarBehavior.floating,
      margin: const EdgeInsets.all(16),
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(8)),
    ));
  }

  // ---------------------------------------------------------------
  // BUILD
  // ---------------------------------------------------------------
  @override
  Widget build(BuildContext context) {
    final osName = kIsWeb
        ? 'Web'
        : Platform.isLinux
            ? 'Linux Desktop'
            : Platform.isWindows
                ? 'Windows Desktop'
                : 'Desktop';

    return Scaffold(
      body: Container(
        decoration: BoxDecoration(gradient: AppColors.darkGradient),
        child: SafeArea(
          child: Center(
            child: SingleChildScrollView(
              padding: const EdgeInsets.all(24),
              child: ConstrainedBox(
                constraints: const BoxConstraints(maxWidth: 460),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    // Logo & Title
                    Column(
                      children: [
                        // GhostTech Spartan Logo
                        const GhostLogo(size: 110, showText: false),
                        const SizedBox(height: 10),
                        ShaderMask(
                          shaderCallback: (bounds) =>
                              AppColors.neonGradient.createShader(bounds),
                          child: const Text(
                            'GHOST CHAT',
                            style: TextStyle(
                              fontSize: 34,
                              fontWeight: FontWeight.bold,
                              letterSpacing: 2.5,
                              color: Colors.white,
                            ),
                          ),
                        ),
                        const SizedBox(height: 6),
                        Container(
                          padding: const EdgeInsets.symmetric(
                              horizontal: 10, vertical: 4),
                          decoration: BoxDecoration(
                            color: AppColors.surfaceColor,
                            borderRadius: BorderRadius.circular(12),
                            border: Border.all(
                                color: AppColors.primaryNeonPurple
                                    .withOpacity(0.4)),
                          ),
                          child: Text(
                            '⚡ Desktop Edition',
                            style: TextStyle(
                              color: AppColors.lightNeonPurple,
                              fontSize: 12,
                              fontWeight: FontWeight.w600,
                            ),
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: 32),

                    // TabBar: E-Posta / Telefon
                    Container(
                      decoration: BoxDecoration(
                        color: AppColors.surfaceColor,
                        borderRadius: BorderRadius.circular(14),
                        border: Border.all(
                            color: AppColors.lightGray.withOpacity(0.5)),
                      ),
                      child: TabBar(
                        controller: _tabController,
                        labelColor: Colors.white,
                        unselectedLabelColor: AppColors.hintText,
                        indicator: BoxDecoration(
                          gradient: AppColors.neonGradient,
                          borderRadius: BorderRadius.circular(12),
                        ),
                        indicatorSize: TabBarIndicatorSize.tab,
                        dividerColor: Colors.transparent,
                        tabs: const [
                          Tab(
                            child: Row(
                              mainAxisAlignment: MainAxisAlignment.center,
                              children: [
                                Icon(Icons.email_outlined, size: 16),
                                SizedBox(width: 6),
                                Text('E-Posta',
                                    style: TextStyle(fontWeight: FontWeight.bold)),
                              ],
                            ),
                          ),
                          Tab(
                            child: Row(
                              mainAxisAlignment: MainAxisAlignment.center,
                              children: [
                                Icon(Icons.phone_android_rounded, size: 16),
                                SizedBox(width: 6),
                                Text('Telefon',
                                    style: TextStyle(fontWeight: FontWeight.bold)),
                              ],
                            ),
                          ),
                        ],
                      ),
                    ),
                    const SizedBox(height: 20),

                    // Tab içerikleri
                    SizedBox(
                      height: _tabController.index == 0 ? 340 : 260,
                      child: TabBarView(
                        controller: _tabController,
                        children: [
                          _buildEmailTab(),
                          _buildPhoneTab(),
                        ],
                      ),
                    ),

                    const SizedBox(height: 20),

                    // Ayırıcı
                    Row(
                      children: [
                        Expanded(
                            child: Divider(color: AppColors.lightGray)),
                        Padding(
                          padding: const EdgeInsets.symmetric(horizontal: 14),
                          child: Text(
                            'veya',
                            style: TextStyle(
                                color: AppColors.hintText.withOpacity(0.7),
                                fontSize: 12),
                          ),
                        ),
                        Expanded(
                            child: Divider(color: AppColors.lightGray)),
                      ],
                    ),
                    const SizedBox(height: 16),

                    // Google ile Giriş
                    _buildGoogleSignInButton(),

                    const SizedBox(height: 10),

                    // Hızlı Masaüstü Girişi
                    _buildQuickDesktopButton(),

                    const SizedBox(height: 20),

                    // Kayıt Ol
                    Row(
                      mainAxisAlignment: MainAxisAlignment.center,
                      children: [
                        Text('Hesabın yok mu? ',
                            style: TextStyle(color: AppColors.secondaryText)),
                        GestureDetector(
                          onTap: () => Navigator.push(
                            context,
                            MaterialPageRoute(
                                builder: (context) => const RegisterPage()),
                          ),
                          child: Text(
                            'Hemen Kayıt Ol →',
                            style: TextStyle(
                              color: AppColors.lightNeonPurple,
                              fontWeight: FontWeight.bold,
                            ),
                          ),
                        ),
                      ],
                    ),
                  ],
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }

  // E-POSTA TAB
  Widget _buildEmailTab() {
    return Form(
      key: _formKey,
      child: Column(
        children: [
          TextFormField(
            controller: _emailController,
            keyboardType: TextInputType.emailAddress,
            style: TextStyle(color: AppColors.primaryText),
            decoration: const InputDecoration(
              labelText: 'Kullanıcı Adı veya E-posta',
              prefixIcon: Icon(Icons.person_outline_rounded),
            ),
            validator: (val) {
              if (val == null || val.trim().isEmpty) return 'Kullanıcı adı veya e-posta girin';
              if (val.trim().length < 3) return 'En az 3 karakter girin';
              return null;
            },
          ),
          const SizedBox(height: 14),
          TextFormField(
            controller: _passwordController,
            obscureText: !_isPasswordVisible,
            style: TextStyle(color: AppColors.primaryText),
            decoration: InputDecoration(
              labelText: 'Şifre',
              prefixIcon: const Icon(Icons.lock_outline),
              suffixIcon: IconButton(
                icon: Icon(_isPasswordVisible
                    ? Icons.visibility_off
                    : Icons.visibility),
                onPressed: () =>
                    setState(() => _isPasswordVisible = !_isPasswordVisible),
              ),
            ),
            validator: (val) {
              if (val == null || val.isEmpty) return 'Şifre gerekli';
              return null;
            },
          ),
          const SizedBox(height: 8),
          Align(
            alignment: Alignment.centerRight,
            child: GestureDetector(
              onTap: _sendPasswordResetEmail,
              child: Text(
                'Şifremi Unuttum',
                style: TextStyle(
                    color: AppColors.lightNeonPurple, fontSize: 13),
              ),
            ),
          ),
          const SizedBox(height: 16),
          SizedBox(
            width: double.infinity,
            child: Container(
              decoration: BoxDecoration(
                gradient: AppColors.neonGradient,
                borderRadius: BorderRadius.circular(13),
                boxShadow: [
                  BoxShadow(
                    color: AppColors.primaryNeonPurple.withOpacity(0.4),
                    blurRadius: 14,
                    offset: const Offset(0, 4),
                  ),
                ],
              ),
              child: ElevatedButton.icon(
                onPressed: _isLoading ? null : _signInWithEmail,
                icon: const Icon(Icons.login_rounded,
                    color: Colors.white, size: 20),
                label: _isLoading
                    ? const SizedBox(
                        height: 20,
                        width: 20,
                        child: CircularProgressIndicator(
                            strokeWidth: 2,
                            valueColor:
                                AlwaysStoppedAnimation<Color>(Colors.white)),
                      )
                    : const Text('E-Posta ile Giriş Yap',
                        style: TextStyle(
                            color: Colors.white,
                            fontSize: 16,
                            fontWeight: FontWeight.bold)),
                style: ElevatedButton.styleFrom(
                  backgroundColor: Colors.transparent,
                  shadowColor: Colors.transparent,
                  padding: const EdgeInsets.symmetric(vertical: 16),
                  shape: RoundedRectangleBorder(
                      borderRadius: BorderRadius.circular(13)),
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }

  // TELEFON TAB
  Widget _buildPhoneTab() {
    if (_smsSent) {
      return Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Container(
            padding: const EdgeInsets.all(14),
            decoration: BoxDecoration(
              color: AppColors.onlineIndicator.withOpacity(0.1),
              borderRadius: BorderRadius.circular(12),
              border: Border.all(
                  color: AppColors.onlineIndicator.withOpacity(0.4)),
            ),
            child: const Row(
              children: [
                Icon(Icons.sms_rounded, color: AppColors.onlineIndicator, size: 18),
                SizedBox(width: 8),
                Expanded(
                  child: Text(
                    'SMS kodu gönderildi! Telefonunuza gelen 6 haneli kodu girin.',
                    style: TextStyle(color: Colors.white70, fontSize: 13),
                  ),
                ),
              ],
            ),
          ),
          const SizedBox(height: 16),
          TextField(
            controller: _smsController,
            keyboardType: TextInputType.number,
            maxLength: 6,
            textAlign: TextAlign.center,
            style: const TextStyle(
                color: Colors.white, fontSize: 24, letterSpacing: 8),
            decoration: InputDecoration(
              hintText: '------',
              hintStyle: TextStyle(color: AppColors.hintText, letterSpacing: 8),
              counterText: '',
            ),
          ),
          const SizedBox(height: 16),
          Container(
            decoration: BoxDecoration(
              gradient: AppColors.neonGradient,
              borderRadius: BorderRadius.circular(13),
            ),
            child: ElevatedButton.icon(
              onPressed: _isLoading ? null : _verifySmsCode,
              icon: const Icon(Icons.verified_rounded,
                  color: Colors.white, size: 18),
              label: _isLoading
                  ? const SizedBox(
                      height: 20,
                      width: 20,
                      child: CircularProgressIndicator(
                          strokeWidth: 2,
                          valueColor:
                              AlwaysStoppedAnimation<Color>(Colors.white)))
                  : const Text('Kodu Doğrula & Giriş Yap',
                      style: TextStyle(
                          color: Colors.white, fontWeight: FontWeight.bold)),
              style: ElevatedButton.styleFrom(
                backgroundColor: Colors.transparent,
                shadowColor: Colors.transparent,
                padding: const EdgeInsets.symmetric(vertical: 15),
                shape: RoundedRectangleBorder(
                    borderRadius: BorderRadius.circular(13)),
              ),
            ),
          ),
          const SizedBox(height: 10),
          TextButton(
            onPressed: () => setState(() => _smsSent = false),
            child: Text('← Numarayı Değiştir',
                style: TextStyle(color: AppColors.hintText)),
          ),
        ],
      );
    }

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        TextField(
          controller: _phoneController,
          keyboardType: TextInputType.phone,
          style: const TextStyle(color: Colors.white),
          decoration: InputDecoration(
            labelText: 'Telefon Numarası',
            hintText: '+90 5XX XXX XX XX',
            hintStyle: TextStyle(color: AppColors.hintText),
            prefixIcon: Icon(Icons.phone_rounded),
          ),
        ),
        const SizedBox(height: 12),
        Container(
          padding: const EdgeInsets.all(10),
          decoration: BoxDecoration(
            color: AppColors.darkGray,
            borderRadius: BorderRadius.circular(10),
          ),
          child: Text(
            '📱 Uluslararası formatta girin.\nÖrn: +90 505 123 45 67',
            style: TextStyle(color: AppColors.secondaryText, fontSize: 12),
          ),
        ),
        const SizedBox(height: 16),
        Container(
          decoration: BoxDecoration(
            gradient: AppColors.neonGradient,
            borderRadius: BorderRadius.circular(13),
            boxShadow: [
              BoxShadow(
                color: AppColors.primaryNeonPurple.withOpacity(0.4),
                blurRadius: 14,
                offset: const Offset(0, 4),
              ),
            ],
          ),
          child: ElevatedButton.icon(
            onPressed: _isLoading ? null : _sendSmsCode,
            icon: const Icon(Icons.send_to_mobile_rounded,
                color: Colors.white, size: 18),
            label: _isLoading
                ? const SizedBox(
                    height: 20,
                    width: 20,
                    child: CircularProgressIndicator(
                        strokeWidth: 2,
                        valueColor:
                            AlwaysStoppedAnimation<Color>(Colors.white)))
                : const Text('SMS Kodu Gönder',
                    style: TextStyle(
                        color: Colors.white,
                        fontSize: 16,
                        fontWeight: FontWeight.bold)),
            style: ElevatedButton.styleFrom(
              backgroundColor: Colors.transparent,
              shadowColor: Colors.transparent,
              padding: const EdgeInsets.symmetric(vertical: 15),
              shape: RoundedRectangleBorder(
                  borderRadius: BorderRadius.circular(13)),
            ),
          ),
        ),
      ],
    );
  }

  // GOOGLE BUTON
  Widget _buildGoogleSignInButton() {
    return OutlinedButton(
      onPressed: _isLoading ? null : _signInWithGoogle,
      style: OutlinedButton.styleFrom(
        padding: const EdgeInsets.symmetric(vertical: 14),
        side: BorderSide(color: AppColors.lightGray.withOpacity(0.7)),
        shape:
            RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
        backgroundColor: AppColors.surfaceColor,
      ),
      child: Row(
        mainAxisAlignment: MainAxisAlignment.center,
        children: [
          // Google G logosu SVG benzeri
          Container(
            width: 24,
            height: 24,
            decoration: BoxDecoration(
              shape: BoxShape.circle,
              gradient: const LinearGradient(
                colors: [Color(0xFF4285F4), Color(0xFF34A853)],
                begin: Alignment.topLeft,
                end: Alignment.bottomRight,
              ),
            ),
            child: const Center(
              child: Text(
                'G',
                style: TextStyle(
                  color: Colors.white,
                  fontWeight: FontWeight.bold,
                  fontSize: 14,
                ),
              ),
            ),
          ),
          const SizedBox(width: 12),
          const Text(
            'Google ile Giriş Yap',
            style: TextStyle(
              color: Colors.white,
              fontWeight: FontWeight.w600,
              fontSize: 15,
            ),
          ),
        ],
      ),
    );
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
      _showSuccessSnackBar('Şifre sıfırlama bağlantısı $email adresine gönderildi! ✉️');
    } catch (e) {
      _showErrorSnackBar(e.toString().replaceAll('Exception: ', ''));
    }
  }

  // HIZLI MASAÜSTÜ GİRİŞİ (SIFIR YAPILANDIRMA)
  Widget _buildQuickDesktopButton() {
    return TextButton.icon(
      onPressed: _isLoading ? null : _quickDesktopLogin,
      icon: Icon(Icons.flash_on_rounded,
          color: AppColors.lightNeonPurple, size: 18),
      label: Text(
        '⚡ Hızlı Giriş / Masaüstü Modu (Sıfır Yapılandırma)',
        style: TextStyle(
          color: AppColors.lightNeonPurple,
          fontWeight: FontWeight.w600,
          fontSize: 13,
        ),
      ),
    );
  }

  void _quickDesktopLogin() {
    final user = GhostUserModel(
      uid: 'desktop_user_${DateTime.now().millisecondsSinceEpoch % 100000}',
      username: 'hayalet_user',
      fullName: 'Hayalet Kullanıcı',
      email: 'hayalet@ghostchat.desktop',
      bio: 'GHOST CHAT Masaüstü kullanıcısı 👻',
      isOnline: true,
    );
    AppDataService.instance.setCurrentUser(user);
    _showSuccessSnackBar('Masaüstü modunda giriş yapıldı! 👻');
    _goToHome();
  }
}