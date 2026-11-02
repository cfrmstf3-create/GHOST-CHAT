const express = require('express');
const cors = require('cors');
const Iyzipay = require('iyzipay');
const admin = require('firebase-admin');
const rateLimit = require('express-rate-limit');
const helmet = require('helmet');
const { body, validationResult } = require('express-validator');
require('dotenv').config();

const app = express();

// Güvenlik middleware'leri
app.use(helmet({
  contentSecurityPolicy: false, // İyzico redirect için
  hsts: {
    maxAge: 31536000,
    includeSubDomains: true
  }
}));

// Request size limitleri (HTTP/2 flood koruması)
app.use(express.json({ 
  limit: '10kb',
  strict: true
}));

app.use(express.urlencoded({ 
  limit: '10kb',
  extended: true,
  parameterLimit: 100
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

// Request timeout ve header limitleri
const server = app.listen(PORT, () => {
  console.log(`🚀 Ghost Chat İyzico Backend çalışıyor: ${PORT}`);
  console.log(`📦 İyzico URI: ${process.env.IYZICO_URI || 'sandbox'}`);
});

// Güvenlik limitleri
server.maxHeadersCount = 100;      // Max 100 HTTP header
server.headersTimeout = 60000;     // 60 saniye header timeout
server.requestTimeout = 60000;     // 60 saniye request timeout
server.keepAliveTimeout = 65000;   // Keep-alive timeout

// Rate limiting - DDoS koruması
const createPaymentLimiter = rateLimit({
  windowMs: 15 * 60 * 1000, // 15 dakika
  max: 10, // IP başına 10 istek
  message: { error: 'Çok fazla istek gönderdiniz, lütfen daha sonra tekrar deneyin.' }
});

const webhookLimiter = rateLimit({
  windowMs: 1 * 60 * 1000, // 1 dakika
  max: 20, // Webhook için daha fazla izin
  message: { error: 'Webhook rate limit aşıldı.' }
});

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

// Health check
app.get('/', (req, res) => {
  res.json({ 
    status: 'ok', 
    message: 'Ghost Chat İyzico Backend',
    timestamp: new Date().toISOString()
  });
});

// Ödeme başlat - Input validation ve rate limiting
app.post('/create-payment', createPaymentLimiter, [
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
    const { planId, userId, userEmail, userName, userToken } = req.body;

    console.log('💳 Ödeme isteği:', { planId, userId, userEmail });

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
app.post('/check-supporter', async (req, res) => {
  try {
    const { userId } = req.body;

    if (!userId) {
      return res.status(400).json({ error: 'userId eksik' });
    }

    if (admin.apps.length === 0) {
      return res.status(500).json({ error: 'Firebase bağlantısı yok' });
    }

    const userDoc = await admin.firestore().collection('users').doc(userId).get();
    const userData = userDoc.data();

    const isSupporter = userData?.badge?.includes('SUPPORTER') || false;

    res.json({
      isSupporter,
      supporterSince: userData?.supporterSince || null,
      supporterPlan: userData?.supporterPlan || null
    });

  } catch (error) {
    console.error('❌ Check supporter hatası:', error);
    res.status(500).json({ error: error.message });
  }
});

const PORT = process.env.PORT || 3000;
// Server başlatma kodu yukarıda (maxHeadersCount ile)
