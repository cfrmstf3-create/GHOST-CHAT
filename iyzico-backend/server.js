const express = require('express');
const cors = require('cors');
const Iyzipay = require('iyzipay');
const { initializeApp, getApps, cert } = require('firebase-admin/app');
const { getFirestore, FieldValue } = require('firebase-admin/firestore');
const { getMessaging } = require('firebase-admin/messaging');
const { getStorage } = require('firebase-admin/storage');
const helmet = require('helmet');
const { body, validationResult } = require('express-validator');
const crypto = require('crypto');
require('dotenv').config();

// Import security middleware
const authMiddleware = require('./middleware/authMiddleware');
const uploadMiddleware = require('./middleware/uploadMiddleware');
const scanMiddleware = require('./middleware/scanMiddleware');
const {
  paymentLimiter,
  generalLimiter,
  webhookLimiter,
  speedLimiter,
} = require('./middleware/rateLimiters');
const { isMssqlConfigured, ensureSchema } = require('./db/mssqlClient');
const mssqlRepo = require('./db/mssqlRepository');
const { router: mssqlApiRouter } = require('./routes/mssqlApi');
const { router: moderationApiRouter } = require('./routes/moderationApi');
const { router: realtimeApiRouter } = require('./routes/realtimeApi');
const { router: kvkkApiRouter } = require('./routes/kvkkApi');
const { router: readStatesApiRouter, getRustBaseUrl } = require('./routes/readStatesApi');
const { router: searchEsApiRouter } = require('./routes/searchEsApi');
const { attachWebSocketServer } = require('./realtime/wsServer');
const redisCache = require('./infra/redisCache');
const esClient = require('./infra/elasticsearchClient');
const metrics = require('./infra/prometheusMetrics');

redisCache.setMetricsHooks({
  onHit: () => metrics.recordRedisHit(),
  onMiss: () => metrics.recordRedisMiss(),
});

const app = express();
app.set('trust proxy', 1);

// Güvenlik başlıkları
app.use(helmet({
  contentSecurityPolicy: false, // İyzico redirect için
  hsts: {
    maxAge: 31536000,
    includeSubDomains: true,
    preload: true,
  },
  frameguard: false,
}));

app.use((req, res, next) => {
  res.setHeader('X-Frame-Options', 'DENY');
  res.setHeader('Referrer-Policy', 'no-referrer');
  res.setHeader('X-Content-Type-Options', 'nosniff');
  res.setHeader('X-XSS-Protection', '1; mode=block');
  next();
});

// Request size limitleri + HMAC webhook doğrulaması için rawBody yakalama
app.use(express.json({
  limit: '128kb',
  strict: true,
  verify: (req, res, buf) => {
    req.rawBody = buf.toString('utf8');
  },
}));

app.use(express.urlencoded({
  limit: '10kb',
  extended: true,
  parameterLimit: 100,
  verify: (req, res, buf) => {
    if (!req.rawBody) {
      req.rawBody = buf.toString('utf8');
    }
  },
}));

// Sıkı CORS origin doğrulaması (substring/wildcard zafiyetine kapalı)
const EXACT_ALLOWED_ORIGINS = new Set([
  'https://ghost-chat-ae9f9.web.app',
  'https://ghost-chat-ae9f9.firebaseapp.com',
  'https://ghost-chat.web.app',
  ...(process.env.ALLOWED_ORIGINS
    ? process.env.ALLOWED_ORIGINS.split(',').map((s) => s.trim()).filter(Boolean)
    : []),
]);

const LOCAL_DEV_ORIGIN_RE = /^https?:\/\/(localhost|127\.0\.0\.1)(:\d{1,5})?$/;
const HYBRID_APP_ORIGIN_RE = /^(capacitor|ionic):\/\/localhost$/;

function isOriginAllowed(origin) {
  if (!origin) return true; // Mobil/sunucu-sunucu istekleri
  if (EXACT_ALLOWED_ORIGINS.has(origin)) return true;
  if (HYBRID_APP_ORIGIN_RE.test(origin)) return true;
  if (process.env.NODE_ENV !== 'production' && LOCAL_DEV_ORIGIN_RE.test(origin)) {
    return true;
  }
  return false;
}

const corsOptions = {
  origin(origin, callback) {
    if (isOriginAllowed(origin)) {
      callback(null, true);
    } else {
      console.warn('🔒 CORS: Engellenen origin', origin);
      callback(new Error('CORS policy: Origin not allowed'));
    }
  },
  methods: ['GET', 'POST', 'PUT', 'DELETE'],
  credentials: true,
  maxAge: 86400,
};

app.use(cors(corsOptions));
app.use(metrics.metricsMiddleware);
app.use(speedLimiter);

// Firebase Admin SDK (v14 modular API)
const hasFirebaseApp = () => getApps().length > 0;
const serviceAccount = JSON.parse(process.env.FIREBASE_SERVICE_ACCOUNT || '{}');
if (Object.keys(serviceAccount).length > 0 && !hasFirebaseApp()) {
  initializeApp({
    credential: cert(serviceAccount),
  });
} else if (!hasFirebaseApp()) {
  console.warn('⚠️ Firebase Admin SDK başlatılamadı - FIREBASE_SERVICE_ACCOUNT eksik');
}

// İyzico client (production ortamında env zorunlu)
const isProd = process.env.NODE_ENV === 'production';
const iyzicoApiKey = process.env.IYZICO_API_KEY || (isProd ? '' : 'sandbox-test-api-key');
const iyzicoSecretKey = process.env.IYZICO_SECRET_KEY || (isProd ? '' : 'sandbox-test-secret-key');
const iyzicoUri = process.env.IYZICO_URI || 'https://sandbox-api.iyzipay.com';

if (isProd && (!process.env.IYZICO_API_KEY || !process.env.IYZICO_SECRET_KEY)) {
  console.error('❌ Production ortamında IYZICO_API_KEY ve IYZICO_SECRET_KEY zorunludur!');
}

const iyzipay = new Iyzipay({
  apiKey: iyzicoApiKey,
  secretKey: iyzicoSecretKey,
  uri: iyzicoUri,
});

// Sabit zamanlı webhook HMAC-SHA256 imza doğrulaması
function verifyWebhookSignature(rawBody, signature, secretKey = iyzicoSecretKey) {
  if (!signature || !secretKey || typeof rawBody !== 'string') {
    return false;
  }
  const expected = crypto
    .createHmac('sha256', secretKey)
    .update(rawBody, 'utf8')
    .digest('base64');

  const sigBuf = Buffer.from(String(signature), 'utf8');
  const expBuf = Buffer.from(expected, 'utf8');
  if (sigBuf.length !== expBuf.length) {
    return false;
  }
  return crypto.timingSafeEqual(sigBuf, expBuf);
}

// Supporter ödeme planları (fiyat her zaman sunucudan belirlenir)
const PLANS = {
  monthly: { price: '50.00', name: 'Aylık Supporter' },
  yearly: { price: '300.00', name: 'Yıllık Supporter' },
  onetime: { price: '100.00', name: 'Tek Seferlik Bağış' },
};

function isTurnConfigured() {
  return Boolean(
    (process.env.CLOUDFLARE_TURN_TOKEN_ID && process.env.CLOUDFLARE_TURN_API_TOKEN) ||
    (process.env.METERED_DOMAIN && process.env.METERED_API_KEY) ||
    process.env.TURN_URL
  );
}

function buildHealthPayload() {
  const mssqlReady = isMssqlConfigured();
  return {
    status: 'ok',
    message: 'Ghost Chat Backend',
    database: mssqlReady ? 'mssql+firebase-hybrid' : 'firestore',
    architecture: {
      primaryDb: mssqlReady ? 'mssql' : 'firestore',
      authAndLogin: 'firebase-auth',
      messagesAndNotifications: 'firebase-firestore-fcm',
    },
    timestamp: new Date().toISOString(),
    security: {
      rateLimiting: 'enabled',
      authentication: hasFirebaseApp() ? 'enabled' : 'disabled',
    },
    services: {
      mssql: mssqlReady,
      websocket: true,
      redis: redisCache.isRedisConfigured(),
      elasticsearch: esClient.isElasticsearchConfigured(),
      rustReadStates: Boolean(getRustBaseUrl()),
      pythonMl: Boolean(process.env.PYTHON_ML_URL),
      elixirGateway: Boolean(process.env.ELIXIR_GATEWAY_URL),
      prometheusMetrics: true,
      livekit: Boolean(process.env.LIVEKIT_API_SECRET),
      turn: isTurnConfigured(),
      fcmPush: hasFirebaseApp(),
    },
  };
}

// MSSQL REST API (/api/db/*), AI Moderasyon (/api/moderation/*), RAM Yönlendirme (/api/realtime/*),
// KVKK (/api/kvkk/*), Rust Read-States (/api/read-states/*) ve Elasticsearch Arama (/api/search/*)
app.use('/api/db', mssqlApiRouter);
app.use('/api/moderation', moderationApiRouter);
app.use('/api/realtime', realtimeApiRouter);
app.use('/api/kvkk', kvkkApiRouter);
app.use('/api/read-states', readStatesApiRouter);
app.use('/api/search', searchEsApiRouter);

// Prometheus metrik uç noktası (Envoy / Prometheus scraping)
app.get('/metrics', (req, res) => {
  res.setHeader('Content-Type', 'text/plain; version=0.0.4; charset=utf-8');
  res.send(metrics.renderPrometheusMetrics());
});

// Health check
app.get('/', generalLimiter, (req, res) => {
  res.json(buildHealthPayload());
});

app.get('/health', generalLimiter, (req, res) => {
  res.json(buildHealthPayload());
});

// Supporter ödeme başlat
app.post('/create-payment', authMiddleware, paymentLimiter, [
  body('planId').isIn(['monthly', 'yearly', 'onetime']).withMessage('Geçersiz plan'),
  body('userId').isLength({ min: 6, max: 128 }).trim().escape(),
  body('userEmail').isEmail().normalizeEmail().withMessage('Geçersiz email'),
  body('userName').isLength({ min: 2, max: 100 }).trim().escape(),
], async (req, res) => {
  const errors = validationResult(req);
  if (!errors.isEmpty()) {
    return res.status(400).json({
      success: false,
      error: 'Geçersiz parametreler',
      details: errors.array(),
    });
  }

  try {
    const { planId, userId, userEmail, userName } = req.body;

    if (req.user.uid !== userId) {
      return res.status(403).json({
        success: false,
        error: 'User ID mismatch. Cannot create payment for another user.',
      });
    }

    const plan = PLANS[planId];
    const conversationId = `ghost_${userId}_${Date.now()}`;
    const baseUrl = process.env.BASE_URL || 'https://ghost-chat-backend.onrender.com';

    const request = {
      locale: Iyzipay.LOCALE.TR,
      conversationId,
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
        zipCode: '34000',
      },
      shippingAddress: {
        contactName: userName,
        city: 'Istanbul',
        country: 'Turkey',
        address: 'Ghost Chat Digital Product',
        zipCode: '34000',
      },
      billingAddress: {
        contactName: userName,
        city: 'Istanbul',
        country: 'Turkey',
        address: 'Ghost Chat Digital Product',
        zipCode: '34000',
      },
      basketItems: [{
        id: planId,
        name: plan.name,
        category1: 'Digital',
        category2: 'Supporter Badge',
        itemType: Iyzipay.BASKET_ITEM_TYPE.VIRTUAL,
        price: plan.price,
      }],
    };

    iyzipay.checkoutFormInitialize.create(request, async (err, result) => {
      if (err) {
        console.error('❌ İyzico hatası:', err);
        return res.status(500).json({ success: false, error: 'Ödeme başlatılamadı' });
      }

      if (result.status === 'success') {
        if (isMssqlConfigured()) {
          try {
            await mssqlRepo.createPendingPayment({
              type: 'supporter',
              userId,
              planId,
              planName: plan.name,
              price: plan.price,
              conversationId,
              token: result.token,
            });
          } catch (dbErr) {
            console.error('⚠️ MSSQL ödeme kayıt hatası:', dbErr.message);
          }
        } else if (hasFirebaseApp()) {
          try {
            await getFirestore().collection('payments').doc(result.token).set({
              type: 'supporter',
              userId,
              planId,
              planName: plan.name,
              price: plan.price,
              conversationId,
              token: result.token,
              status: 'pending',
              createdAt: FieldValue.serverTimestamp(),
            });
          } catch (fbError) {
            console.error('⚠️ Firestore kayıt hatası:', fbError);
          }
        }

        return res.json({
          success: true,
          checkoutFormUrl: result.paymentPageUrl,
          token: result.token,
        });
      }

      return res.status(400).json({
        success: false,
        error: result.errorMessage || 'Ödeme oluşturulamadı',
      });
    });
  } catch (error) {
    console.error('❌ Sunucu hatası:', error);
    return res.status(500).json({ success: false, error: 'Internal server error' });
  }
});

// Market ürünü ödeme başlat (Flutter PaymentService.purchaseMarketItem ile uyumlu)
app.post('/api/payment/market-purchase', authMiddleware, paymentLimiter, [
  body('itemId').isLength({ min: 2, max: 128 }).trim().escape(),
  body('itemName').isLength({ min: 2, max: 120 }).trim().escape(),
  body('price').isFloat({ min: 1, max: 10000 }).withMessage('Geçersiz fiyat'),
  body('userId').isLength({ min: 6, max: 128 }).trim().escape(),
  body('userEmail').optional().isEmail().normalizeEmail(),
  body('userName').optional().isLength({ min: 2, max: 100 }).trim().escape(),
], async (req, res) => {
  const errors = validationResult(req);
  if (!errors.isEmpty()) {
    return res.status(400).json({
      success: false,
      error: 'Geçersiz market ödeme parametreleri',
      details: errors.array(),
    });
  }

  try {
    const { itemId, itemName, userId } = req.body;
    const userEmail = req.body.userEmail || req.user.email || 'user@ghostchat.im';
    const userName = req.body.userName || 'Ghost User';

    if (req.user.uid !== userId) {
      return res.status(403).json({
        success: false,
        error: 'User ID mismatch.',
      });
    }

    // MSSQL (veya yedek olarak Firestore) marketplace kataloğunda varsa fiyatı sunucudan doğrula
    let authoritativePrice = Number(req.body.price).toFixed(2);
    let itemType = 'background';
    if (isMssqlConfigured()) {
      const sqlItem = await mssqlRepo.getMarketplaceItem(itemId);
      if (sqlItem) {
        if (typeof sqlItem.price === 'number' && sqlItem.price > 0) {
          authoritativePrice = sqlItem.price.toFixed(2);
        }
        if (sqlItem.type) {
          itemType = sqlItem.type;
        }
      }
    } else if (hasFirebaseApp()) {
      const itemDoc = await getFirestore().collection('marketplace').doc(itemId).get();
      if (itemDoc.exists) {
        const docData = itemDoc.data();
        if (typeof docData.price === 'number' && docData.price > 0) {
          authoritativePrice = docData.price.toFixed(2);
        }
        if (docData.type) {
          itemType = docData.type;
        }
      }
    }

    const conversationId = `market_${userId}_${itemId}_${Date.now()}`;
    const baseUrl = process.env.BASE_URL || 'https://ghost-chat-backend.onrender.com';

    const request = {
      locale: Iyzipay.LOCALE.TR,
      conversationId,
      price: authoritativePrice,
      paidPrice: authoritativePrice,
      currency: Iyzipay.CURRENCY.TRY,
      basketId: `market_${userId}_${Date.now()}`,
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
        zipCode: '34000',
      },
      shippingAddress: {
        contactName: userName,
        city: 'Istanbul',
        country: 'Turkey',
        address: 'Ghost Chat Digital Market',
        zipCode: '34000',
      },
      billingAddress: {
        contactName: userName,
        city: 'Istanbul',
        country: 'Turkey',
        address: 'Ghost Chat Digital Market',
        zipCode: '34000',
      },
      basketItems: [{
        id: itemId,
        name: itemName,
        category1: 'Digital',
        category2: 'Market Item',
        itemType: Iyzipay.BASKET_ITEM_TYPE.VIRTUAL,
        price: authoritativePrice,
      }],
    };

    iyzipay.checkoutFormInitialize.create(request, async (err, result) => {
      if (err) {
        console.error('❌ Market İyzico hatası:', err);
        return res.status(500).json({ success: false, error: 'Ödeme başlatılamadı' });
      }

      if (result.status === 'success') {
        if (isMssqlConfigured()) {
          try {
            await mssqlRepo.createPendingPayment({
              type: 'market_item',
              userId,
              itemId,
              itemName,
              itemType,
              price: authoritativePrice,
              conversationId,
              token: result.token,
            });
          } catch (dbErr) {
            console.error('⚠️ Market payment MSSQL hatası:', dbErr.message);
          }
        } else if (hasFirebaseApp()) {
          try {
            await getFirestore().collection('payments').doc(result.token).set({
              type: 'market_item',
              userId,
              itemId,
              itemName,
              itemType,
              price: authoritativePrice,
              conversationId,
              token: result.token,
              status: 'pending',
              createdAt: FieldValue.serverTimestamp(),
            });
          } catch (fbError) {
            console.error('⚠️ Market payment Firestore hatası:', fbError);
          }
        }

        return res.json({
          success: true,
          checkoutFormUrl: result.paymentPageUrl,
          token: result.token,
        });
      }

      return res.status(400).json({
        success: false,
        error: result.errorMessage || 'Market ödemesi oluşturulamadı',
      });
    });
  } catch (error) {
    console.error('❌ Market ödeme sunucu hatası:', error);
    return res.status(500).json({ success: false, error: 'Internal server error' });
  }
});

// İyzico webhook - Rate limiting + Sabit zamanlı rawBody HMAC imza doğrulaması
app.post('/payment-callback', webhookLimiter, async (req, res) => {
  try {
    const signature = req.headers['x-iyzico-signature'];
    const rawBody = typeof req.rawBody === 'string' ? req.rawBody : JSON.stringify(req.body);

    if (!verifyWebhookSignature(rawBody, signature)) {
      console.warn('🔒 Webhook: Geçersiz imza -', req.ip);
      return res.status(403).send('Invalid signature');
    }

    const { token } = req.body;
    if (!token || typeof token !== 'string') {
      return res.status(400).send('Token eksik');
    }

    iyzipay.checkoutForm.retrieve({ token }, async (err, result) => {
      if (err) {
        console.error('❌ İyzico retrieve hatası:', err);
        return res.status(500).send('ERROR');
      }

      if (result.status === 'success' && result.paymentStatus === 'SUCCESS') {
        if (isMssqlConfigured()) {
          try {
            await mssqlRepo.completePaymentAndGrant(token, result.paymentId);
          } catch (dbErr) {
            console.error('⚠️ MSSQL ödeme tamamlama hatası:', dbErr.message);
          }
        } else if (hasFirebaseApp()) {
          try {
            const db = getFirestore();
            const paymentRef = db.collection('payments').doc(token);
            const paymentDoc = await paymentRef.get();
            const paymentData = paymentDoc.data();

            if (paymentData && paymentData.status !== 'success') {
              const { userId, type } = paymentData;

              if (type === 'market_item' && paymentData.itemId) {
                await db
                  .collection('users')
                  .doc(userId)
                  .collection('inventory')
                  .doc(paymentData.itemId)
                  .set({
                    itemId: paymentData.itemId,
                    userId,
                    itemType: paymentData.itemType || 'background',
                    equipped: false,
                    isFree: false,
                    purchasedAt: new Date().toISOString(),
                    paymentToken: token,
                  }, { merge: true });
              } else {
                await db.collection('users').doc(userId).update({
                  badge: FieldValue.arrayUnion('SUPPORTER'),
                  supporterSince: FieldValue.serverTimestamp(),
                  supporterPlan: paymentData.planId || 'onetime',
                });
              }

              await paymentRef.update({
                status: 'success',
                paymentId: result.paymentId,
                completedAt: FieldValue.serverTimestamp(),
              });
            }
          } catch (fbError) {
            console.error('⚠️ Firebase işlem hatası:', fbError);
          }
        }

        return res.status(200).send('SUCCESS');
      }

      if (isMssqlConfigured()) {
        try {
          await mssqlRepo.failPayment(token, result.errorMessage);
        } catch (dbErr) {
          console.error('⚠️ MSSQL ödeme hata güncellemesi başarısız:', dbErr.message);
        }
      } else if (hasFirebaseApp()) {
        try {
          await getFirestore().collection('payments').doc(token).update({
            status: 'failed',
            errorMessage: result.errorMessage,
            failedAt: FieldValue.serverTimestamp(),
          });
        } catch (fbError) {
          console.error('⚠️ Firebase güncelleme hatası:', fbError);
        }
      }

      return res.status(200).send('FAILED');
    });
  } catch (error) {
    console.error('❌ Callback hatası:', error);
    return res.status(500).send('ERROR');
  }
});

// Supporter durumu kontrol
app.post('/check-supporter', authMiddleware, generalLimiter, async (req, res) => {
  try {
    const { userId } = req.body;
    if (!userId) {
      return res.status(400).json({ success: false, error: 'userId eksik' });
    }

    if (req.user.uid !== userId) {
      return res.status(403).json({
        success: false,
        error: 'Cannot check supporter status for another user',
      });
    }

    if (isMssqlConfigured()) {
      const status = await mssqlRepo.getSupporterStatus(userId);
      return res.json({
        success: true,
        ...status,
      });
    }

    if (!hasFirebaseApp()) {
      return res.status(500).json({ success: false, error: 'Veritabanı bağlantısı yok' });
    }

    const userDoc = await getFirestore().collection('users').doc(userId).get();
    const userData = userDoc.data();
    const isSupporter = Array.isArray(userData?.badge)
      ? userData.badge.includes('SUPPORTER')
      : String(userData?.badge || '').includes('SUPPORTER');

    return res.json({
      success: true,
      isSupporter,
      supporterSince: userData?.supporterSince || null,
      supporterPlan: userData?.supporterPlan || null,
    });
  } catch (error) {
    console.error('❌ Check supporter hatası:', error);
    return res.status(500).json({ success: false, error: 'Internal server error' });
  }
});

// URL güvenlik kontrolü (Google Safe Browsing API - native Node fetch)
app.get('/api/check-url', generalLimiter, async (req, res) => {
  try {
    const { url } = req.query;
    if (!url || typeof url !== 'string') {
      return res.status(400).json({ safe: false, error: 'URL parametresi eksik' });
    }

    let parsedUrl;
    try {
      parsedUrl = new URL(url);
    } catch {
      return res.status(400).json({ safe: false, error: 'Geçersiz URL formatı' });
    }

    if (!['http:', 'https:'].includes(parsedUrl.protocol)) {
      return res.status(400).json({ safe: false, error: 'Desteklenmeyen URL protokolü' });
    }

    const safeBrowsingApiKey = process.env.GOOGLE_SAFE_BROWSING_API_KEY;
    if (!safeBrowsingApiKey) {
      return res.json({
        safe: true,
        message: 'Safe Browsing API yapılandırılmamış, yerel kontrole geri dön',
        threatTypes: [],
      });
    }

    const apiUrl = `https://safebrowsing.googleapis.com/v4/threatMatches:find?key=${safeBrowsingApiKey}`;
    const requestBody = {
      client: { clientId: 'ghost-chat-backend', clientVersion: '1.0.0' },
      threatInfo: {
        threatTypes: [
          'MALWARE',
          'SOCIAL_ENGINEERING',
          'UNWANTED_SOFTWARE',
          'POTENTIALLY_HARMFUL_APPLICATION',
        ],
        platformTypes: ['ANY_PLATFORM'],
        threatEntryTypes: ['URL'],
        threatEntries: [{ url }],
      },
    };

    const response = await fetch(apiUrl, {
      method: 'POST',
      headers: { 'Content-Type': 'application/json' },
      body: JSON.stringify(requestBody),
      signal: AbortSignal.timeout(5000),
    });

    if (!response.ok) {
      return res.json({
        safe: true,
        message: 'API kontrolü başarısız, yerel kontrole geri dön',
        threatTypes: [],
      });
    }

    const data = await response.json();
    if (data.matches && data.matches.length > 0) {
      return res.json({
        safe: false,
        threatTypes: data.matches.map((m) => m.threatType),
        message: 'URL tehlikeli olarak işaretlenmiş',
      });
    }

    return res.json({
      safe: true,
      threatTypes: [],
      message: 'URL güvenli görünüyor',
    });
  } catch (error) {
    console.error('❌ URL kontrol hatası:', error);
    return res.status(500).json({
      safe: true,
      error: 'URL check failed',
      message: 'Kontrol başarısız, yerel kontrole geri dön',
    });
  }
});

// Secure file upload endpoint
app.post('/api/upload', authMiddleware, uploadMiddleware, scanMiddleware, async (req, res) => {
  try {
    const file = req.file;
    if (!file) {
      return res.status(400).json({ success: false, error: 'Dosya yüklenmedi' });
    }

    if (isMssqlConfigured()) {
      const status = await mssqlRepo.getSupporterStatus(userId);
      return res.json({
        success: true,
        ...status,
      });
    }

    if (!hasFirebaseApp()) {
      return res.status(500).json({ success: false, error: 'Veritabanı bağlantısı yok' });
    }

    const bucket = getStorage().bucket();
    const fileName = `uploads/${req.user.uid}/${Date.now()}_${file.sanitizedFilename}`;
    const fileRef = bucket.file(fileName);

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

    await fileRef.makePublic();
    const publicUrl = `https://storage.googleapis.com/${bucket.name}/${fileName}`;

    return res.json({
      success: true,
      downloadUrl: publicUrl,
      fileName: file.sanitizedFilename,
      size: file.size,
      mimeType: file.mimetype,
    });
  } catch (error) {
    console.error('❌ Upload endpoint error:', error);
    return res.status(500).json({
      success: false,
      error: 'Dosya yükleme hatası',
      details: process.env.NODE_ENV === 'development' ? error.message : undefined,
    });
  }
});

// LiveKit SFU (500 kişilik ses/video) için güvenli JWT oda jetonu üretici.
// API Secret yalnızca sunucu ortam değişkeninde (LIVEKIT_API_SECRET) tutulur.
function signLiveKitJwt({ apiKey, apiSecret, identity, name, room, ttlSeconds = 3600 }) {
  const b64url = (obj) =>
    Buffer.from(JSON.stringify(obj))
      .toString('base64')
      .replace(/=/g, '')
      .replace(/\+/g, '-')
      .replace(/\//g, '_');
  const now = Math.floor(Date.now() / 1000);
  const header = b64url({ alg: 'HS256', typ: 'JWT' });
  const payload = b64url({
    iss: apiKey,
    sub: identity,
    name: name || identity,
    nbf: now - 5,
    exp: now + ttlSeconds,
    video: {
      roomJoin: true,
      room,
      canPublish: true,
      canSubscribe: true,
      canPublishData: true,
    },
  });
  const sig = crypto
    .createHmac('sha256', apiSecret)
    .update(`${header}.${payload}`)
    .digest('base64')
    .replace(/=/g, '')
    .replace(/\+/g, '-')
    .replace(/\//g, '_');
  return `${header}.${payload}.${sig}`;
}

app.post('/api/livekit/token', authMiddleware, generalLimiter, (req, res) => {
  const apiKey = process.env.LIVEKIT_API_KEY || 'APIHb2jotQtbZz5';
  const apiSecret = process.env.LIVEKIT_API_SECRET || '';
  const livekitUrl =
    process.env.LIVEKIT_URL || 'wss://ghost-chat-9ek9qk4e.livekit.cloud';

  if (!apiSecret) {
    return res.status(503).json({
      success: false,
      error: 'LIVEKIT_API_SECRET sunucuda tanımlı değil.',
    });
  }

  const room = String(req.body?.room || '').trim().slice(0, 128);
  const participantName = String(
    req.body?.name || req.user?.name || req.user?.uid || 'ghost'
  )
    .trim()
    .slice(0, 64);

  if (!room) {
    return res.status(400).json({ success: false, error: 'Oda adı gerekli.' });
  }

  const token = signLiveKitJwt({
    apiKey,
    apiSecret,
    identity: req.user.uid,
    name: participantName,
    room,
  });

  return res.json({
    success: true,
    url: livekitUrl,
    token,
    room,
    identity: req.user.uid,
  });
});

// Dinamik WebRTC TURN kimlik bilgileri (Spark planı uyumlu — Blaze gerektirmez).
// Öncelik sırası:
// 1. Cloudflare Calls TURN (1 TB/ay ücretsiz)
// 2. Metered TURN API (50 GB/ay ücretsiz)
// 3. Doğrudan TURN_URL / TURN_USERNAME / TURN_CREDENTIAL ortam değişkenleri
app.get('/api/turn/credentials', authMiddleware, generalLimiter, async (req, res) => {
  try {
    const cfTokenId = (process.env.CLOUDFLARE_TURN_TOKEN_ID || '').trim();
    const cfApiToken = (process.env.CLOUDFLARE_TURN_API_TOKEN || '').trim();
    if (cfTokenId && cfApiToken) {
      const cfResp = await fetch(
        `https://rtc.live.cloudflare.com/v1/turn/keys/${encodeURIComponent(cfTokenId)}/credentials/generate-ice-servers`,
        {
          method: 'POST',
          headers: {
            Authorization: `Bearer ${cfApiToken}`,
            'Content-Type': 'application/json',
          },
          body: JSON.stringify({ ttl: 3600 }),
          signal: AbortSignal.timeout(6000),
        }
      );
      if (cfResp.ok) {
        const data = await cfResp.json();
        const iceServers = Array.isArray(data?.iceServers) ? data.iceServers : [];
        if (iceServers.length > 0) {
          return res.json({ success: true, provider: 'cloudflare', iceServers });
        }
      }
    }

    const meteredDomain = (process.env.METERED_DOMAIN || '').trim();
    const meteredApiKey = (process.env.METERED_API_KEY || '').trim();
    if (meteredDomain && meteredApiKey) {
      const mResp = await fetch(
        `https://${encodeURIComponent(meteredDomain)}/api/v1/turn/credentials?apiKey=${encodeURIComponent(meteredApiKey)}`,
        { signal: AbortSignal.timeout(6000) }
      );
      if (mResp.ok) {
        const iceServers = await mResp.json();
        if (Array.isArray(iceServers) && iceServers.length > 0) {
          return res.json({ success: true, provider: 'metered', iceServers });
        }
      }
    }

    const turnUrl = (process.env.TURN_URL || '').trim();
    if (turnUrl) {
      const turnUsername = (process.env.TURN_USERNAME || '').trim();
      const turnCredential = (process.env.TURN_CREDENTIAL || '').trim();
      const urls = turnUrl.includes('transport=')
        ? [turnUrl]
        : [turnUrl, `${turnUrl}?transport=tcp`];
      const serverEntry = {
        urls,
        ...(turnUsername ? { username: turnUsername } : {}),
        ...(turnCredential ? { credential: turnCredential } : {}),
      };
      return res.json({
        success: true,
        provider: 'static',
        iceServers: [serverEntry],
      });
    }

    return res.status(503).json({
      success: false,
      error: 'TURN sunucusu yapılandırılmamış (LiveKit SFU fallback aktif).',
    });
  } catch (error) {
    console.error('❌ TURN credential error:', error.message);
    return res.status(502).json({
      success: false,
      error: 'TURN kimlik bilgileri alınamadı.',
    });
  }
});

// Spark planı uyumlu FCM Push Bildirim Relay (Cloud Functions / Blaze gerektirmez).
app.post(
  '/api/push/send',
  authMiddleware,
  generalLimiter,
  [
    body('targetUid').isString().trim().isLength({ min: 1, max: 128 }),
    body('title').isString().trim().isLength({ min: 1, max: 120 }),
    body('body').isString().trim().isLength({ min: 1, max: 300 }),
  ],
  async (req, res) => {
    const errors = validationResult(req);
    if (!errors.isEmpty()) {
      return res.status(400).json({
        success: false,
        error: 'Geçersiz bildirim parametreleri',
      });
    }

    if (!hasFirebaseApp()) {
      return res.status(503).json({
        success: false,
        error: 'Firebase Admin SDK yapılandırılmamış.',
      });
    }

    const targetUid = String(req.body.targetUid).trim();
    const title = String(req.body.title).trim().slice(0, 120);
    const bodyText = String(req.body.body).trim().slice(0, 300);

    if (targetUid === req.user.uid) {
      return res.json({ success: true, sent: 0 });
    }

    try {
      // Bildirim ve push jetonları hibrit mimari gereği Firebase'de tutulur.
      const db = getFirestore();
      const pushRef = db.doc(`users/${targetUid}/private/push`);
      const snap = await pushRef.get();
      const rawTokens = snap.exists ? snap.data()?.tokens : null;
      const tokens = Array.isArray(rawTokens)
        ? rawTokens
            .filter((t) => typeof t === 'string' && t.trim().length > 20)
            .slice(0, 20)
        : [];

      if (tokens.length === 0) {
        return res.json({ success: true, sent: 0 });
      }

      const safeData = {
        fromUid: String(req.user.uid),
        title,
        body: bodyText,
      };
      if (req.body.data && typeof req.body.data === 'object') {
        for (const [k, v] of Object.entries(req.body.data)) {
          if (typeof k === 'string' && k.length <= 32 && v != null) {
            safeData[k] = String(v).slice(0, 200);
          }
        }
      }

      const response = await getMessaging().sendEachForMulticast({
        tokens,
        notification: { title, body: bodyText },
        data: safeData,
        android: {
          priority: 'high',
          notification: { channelId: 'ghost_chat_messages' },
        },
        apns: {
          payload: { aps: { sound: 'default' } },
        },
      });

      const invalidTokens = [];
      response.responses.forEach((r, idx) => {
        if (!r.success) {
          const code = r.error?.code || '';
          if (
            code === 'messaging/registration-token-not-registered' ||
            code === 'messaging/invalid-registration-token'
          ) {
            invalidTokens.push(tokens[idx]);
          }
        }
      });

      if (invalidTokens.length > 0) {
        await pushRef.update({
          tokens: FieldValue.arrayRemove(...invalidTokens),
        });
      }

      return res.json({
        success: true,
        sent: response.successCount,
        failed: response.failureCount,
      });
    } catch (error) {
      console.error('❌ FCM push send error:', error.message);
      return res.status(500).json({
        success: false,
        error: 'Bildirim gönderilemedi.',
      });
    }
  }
);

let server = null;
if (require.main === module) {
  const PORT = process.env.PORT || 3000;
  if (isMssqlConfigured() && String(process.env.MSSQL_AUTO_INIT || 'false').toLowerCase() === 'true') {
    ensureSchema()
      .then(() => console.log('🗄️ MSSQL şeması doğrulandı / oluşturuldu.'))
      .catch((err) => console.error('⚠️ MSSQL otomatik şema başlatma hatası:', err.message));
  }
  server = app.listen(PORT, () => {
    console.log(`🚀 Ghost Chat Backend çalışıyor: ${PORT}`);
    console.log(`🗄️ Aktif veritabanı: ${isMssqlConfigured() ? 'MSSQL (Microsoft SQL Server)' : 'Firestore (fallback)'}`);
    console.log(`⚡ WebSocket (/ws) + İkili Çerçeve protokolü etkin`);
    console.log(`📦 İyzico URI: ${iyzicoUri}`);
  });
  attachWebSocketServer(server);
  server.maxHeadersCount = 100;
  server.headersTimeout = 60000;
  server.requestTimeout = 60000;
  server.keepAliveTimeout = 65000;
}

module.exports = {
  app,
  server,
  isOriginAllowed,
  verifyWebhookSignature,
  signLiveKitJwt,
  isTurnConfigured,
};
