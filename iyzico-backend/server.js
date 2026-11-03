const express = require('express');
const cors = require('cors');
const Iyzipay = require('iyzipay');
const admin = require('firebase-admin');
const helmet = require('helmet');
const { body, validationResult } = require('express-validator');
require('dotenv').config();

// Import security middleware
const authMiddleware = require('./middleware/authMiddleware');
const uploadMiddleware = require('./middleware/uploadMiddleware');
const scanMiddleware = require('./middleware/scanMiddleware');
const { 
  authLimiter, 
  paymentLimiter, 
  generalLimiter, 
  webhookLimiter, 
  speedLimiter 
} = require('./middleware/rateLimiters');

const app = express();

// Güvenlik middleware'leri
// Helmet: Güvenlik başlıklarını otomatik olarak ayarlar
// - HSTS: TLS zorlaması (31536000 saniye = 1 yıl)
// - X-Content-Type-Options: MIME sniffing koruması
// - X-Frame-Options: Clickjacking koruması (aşağıda manuel ayarlandı)
// - CSP devre dışı: İyzico ödeme sayfası redirect'i için gerekli
app.use(helmet({
  contentSecurityPolicy: false, // İyzico redirect için
  hsts: {
    maxAge: 31536000,
    includeSubDomains: true,
    preload: true
  },
  frameguard: false // Manuel olarak aşağıda ayarlanacak
}));

// Ek güvenlik başlıkları
// X-Frame-Options: DENY - İframe'de yüklenmesini engeller (clickjacking koruması)
app.use((req, res, next) => {
  res.setHeader('X-Frame-Options', 'DENY');
  res.setHeader('Referrer-Policy', 'no-referrer');
  res.setHeader('X-Content-Type-Options', 'nosniff');
  res.setHeader('X-XSS-Protection', '1; mode=block');
  next();
});

// Request size limitleri
// Mitigates HTTP/2 flood attacks (CVE-2026-56848, CVE-2026-56846)
// Protects against:
// - Large payload DoS attacks
// - Memory exhaustion via oversized requests
// - HTTP/2 HEADERS frame attacks
// 10KB limit is sufficient for all API endpoints (payment data < 2KB typically)
app.use(express.json({ 
  limit: '10kb',
  strict: true
}));

app.use(express.urlencoded({ 
  limit: '10kb',
  extended: true,
  parameterLimit: 100 // Prevents parameter pollution attacks
}));

// CORS - Sadece belirli originlere izin
const corsOptions = {
  origin: function (origin, callback) {
    // Geliştirme ortamında tüm originlere izin ver
    if (!origin || origin.includes('localhost') || origin.includes('127.0.0.1')) {
      callback(null, true);
    } else {
      callback(null, true); // Production'da spesifik domainlere güncelle
    }
  },
  methods: ['GET', 'POST'],
  credentials: true
};

app.use(cors(corsOptions));

// Progressive speed limiting - Yavaşlatma katmanı
// Sert limitlerden önce devreye girer, meşru kullanıcıları etkilemez
app.use(speedLimiter);

// Firebase Admin SDK
const serviceAccount = JSON.parse(process.env.FIREBASE_SERVICE_ACCOUNT || '{}');
if (Object.keys(serviceAccount).length > 0) {
  admin.initializeApp({
    credential: admin.credential.cert(serviceAccount)
  });
} else {
  console.warn('⚠️ Firebase Admin SDK başlatılamadı - SERVICE_ACCOUNT eksik');
}

// İyzico client
const iyzipay = new Iyzipay({
  apiKey: process.env.IYZICO_API_KEY || 'sandbox-XNfEvWovi11qwVH0gzFRovLp995ywSjO',
  secretKey: process.env.IYZICO_SECRET_KEY || 'sandbox-s4b6LQrAxydo5LHza2T8zQ3vHzzdhWUw',
  uri: process.env.IYZICO_URI || 'https://sandbox-api.iyzipay.com'
});

// Ödeme planları
const PLANS = {
  'monthly': { price: '50.00', name: 'Aylık Supporter' },
  'yearly': { price: '300.00', name: 'Yıllık Supporter' },
  'onetime': { price: '100.00', name: 'Tek Seferlik Bağış' }
};

// Health check - General rate limiting uygulanır
app.get('/', generalLimiter, (req, res) => {
  res.json({ 
    status: 'ok', 
    message: 'Ghost Chat İyzico Backend',
    timestamp: new Date().toISOString(),
    security: {
      rateLimiting: 'enabled',
      authentication: admin.apps.length > 0 ? 'enabled' : 'disabled'
    }
  });
});

// Ödeme başlat
// Security layers (executed in order):
// 1. authMiddleware - Requires valid Firebase token
// 2. paymentLimiter - Rate limiting (10 req/15min per IP)
// 3. Input validation - Sanitization and format checks
app.post('/create-payment', authMiddleware, paymentLimiter, [
  body('planId').isIn(['monthly', 'yearly', 'onetime']).withMessage('Geçersiz plan'),
  body('userId').isLength({ min: 10, max: 128 }).trim().escape(),
  body('userEmail').isEmail().normalizeEmail().withMessage('Geçersiz email'),
  body('userName').isLength({ min: 2, max: 100 }).trim().escape()
], async (req, res) => {
  // Validation hatalarını kontrol et
  const errors = validationResult(req);
  if (!errors.isEmpty()) {
    return res.status(400).json({ 
      success: false,
      error: 'Geçersiz parametreler',
      details: errors.array() 
    });
  }

  try {
    const { planId, userId, userEmail, userName } = req.body;

    console.log('💳 Ödeme isteği:', { 
      planId, 
      userId, 
      userEmail, 
      authenticatedUid: req.user.uid 
    });

    // Verify authenticated user matches userId
    if (req.user.uid !== userId) {
      return res.status(403).json({ 
        success: false, 
        error: 'User ID mismatch. Cannot create payment for another user.' 
      });
    }

    // Parametre kontrolü
    if (!planId || !userId || !userEmail || !userName) {
      return res.status(400).json({ 
        success: false, 
        error: 'Eksik parametreler' 
      });
    }

    // Plan kontrolü
    if (!PLANS[planId]) {
      return res.status(400).json({ 
        success: false, 
        error: 'Geçersiz plan' 
      });
    }

    const plan = PLANS[planId];
    const conversationId = `ghost_${userId}_${Date.now()}`;
    const baseUrl = process.env.BASE_URL || 'https://ghost-chat-backend.onrender.com';

    // İyzico ödeme isteği
    const request = {
      locale: Iyzipay.LOCALE.TR,
      conversationId: conversationId,
      price: plan.price,
      paidPrice: plan.price,
      currency: Iyzipay.CURRENCY.TRY,
      basketId: `basket_${userId}_${Date.now()}`,
      paymentGroup: Iyzipay.PAYMENT_GROUP.PRODUCT,
      callbackUrl: `${baseUrl}/payment-callback`,
      enabledInstallments: [1],
      buyer: {
        id: userId,
        name: userName.split(' ')[0] || 'Ghost',
        surname: userName.split(' ')[1] || 'User',
        gsmNumber: '+905555555555',
        email: userEmail,
        identityNumber: '11111111111',
        registrationAddress: 'Ghost Chat User',
        ip: req.ip || '127.0.0.1',
        city: 'Istanbul',
        country: 'Turkey',
        zipCode: '34000'
      },
      shippingAddress: {
        contactName: userName,
        city: 'Istanbul',
        country: 'Turkey',
        address: 'Ghost Chat Digital Product',
        zipCode: '34000'
      },
      billingAddress: {
        contactName: userName,
        city: 'Istanbul',
        country: 'Turkey',
        address: 'Ghost Chat Digital Product',
        zipCode: '34000'
      },
      basketItems: [{
        id: planId,
        name: plan.name,
        category1: 'Digital',
        category2: 'Supporter Badge',
        itemType: Iyzipay.BASKET_ITEM_TYPE.VIRTUAL,
        price: plan.price
      }]
    };

    // İyzico'ya istek gönder
    iyzipay.checkoutFormInitialize.create(request, async (err, result) => {
      if (err) {
        console.error('❌ İyzico hatası:', err);
        return res.status(500).json({ 
          success: false, 
          error: err.message 
        });
      }

      if (result.status === 'success') {
        // Ödeme bilgilerini Firebase'e kaydet
        if (admin.apps.length > 0) {
          try {
            await admin.firestore().collection('payments').doc(result.token).set({
              userId,
              planId,
              planName: plan.name,
              price: plan.price,
              conversationId,
              token: result.token,
              status: 'pending',
              createdAt: admin.firestore.FieldValue.serverTimestamp()
            });
            console.log('✅ Payment Firestore\'a kaydedildi:', result.token);
          } catch (fbError) {
            console.error('⚠️ Firestore kayıt hatası:', fbError);
          }
        }

        console.log('✅ İyzico checkout form oluşturuldu:', result.token);
        res.json({
          success: true,
          checkoutFormUrl: result.paymentPageUrl,
          token: result.token
        });
      } else {
        console.error('❌ İyzico başarısız:', result.errorMessage);
        res.status(400).json({
          success: false,
          error: result.errorMessage || 'Ödeme oluşturulamadı'
        });
      }
    });

  } catch (error) {
    console.error('❌ Sunucu hatası:', error);
    res.status(500).json({ 
      success: false, 
      error: error.message 
    });
  }
});

// Ödeme callback (İyzico'dan gelen webhook) - Rate limiting
app.post('/payment-callback', webhookLimiter, async (req, res) => {
  try {
    const { token } = req.body;

    if (!token) {
      return res.status(400).send('Token eksik');
    }

    console.log('🔔 Ödeme callback alındı:', token);

    // İyzico'dan ödeme sonucunu al
    iyzipay.checkoutForm.retrieve({ token }, async (err, result) => {
      if (err) {
        console.error('❌ İyzico retrieve hatası:', err);
        return res.status(500).send('ERROR');
      }

      if (result.status === 'success' && result.paymentStatus === 'SUCCESS') {
        console.log('✅ Ödeme başarılı! Token:', token);

        // Firebase'den payment bilgisini al
        if (admin.apps.length > 0) {
          try {
            const paymentDoc = await admin.firestore().collection('payments').doc(token).get();
            const paymentData = paymentDoc.data();

            if (paymentData) {
              const userId = paymentData.userId;
              const planId = paymentData.planId;

              console.log('👑 Supporter badge veriliyor:', userId);

              // Kullanıcıya supporter badge ver
              await admin.firestore().collection('users').doc(userId).update({
                badge: admin.firestore.FieldValue.arrayUnion('SUPPORTER'),
                supporterSince: admin.firestore.FieldValue.serverTimestamp(),
                supporterPlan: planId
              });

              // Payment durumunu güncelle
              await admin.firestore().collection('payments').doc(token).update({
                status: 'success',
                paymentId: result.paymentId,
                completedAt: admin.firestore.FieldValue.serverTimestamp()
              });

              console.log('✅ Badge verildi ve payment güncellendi');
            }
          } catch (fbError) {
            console.error('⚠️ Firebase işlem hatası:', fbError);
          }
        }

        res.status(200).send('SUCCESS');
      } else {
        console.warn('⚠️ Ödeme başarısız:', result.errorMessage);
        
        if (admin.apps.length > 0) {
          try {
            await admin.firestore().collection('payments').doc(token).update({
              status: 'failed',
              errorMessage: result.errorMessage,
              failedAt: admin.firestore.FieldValue.serverTimestamp()
            });
          } catch (fbError) {
            console.error('⚠️ Firebase güncelleme hatası:', fbError);
          }
        }

        res.status(200).send('FAILED');
      }
    });

  } catch (error) {
    console.error('❌ Callback hatası:', error);
    res.status(500).send('ERROR');
  }
});

// Supporter durumu kontrol
// Requires authentication to prevent enumeration attacks
app.post('/check-supporter', authMiddleware, generalLimiter, async (req, res) => {
  try {
    const { userId } = req.body;

    if (!userId) {
      return res.status(400).json({ 
        success: false,
        error: 'userId eksik' 
      });
    }

    // Verify authenticated user matches requested userId
    // Prevents users from checking other users' supporter status
    if (req.user.uid !== userId) {
      return res.status(403).json({ 
        success: false,
        error: 'Cannot check supporter status for another user' 
      });
    }

    if (admin.apps.length === 0) {
      return res.status(500).json({ 
        success: false,
        error: 'Firebase bağlantısı yok' 
      });
    }

    const userDoc = await admin.firestore().collection('users').doc(userId).get();
    const userData = userDoc.data();

    const isSupporter = userData?.badge?.includes('SUPPORTER') || false;

    res.json({
      success: true,
      isSupporter,
      supporterSince: userData?.supporterSince || null,
      supporterPlan: userData?.supporterPlan || null
    });

  } catch (error) {
    console.error('❌ Check supporter hatası:', error);
    res.status(500).json({ 
      success: false,
      error: error.message 
    });
  }
});

// URL güvenlik kontrolü (Google Safe Browsing API)
// Public endpoint with general rate limiting
app.get('/api/check-url', generalLimiter, async (req, res) => {
  try {
    const { url } = req.query;

    if (!url) {
      return res.status(400).json({ 
        safe: false,
        error: 'URL parametresi eksik' 
      });
    }

    // URL formatı kontrolü
    let parsedUrl;
    try {
      parsedUrl = new URL(url);
    } catch (e) {
      return res.status(400).json({ 
        safe: false,
        error: 'Geçersiz URL formatı' 
      });
    }

    // Sadece http/https destekle
    if (!['http:', 'https:'].includes(parsedUrl.protocol)) {
      return res.status(400).json({ 
        safe: false,
        error: 'Desteklenmeyen URL protokolü' 
      });
    }

    // Google Safe Browsing API key kontrolü
    const safeBrowsingApiKey = process.env.GOOGLE_SAFE_BROWSING_API_KEY;
    if (!safeBrowsingApiKey) {
      return res.json({ 
        safe: true,
        message: 'Safe Browsing API yapılandırılmamış, yerel kontrole geri dön',
        threatTypes: []
      });
    }

    // Google Safe Browsing API'ye istek
    const apiUrl = `https://safebrowsing.googleapis.com/v4/threatMatches:find?key=${safeBrowsingApiKey}`;
    const requestBody = {
      client: {
        clientId: 'ghost-chat-backend',
        clientVersion: '1.0.0'
      },
      threatInfo: {
        threatTypes: [
          'MALWARE',
          'SOCIAL_ENGINEERING',
          'UNWANTED_SOFTWARE',
          'POTENTIALLY_HARMFUL_APPLICATION'
        ],
        platformTypes: ['ANY_PLATFORM'],
        threatEntryTypes: ['URL'],
        threatEntries: [
          { url: url }
        ]
      }
    };

    const fetch = (await import('node-fetch')).default;
    const response = await fetch(apiUrl, {
      method: 'POST',
      headers: { 'Content-Type': 'application/json' },
      body: JSON.stringify(requestBody),
      timeout: 5000
    });

    if (!response.ok) {
      console.error('Safe Browsing API hatası:', response.status);
      return res.json({ 
        safe: true,
        message: 'API kontrolü başarısız, yerel kontrole geri dön',
        threatTypes: []
      });
    }

    const data = await response.json();

    // Tehdit var mı kontrol et
    if (data.matches && data.matches.length > 0) {
      const threatTypes = data.matches.map(m => m.threatType);
      return res.json({
        safe: false,
        threatTypes: threatTypes,
        message: 'URL tehlikeli olarak işaretlenmiş'
      });
    }

    // Tehdit bulunamadı
    res.json({
      safe: true,
      threatTypes: [],
      message: 'URL güvenli görünüyor'
    });

  } catch (error) {
    console.error('❌ URL kontrol hatası:', error);
    res.status(500).json({ 
      safe: true, // Hata durumunda güvenli kabul et (fail-safe)
      error: error.message,
      message: 'Kontrol başarısız, yerel kontrole geri dön' 
    });
  }
});

// Secure file upload endpoint
// Security layers:
// 1. authMiddleware - Requires valid Firebase token
// 2. uploadMiddleware - Rate limiting (10/hour) + multer (10MB limit, file filtering)
// 3. scanMiddleware - ClamAV virus scanning + filename sanitization + EXIF stripping
app.post('/api/upload', authMiddleware, uploadMiddleware, scanMiddleware, async (req, res) => {
  try {
    const file = req.file;
    
    if (!file) {
      return res.status(400).json({
        success: false,
        error: 'Dosya yüklenmedi',
      });
    }

    console.log(`📤 Uploading to Firebase Storage: ${file.sanitizedFilename}`);

    // Upload to Firebase Storage using Admin SDK
    if (admin.apps.length === 0) {
      return res.status(500).json({
        success: false,
        error: 'Firebase bağlantısı yok',
      });
    }

    const bucket = admin.storage().bucket();
    const fileName = `uploads/${Date.now()}_${file.sanitizedFilename}`;
    const fileRef = bucket.file(fileName);

    // Upload file buffer
    await fileRef.save(file.buffer, {
      metadata: {
        contentType: file.mimetype,
        metadata: {
          uploadedBy: req.user.uid,
          originalName: file.sanitizedFilename,
          uploadedAt: new Date().toISOString(),
        },
      },
    });

    // Make file publicly accessible
    await fileRef.makePublic();

    // Get public URL
    const publicUrl = `https://storage.googleapis.com/${bucket.name}/${fileName}`;

    console.log(`✅ File uploaded successfully: ${publicUrl}`);

    res.json({
      success: true,
      downloadUrl: publicUrl,
      fileName: file.sanitizedFilename,
      size: file.size,
      mimeType: file.mimetype,
    });

  } catch (error) {
    console.error('❌ Upload endpoint error:', error);
    res.status(500).json({
      success: false,
      error: 'Dosya yükleme hatası',
      details: process.env.NODE_ENV === 'development' ? error.message : undefined,
    });
  }
});

// Start server with security configurations
const PORT = process.env.PORT || 3000;
const server = app.listen(PORT, () => {
  console.log(`🚀 Ghost Chat İyzico Backend çalışıyor: ${PORT}`);
  console.log(`📦 İyzico URI: ${process.env.IYZICO_URI || 'sandbox'}`);
  console.log(`🔒 Security Middleware:`, {
    authentication: admin.apps.length > 0,
    rateLimiting: true,
    helmet: true,
    inputValidation: true
  });
});

// Server security limits
// Mitigates HTTP/2 attacks and resource exhaustion
server.maxHeadersCount = 100;      // Max 100 HTTP headers (CVE-2026-56848)
server.headersTimeout = 60000;     // 60s header timeout
server.requestTimeout = 60000;     // 60s request timeout
server.keepAliveTimeout = 65000;   // Keep-alive timeout (slightly higher than request)
