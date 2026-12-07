// These callable/Firestore handlers intentionally use the v1 API surface.
// Import the explicit compatibility entry point so Firebase Functions v7 keeps
// the existing HttpsError, callable context, and Firestore document builders.
import * as functions from 'firebase-functions/v1';
import { defineSecret } from 'firebase-functions/params';
import * as admin from 'firebase-admin';
import * as Iyzipay from 'iyzipay';
import * as crypto from 'crypto';
import {
  applyGameAction,
  createGameState,
  GameId,
  GameState,
  publicGameView,
} from './server_games_engine';

const livekitApiKeySecret = defineSecret('LIVEKIT_API_KEY');
const livekitApiSecretSecret = defineSecret('LIVEKIT_API_SECRET');
const livekitSecrets = [livekitApiKeySecret, livekitApiSecretSecret];

if (admin.apps.length === 0) {
  admin.initializeApp();
}

export const ADMIN_BOOTSTRAP_EMAILS: readonly string[] = [
  'cfrmstf@gmail.com',
  'cfrmstf3@gmail.com',
];

export interface AuthContextLike {
  uid: string;
  token?: {
    admin?: unknown;
    role?: unknown;
    email?: unknown;
    email_verified?: unknown;
    [key: string]: unknown;
  };
}

/**
 * Yönetici yetkisi kontrolü:
 * 1) Firebase Custom Claim (`admin === true` veya `role === 'admin'`)
 * 2) Doğrulanmış bootstrap yönetici e-posta izin listesi
 */
export const isCallerAdmin = (auth: AuthContextLike | null | undefined): boolean => {
  if (!auth || !auth.token) return false;
  if (auth.token.admin === true || auth.token.role === 'admin') {
    return true;
  }
  const email = typeof auth.token.email === 'string'
    ? auth.token.email.trim().toLowerCase()
    : '';
  return auth.token.email_verified === true && ADMIN_BOOTSTRAP_EMAILS.includes(email);
};

const getIyzicoSecret = (): string => {
  const secretKey = process.env.IYZICO_SECRET_KEY;
  if (!secretKey) {
    throw new functions.https.HttpsError(
      'failed-precondition',
      'IYZICO_SECRET_KEY ortam değişkeni yapılandırılmamış.',
    );
  }
  return secretKey;
};

const getIyzicoClient = (): any => {
  const apiKey = process.env.IYZICO_API_KEY;
  const secretKey = getIyzicoSecret();
  if (!apiKey) {
    throw new functions.https.HttpsError(
      'failed-precondition',
      'IYZICO_API_KEY ortam değişkeni yapılandırılmamış.',
    );
  }

  return new Iyzipay({
    apiKey,
    secretKey,
    uri: process.env.IYZICO_URI || 'https://sandbox-api.iyzipay.com',
  });
};

export const verifyWebhookSignature = (
  rawBody: string,
  signature: string | undefined,
  secretKey: string,
): boolean => {
  if (!signature || !secretKey) return false;
  const expected = crypto
    .createHmac('sha256', secretKey)
    .update(rawBody, 'utf8')
    .digest('base64');
  const sigBuf = Buffer.from(signature, 'utf8');
  const expBuf = Buffer.from(expected, 'utf8');
  if (sigBuf.length !== expBuf.length) return false;
  return crypto.timingSafeEqual(sigBuf, expBuf);
};

// Ödeme planları (fiyat her zaman sunucu tarafından belirlenir)
export const PLANS: Record<string, { price: string; name: string }> = {
  monthly: { price: '50.00', name: 'Aylık Supporter' },
  yearly: { price: '300.00', name: 'Yıllık Supporter' },
  onetime: { price: '100.00', name: 'Tek Seferlik Bağış' },
};

export interface MarketCatalogItem {
  id: string;
  name: string;
  price: number;
  isFree: boolean;
  itemType: string;
}

// Sunucu tarafı güvenilir market kataloğu (statik uygulama ürünleri için fiyat doğrulaması)
export const MARKET_CATALOG: Record<string, MarketCatalogItem> = {
  bg_001: { id: 'bg_001', name: 'Mor Dalga', price: 10, isFree: false, itemType: 'profileBackground' },
  bg_002: { id: 'bg_002', name: 'Koyu Izgara', price: 10, isFree: false, itemType: 'profileBackground' },
  bg_003: { id: 'bg_003', name: 'Gece Gökyüzü', price: 10, isFree: false, itemType: 'profileBackground' },
  bg_004: { id: 'bg_004', name: 'Mavi Gradient', price: 10, isFree: false, itemType: 'profileBackground' },
  bg_005: { id: 'bg_005', name: 'Karanlık Nokta', price: 10, isFree: false, itemType: 'profileBackground' },
  bg_006: { id: 'bg_006', name: 'Neon Şehir', price: 25, isFree: false, itemType: 'profileBackground' },
  bg_007: { id: 'bg_007', name: 'Uzay Gemisi', price: 25, isFree: false, itemType: 'profileBackground' },
  bg_008: { id: 'bg_008', name: 'Kristal Mağara', price: 25, isFree: false, itemType: 'profileBackground' },
  bg_009: { id: 'bg_009', name: 'Dijital Matrix', price: 25, isFree: false, itemType: 'profileBackground' },
  bg_010: { id: 'bg_010', name: 'Altın Dalga', price: 25, isFree: false, itemType: 'profileBackground' },
  bg_011: { id: 'bg_011', name: 'Galaksi Spirali', price: 50, isFree: false, itemType: 'profileBackground' },
  bg_012: { id: 'bg_012', name: 'Ateş ve Buz', price: 50, isFree: false, itemType: 'profileBackground' },
  bg_013: { id: 'bg_013', name: 'Holografik', price: 50, isFree: false, itemType: 'profileBackground' },
  bg_014: { id: 'bg_014', name: 'Sihirli Orman', price: 50, isFree: false, itemType: 'profileBackground' },
  bg_015: { id: 'bg_015', name: 'Elektrik Fırtınası', price: 50, isFree: false, itemType: 'profileBackground' },
  bg_016: { id: 'bg_016', name: 'Ejderha Sarayı', price: 100, isFree: false, itemType: 'profileBackground' },
  bg_017: { id: 'bg_017', name: 'Kara Delik', price: 100, isFree: false, itemType: 'profileBackground' },
  bg_018: { id: 'bg_018', name: 'Zafer Tahtı', price: 100, isFree: false, itemType: 'profileBackground' },
  bg_019: { id: 'bg_019', name: 'Kuantum Alanı', price: 100, isFree: false, itemType: 'profileBackground' },
  bg_020: { id: 'bg_020', name: 'Tanrısal Işık', price: 100, isFree: false, itemType: 'profileBackground' },
  effect_001: { id: 'effect_001', name: 'Parıltı', price: 10, isFree: false, itemType: 'profileEffect' },
  effect_002: { id: 'effect_002', name: 'Yıldızlar', price: 10, isFree: false, itemType: 'profileEffect' },
  effect_003: { id: 'effect_003', name: 'Ateş Halkası', price: 25, isFree: false, itemType: 'profileEffect' },
  effect_004: { id: 'effect_004', name: 'Kar Taneleri', price: 25, isFree: false, itemType: 'profileEffect' },
  effect_005: { id: 'effect_005', name: 'Kalp Yağmuru', price: 25, isFree: false, itemType: 'profileEffect' },
  effect_006: { id: 'effect_006', name: 'Neon Halo', price: 50, isFree: false, itemType: 'profileEffect' },
  effect_007: { id: 'effect_007', name: 'Elektrik Şarjı', price: 50, isFree: false, itemType: 'profileEffect' },
  effect_008: { id: 'effect_008', name: 'Konfeti Patlaması', price: 50, isFree: false, itemType: 'profileEffect' },
  effect_009: { id: 'effect_009', name: 'Aurora', price: 100, isFree: false, itemType: 'profileEffect' },
  effect_010: { id: 'effect_010', name: 'Ejderha Alevi', price: 100, isFree: false, itemType: 'profileEffect' },
};

const getCallbackUrl = (): string => {
  const projectId = process.env.GCLOUD_PROJECT || process.env.GCP_PROJECT || 'ghost-chat-ae9f9';
  return `https://us-central1-${projectId}.cloudfunctions.net/iyzicoWebhook`;
};

const buildCheckoutRequest = (params: {
  conversationId: string;
  price: string;
  userId: string;
  userName: string;
  userEmail: string;
  clientIp: string;
  basketItemId: string;
  basketItemName: string;
  category2: string;
}): Record<string, unknown> => {
  const nameParts = String(params.userName).trim().split(/\s+/);
  return {
    locale: Iyzipay.LOCALE.TR,
    conversationId: params.conversationId,
    price: params.price,
    paidPrice: params.price,
    currency: Iyzipay.CURRENCY.TRY,
    basketId: `basket_${params.userId}_${Date.now()}`,
    paymentGroup: Iyzipay.PAYMENT_GROUP.PRODUCT,
    callbackUrl: getCallbackUrl(),
    enabledInstallments: [1],
    buyer: {
      id: params.userId,
      name: nameParts[0] || 'Ghost',
      surname: nameParts.slice(1).join(' ') || 'User',
      gsmNumber: '+905555555555',
      email: params.userEmail,
      identityNumber: '11111111111',
      registrationAddress: 'Ghost Chat User',
      ip: params.clientIp || '127.0.0.1',
      city: 'Istanbul',
      country: 'Turkey',
      zipCode: '34000',
    },
    shippingAddress: {
      contactName: params.userName,
      city: 'Istanbul',
      country: 'Turkey',
      address: 'Ghost Chat Digital Product',
      zipCode: '34000',
    },
    billingAddress: {
      contactName: params.userName,
      city: 'Istanbul',
      country: 'Turkey',
      address: 'Ghost Chat Digital Product',
      zipCode: '34000',
    },
    basketItems: [
      {
        id: params.basketItemId,
        name: params.basketItemName,
        category1: 'Digital',
        category2: params.category2,
        itemType: Iyzipay.BASKET_ITEM_TYPE.VIRTUAL,
        price: params.price,
      },
    ],
  };
};

export const resolveMarketItem = async (
  db: FirebaseFirestore.Firestore,
  itemId: string,
): Promise<MarketCatalogItem | null> => {
  const marketDoc = await db.collection('marketplace').doc(itemId).get();
  if (marketDoc.exists) {
    const docData = marketDoc.data() || {};
    const rawPrice = Number(docData.price ?? 0);
    const isFree = docData.isFree === true || rawPrice <= 0;
    return {
      id: itemId,
      name: typeof docData.name === 'string' && docData.name.trim()
        ? docData.name.trim()
        : itemId,
      price: Number.isFinite(rawPrice) ? rawPrice : 0,
      isFree,
      itemType: typeof docData.type === 'string'
        ? docData.type
        : typeof docData.itemType === 'string'
          ? docData.itemType
          : 'profileBackground',
    };
  }
  return MARKET_CATALOG[itemId] || null;
};

/**
 * İyzico supporter ödeme isteği oluştur
 */
export const createIyzicoPayment = functions.https.onCall(async (data, context) => {
  try {
    if (!context.auth) {
      throw new functions.https.HttpsError('unauthenticated', 'Kullanıcı giriş yapmamış.');
    }

    const { planId, userId, userEmail, userName } = data || {};
    if (!planId || !userId || !userEmail || !userName) {
      throw new functions.https.HttpsError('invalid-argument', 'Eksik parametreler.');
    }

    // Başka kullanıcı adına ödeme oluşturulmasını engelle
    if (context.auth.uid !== userId) {
      throw new functions.https.HttpsError(
        'permission-denied',
        'Yalnızca kendi hesabınız için ödeme oluşturabilirsiniz.',
      );
    }

    if (typeof planId !== 'string' || !PLANS[planId]) {
      throw new functions.https.HttpsError('invalid-argument', 'Geçersiz plan ID.');
    }

    const plan = PLANS[planId];
    const conversationId = `ghost_${userId}_${Date.now()}`;
    const iyzico = getIyzicoClient();

    const request = buildCheckoutRequest({
      conversationId,
      price: plan.price,
      userId,
      userName,
      userEmail,
      clientIp: context.rawRequest?.ip || '127.0.0.1',
      basketItemId: planId,
      basketItemName: plan.name,
      category2: 'Supporter Badge',
    });

    const result: any = await new Promise((resolve, reject) => {
      iyzico.checkoutFormInitialize.create(request, (err: any, res: any) => {
        if (err) reject(err);
        else resolve(res);
      });
    });

    if (result.status === 'success') {
      await admin.firestore().collection('payments').doc(result.token).set({
        type: 'supporter',
        userId,
        planId,
        planName: plan.name,
        price: plan.price,
        conversationId,
        token: result.token,
        status: 'pending',
        createdAt: admin.firestore.FieldValue.serverTimestamp(),
      });

      return {
        success: true,
        checkoutFormUrl: result.paymentPageUrl,
        token: result.token,
      };
    }

    throw new functions.https.HttpsError('internal', result.errorMessage || 'İyzico hatası');
  } catch (error: any) {
    if (error instanceof functions.https.HttpsError) throw error;
    functions.logger.error('❌ createIyzicoPayment hatası:', error);
    throw new functions.https.HttpsError('internal', error.message || 'Ödeme oluşturulamadı');
  }
});

export interface CreateMarketPaymentDeps {
  db: FirebaseFirestore.Firestore;
  createCheckoutForm: (request: Record<string, unknown>) => Promise<any>;
  serverTimestamp: () => unknown;
}

export const handleCreateMarketPayment = async (
  data: Record<string, unknown> | undefined,
  auth: AuthContextLike | null | undefined,
  clientIp: string,
  deps: CreateMarketPaymentDeps,
): Promise<{ success: true; checkoutFormUrl: string; token: string }> => {
  if (!auth) {
    throw new functions.https.HttpsError('unauthenticated', 'Kullanıcı giriş yapmamış.');
  }

  const itemId = typeof data?.itemId === 'string' ? data.itemId.trim() : '';
  const userId = typeof data?.userId === 'string' ? data.userId.trim() : '';
  const userEmail = typeof data?.userEmail === 'string' ? data.userEmail.trim() : '';
  const userName = typeof data?.userName === 'string' ? data.userName.trim() : '';

  if (!itemId || !userId || !userEmail || !userName) {
    throw new functions.https.HttpsError('invalid-argument', 'Eksik parametreler.');
  }

  if (auth.uid !== userId) {
    throw new functions.https.HttpsError(
      'permission-denied',
      'Yalnızca kendi hesabınız için ödeme oluşturabilirsiniz.',
    );
  }

  const item = await resolveMarketItem(deps.db, itemId);
  if (!item) {
    throw new functions.https.HttpsError('not-found', 'Market ürünü bulunamadı.');
  }
  if (item.isFree || item.price <= 0) {
    throw new functions.https.HttpsError(
      'invalid-argument',
      'Ücretsiz ürünler için ödeme oluşturulmaz.',
    );
  }

  const formattedPrice = item.price.toFixed(2);
  const conversationId = `ghost_mkt_${userId}_${Date.now()}`;
  const request = buildCheckoutRequest({
    conversationId,
    price: formattedPrice,
    userId,
    userName,
    userEmail,
    clientIp,
    basketItemId: item.id,
    basketItemName: item.name,
    category2: 'Market Item',
  });

  const result = await deps.createCheckoutForm(request);
  if (result?.status === 'success' && result?.token && result?.paymentPageUrl) {
    await deps.db.collection('payments').doc(String(result.token)).set({
      type: 'market',
      itemId: item.id,
      itemName: item.name,
      itemType: item.itemType,
      userId,
      price: formattedPrice,
      conversationId,
      token: String(result.token),
      status: 'pending',
      createdAt: deps.serverTimestamp(),
    });

    return {
      success: true,
      checkoutFormUrl: String(result.paymentPageUrl),
      token: String(result.token),
    };
  }

  throw new functions.https.HttpsError(
    'internal',
    result?.errorMessage || 'İyzico market ödeme hatası',
  );
};

/**
 * İyzico market ürünü ödeme isteği oluştur (fiyat yalnızca sunucuda çözülür)
 */
export const createMarketPayment = functions.https.onCall(async (data, context) => {
  try {
    const iyzico = getIyzicoClient();
    return await handleCreateMarketPayment(
      data as Record<string, unknown> | undefined,
      context.auth as AuthContextLike | undefined,
      context.rawRequest?.ip || '127.0.0.1',
      {
        db: admin.firestore(),
        createCheckoutForm: (request) =>
          new Promise((resolve, reject) => {
            iyzico.checkoutFormInitialize.create(request, (err: any, res: any) => {
              if (err) reject(err);
              else resolve(res);
            });
          }),
        serverTimestamp: () => admin.firestore.FieldValue.serverTimestamp(),
      },
    );
  } catch (error: any) {
    if (error instanceof functions.https.HttpsError) throw error;
    functions.logger.error('❌ createMarketPayment hatası:', error);
    throw new functions.https.HttpsError('internal', error.message || 'Market ödemesi oluşturulamadı');
  }
});

export interface WebhookDeps {
  db: FirebaseFirestore.Firestore;
  secretKey: string;
  retrieveCheckoutForm: (token: string) => Promise<any>;
  serverTimestamp: () => unknown;
  arrayUnion: (val: string) => unknown;
}

export interface WebhookHttpResult {
  status: number;
  body: string;
}

export const handleIyzicoWebhook = async (
  params: {
    rawBody: string;
    signature: string | undefined;
    body: Record<string, unknown> | undefined;
  },
  deps: WebhookDeps,
): Promise<WebhookHttpResult> => {
  if (!verifyWebhookSignature(params.rawBody, params.signature, deps.secretKey)) {
    return { status: 403, body: 'Invalid signature' };
  }

  const token = params.body?.token;
  if (
    !token ||
    typeof token !== 'string' ||
    token.length > 200 ||
    /\s|\.\.|\//.test(token)
  ) {
    return { status: 400, body: 'Token eksik' };
  }

  const paymentRef = deps.db.collection('payments').doc(token);
  const paymentDoc = await paymentRef.get();

  if (!paymentDoc.exists || !paymentDoc.data()) {
    return { status: 404, body: 'Payment not found' };
  }

  const result = await deps.retrieveCheckoutForm(token);

  if (result?.status === 'success' && result?.paymentStatus === 'SUCCESS') {
    const outcome = await deps.db.runTransaction(async (tx) => {
      const txDoc = await tx.get(paymentRef);
      const txData = txDoc.data();
      if (!txDoc.exists || !txData) {
        return 'not_found';
      }
      if (txData.status === 'success') {
        return 'already_processed';
      }

      const expectedPrice = Number(txData.price);
      const paidPrice = Number(result.paidPrice);
      if (
        result.currency !== 'TRY' ||
        (Number.isFinite(expectedPrice) &&
          (!Number.isFinite(paidPrice) || paidPrice < expectedPrice))
      ) {
        return 'mismatch';
      }

      const userId = String(txData.userId || '');
      if (!userId) {
        throw new Error('Payment document missing userId');
      }

      if (txData.type === 'market') {
        const itemId = String(txData.itemId || '');
        if (!itemId) {
          throw new Error('Market payment document missing itemId');
        }
        const invRef = deps.db
          .collection('users')
          .doc(userId)
          .collection('inventory')
          .doc(itemId);
        const invSnap = await tx.get(invRef);
        if (!invSnap.exists) {
          tx.set(invRef, {
            itemId,
            userId,
            purchasedAt: new Date().toISOString(),
            equipped: false,
            isFree: false,
            ...(typeof txData.itemType === 'string' ? { itemType: txData.itemType } : {}),
            paymentToken: token,
          });
        }
      } else {
        const userRef = deps.db.collection('users').doc(userId);
        const userSnap = await tx.get(userRef);
        if (userSnap.exists) {
          const userData = userSnap.data() || {};
          const existingBadge =
            typeof userData.badge === 'string' ? userData.badge.trim() : '';
          const nextBadge = existingBadge ? existingBadge : 'SUPPORTER';
          tx.update(userRef, {
            badge: nextBadge,
            badges: deps.arrayUnion('SUPPORTER'),
            supporterSince: deps.serverTimestamp(),
            supporterPlan: txData.planId || null,
          });
        }
      }

      tx.update(paymentRef, {
        status: 'success',
        paymentId: result.paymentId || null,
        completedAt: deps.serverTimestamp(),
      });
      return 'processed';
    });

    if (outcome === 'not_found') {
      return { status: 404, body: 'Payment not found' };
    }
    if (outcome === 'mismatch') {
      return { status: 400, body: 'Payment amount or currency mismatch' };
    }
    return { status: 200, body: 'OK' };
  }

  await deps.db.runTransaction(async (tx) => {
    const txDoc = await tx.get(paymentRef);
    const txData = txDoc.data();
    if (!txDoc.exists || !txData) return;
    if (txData.status === 'success') return;
    tx.update(paymentRef, {
      status: 'failed',
      errorMessage: result?.errorMessage || 'Payment failed',
      failedAt: deps.serverTimestamp(),
    });
  });

  return { status: 200, body: 'FAILED' };
};

/**
 * İyzico webhook - HMAC-SHA256 imza doğrulamalı
 */
export const iyzicoWebhook = functions.https.onRequest(async (req, res) => {
  try {
    const signature = req.headers['x-iyzico-signature'] as string | undefined;
    const rawBody = req.rawBody ? req.rawBody.toString('utf8') : JSON.stringify(req.body);
    const secretKey = process.env.IYZICO_SECRET_KEY || '';

    const outcome = await handleIyzicoWebhook(
      {
        rawBody,
        signature,
        body: req.body as Record<string, unknown> | undefined,
      },
      {
        db: admin.firestore(),
        secretKey,
        retrieveCheckoutForm: (token) => {
          const iyzico = getIyzicoClient();
          return new Promise((resolve, reject) => {
            iyzico.checkoutForm.retrieve({ token }, (err: any, resData: any) => {
              if (err) reject(err);
              else resolve(resData);
            });
          });
        },
        serverTimestamp: () => admin.firestore.FieldValue.serverTimestamp(),
        arrayUnion: (val: string) => admin.firestore.FieldValue.arrayUnion(val),
      },
    );

    if (outcome.status === 403) {
      functions.logger.warn('🔒 İyzico webhook geçersiz imza');
    }
    res.status(outcome.status).send(outcome.body);
  } catch (error: any) {
    functions.logger.error('❌ Webhook hatası:', error);
    res.status(500).send('Internal error');
  }
});

/**
 * Supporter durumunu kontrol et (yalnızca kendi hesabı veya admin)
 */
export const checkSupporterStatus = functions.https.onCall(async (data, context) => {
  if (!context.auth) {
    throw new functions.https.HttpsError('unauthenticated', 'Giriş yapılmamış');
  }

  const targetUid = data?.userId || context.auth.uid;
  const callerAdmin = isCallerAdmin(context.auth as AuthContextLike);
  if (targetUid !== context.auth.uid && !callerAdmin) {
    throw new functions.https.HttpsError(
      'permission-denied',
      'Başka kullanıcının supporter durumunu sorgulayamazsınız.',
    );
  }

  const userDoc = await admin.firestore().collection('users').doc(targetUid).get();
  const userData = userDoc.data() || {};
  const badgeVal = userData.badge;
  const badgesArr = Array.isArray(userData.badges) ? userData.badges : [];
  const isSupporter = badgesArr.includes('SUPPORTER') ||
    (Array.isArray(badgeVal)
      ? badgeVal.includes('SUPPORTER')
      : String(badgeVal || '').includes('SUPPORTER'));

  return {
    isSupporter,
    supporterSince: userData.supporterSince || null,
    supporterPlan: userData.supporterPlan || null,
  };
});

/**
 * Yönetici yetkisi (Firebase Custom Claim) atama - yalnızca mevcut admin çağırabilir.
 */
export const setAdminRole = functions.https.onCall(async (data, context) => {
  if (!context.auth) {
    throw new functions.https.HttpsError('unauthenticated', 'Giriş yapılmamış.');
  }
  if (!isCallerAdmin(context.auth as AuthContextLike)) {
    throw new functions.https.HttpsError(
      'permission-denied',
      'Bu işlem için admin yetkisi gerekir.',
    );
  }

  const { targetUid, isAdmin } = data || {};
  if (!targetUid || typeof targetUid !== 'string' || typeof isAdmin !== 'boolean') {
    throw new functions.https.HttpsError('invalid-argument', 'targetUid ve isAdmin zorunludur.');
  }

  await admin.auth().setCustomUserClaims(targetUid, {
    admin: isAdmin,
    role: isAdmin ? 'admin' : 'user',
  });

  return { success: true, targetUid, isAdmin };
});

/**
 * Kapalı uygulamaya FCM. İstemci push_queue belgesi yazar; jetonlar
 * users/{uid}/private/push.tokens içindedir.
 */
export const dispatchPushQueue = functions.firestore
  .document('push_queue/{pushId}')
  .onCreate(async (snap) => {
    const data = snap.data() || {};
    const targetUid = typeof data.targetUid === 'string' ? data.targetUid : '';
    const title = typeof data.title === 'string' ? data.title.slice(0, 120) : 'GHOST CHAT';
    const body = typeof data.body === 'string' ? data.body.slice(0, 240) : '';
    try {
      if (!targetUid) return;
      const tokenDoc = await admin.firestore()
        .doc(`users/${targetUid}/private/push`)
        .get();
      const raw = tokenDoc.get('tokens');
      const tokens = raw && typeof raw === 'object'
        ? Object.keys(raw as Record<string, unknown>).filter((t) => t.length > 0)
        : [];
      if (tokens.length > 0) {
        const response = await admin.messaging().sendEachForMulticast({
          tokens,
          notification: { title, body },
          data: {
            title,
            body,
            targetUid,
          },
          android: {
            priority: 'high',
            notification: { channelId: 'ghost_chat_messages' },
          },
          apns: {
            payload: { aps: { sound: 'default' } },
          },
        });
        const stale: string[] = [];
        response.responses.forEach((item, index) => {
          const code = item.error?.code || '';
          if (
            code === 'messaging/registration-token-not-registered' ||
            code === 'messaging/invalid-registration-token'
          ) {
            stale.push(tokens[index]);
          }
        });
        if (stale.length > 0 && raw && typeof raw === 'object') {
          const next = { ...(raw as Record<string, unknown>) };
          for (const token of stale) delete next[token];
          await tokenDoc.ref.set({ tokens: next }, { merge: true });
        }
      }
    } catch (error) {
      functions.logger.error('dispatchPushQueue', error);
    } finally {
      await snap.ref.delete().catch(() => undefined);
    }
  });

export interface GhostWebhookDeps {
  db: FirebaseFirestore.Firestore;
  serverTimestamp: () => unknown;
  generateId?: () => string;
}

export const handleGhostWebhook = async (
  params: {
    method: string;
    body: Record<string, unknown> | undefined;
  },
  deps: GhostWebhookDeps,
): Promise<{ status: number; body: string | Record<string, unknown> }> => {
  if (params.method !== 'POST') {
    return { status: 405, body: 'POST' };
  }

  const token = String(params.body?.token || '');
  const text = String(params.body?.text || '').trim();
  if (token.length < 20 || token.length > 200 || text.length < 1 || text.length > 2000) {
    return { status: 400, body: 'bad' };
  }

  const tokenHash = crypto.createHash('sha256').update(token, 'utf8').digest('hex');
  const snap = await deps.db
    .collection('channel_webhooks')
    .where('tokenHash', '==', tokenHash)
    .limit(1)
    .get();
  if (snap.empty) {
    return { status: 404, body: 'no' };
  }

  const hook = snap.docs[0].data();
  const channelId = String(hook.channelId || '');
  const name = String(hook.name || 'Webhook').slice(0, 80);
  if (!channelId) {
    return { status: 404, body: 'no' };
  }

  const channelDoc = await deps.db.collection('channels').doc(channelId).get();
  if (!channelDoc.exists) {
    return { status: 404, body: 'channel not found' };
  }

  const id = `cmsg_hook_${(deps.generateId || crypto.randomUUID)()}`;
  await deps.db.collection('channel_messages').doc(id).set({
    id,
    channelId,
    text,
    senderUid: 'webhook',
    senderUsername: name,
    createdAt: deps.serverTimestamp(),
  });

  return { status: 200, body: { ok: true, id } };
};

/**
 * Kanal webhook'u. Anahtar yalnızca hash olarak durur.
 * Gövde: { token, text }
 */
export const ghostWebhook = functions.https.onRequest(async (req, res) => {
  try {
    const outcome = await handleGhostWebhook(
      {
        method: req.method,
        body: req.body as Record<string, unknown> | undefined,
      },
      {
        db: admin.firestore(),
        serverTimestamp: () => admin.firestore.FieldValue.serverTimestamp(),
      },
    );
    if (typeof outcome.body === 'string') {
      res.status(outcome.status).send(outcome.body);
    } else {
      res.status(outcome.status).json(outcome.body);
    }
  } catch (error: any) {
    functions.logger.error('❌ ghostWebhook hatası:', error);
    res.status(500).send('Internal error');
  }
});

const toBase64Url = (input: string | Buffer): string =>
  Buffer.from(input)
    .toString('base64')
    .replace(/=/g, '')
    .replace(/\+/g, '-')
    .replace(/\//g, '_');

export const signLivekitJwt = (params: {
  apiKey: string;
  apiSecret: string;
  identity: string;
  name?: string;
  room: string;
  ttlSeconds?: number;
  nowSec?: number;
}): string => {
  const now = params.nowSec ?? Math.floor(Date.now() / 1000);
  const ttl = params.ttlSeconds ?? 3600;
  const header = toBase64Url(JSON.stringify({ alg: 'HS256', typ: 'JWT' }));
  const payloadObj: Record<string, unknown> = {
    iss: params.apiKey,
    sub: params.identity,
    jti: params.identity,
    iat: now,
    nbf: now,
    exp: now + ttl,
    video: {
      roomJoin: true,
      room: params.room,
      canPublish: true,
      canSubscribe: true,
      canPublishData: true,
    },
  };
  if (params.name && params.name.trim()) {
    payloadObj.name = params.name.trim().slice(0, 80);
  }
  const payload = toBase64Url(JSON.stringify(payloadObj));
  const signingInput = `${header}.${payload}`;
  const sig = toBase64Url(
    crypto.createHmac('sha256', params.apiSecret).update(signingInput, 'utf8').digest(),
  );
  return `${signingInput}.${sig}`;
};

export const verifyLivekitRoomAccess = async (
  db: FirebaseFirestore.Firestore,
  auth: AuthContextLike,
  room: string,
): Promise<void> => {
  if (room.startsWith('call_')) {
    const callId = room.slice('call_'.length);
    if (!callId) {
      throw new functions.https.HttpsError('invalid-argument', 'Geçersiz çağrı odası.');
    }
    const callSnap = await db.collection('calls').doc(callId).get();
    if (!callSnap.exists) {
      throw new functions.https.HttpsError('not-found', 'Çağrı odası bulunamadı.');
    }
    const callData = callSnap.data() || {};
    if (callData.callerUid !== auth.uid && callData.receiverUid !== auth.uid) {
      throw new functions.https.HttpsError(
        'permission-denied',
        'Bu çağrı odasına erişim yetkiniz yok.',
      );
    }
    return;
  }

  const chanSnap = await db.collection('channels').doc(room).get();
  if (!chanSnap.exists) {
    throw new functions.https.HttpsError('not-found', 'Ses kanalı bulunamadı.');
  }
  const chanData = chanSnap.data() || {};
  const serverId = typeof chanData.serverId === 'string' ? chanData.serverId : '';
  if (!serverId) {
    throw new functions.https.HttpsError('permission-denied', 'Kanal sunucu bilgisi eksik.');
  }
  if (typeof chanData.world === 'string' && chanData.world.trim().length > 0 && !isCallerAdmin(auth)) {
    throw new functions.https.HttpsError(
      'permission-denied',
      '3D ses odası yalnızca yönetici önizlemesine açıktır.',
    );
  }

  const srvSnap = await db.collection('servers').doc(serverId).get();
  if (!srvSnap.exists) {
    throw new functions.https.HttpsError('not-found', 'Sunucu bulunamadı.');
  }
  const srvData = srvSnap.data() || {};
  const bannedIds = Array.isArray(srvData.bannedIds) ? srvData.bannedIds : [];
  if (bannedIds.includes(auth.uid)) {
    throw new functions.https.HttpsError('permission-denied', 'Bu sunucudan yasaklandınız.');
  }
  if (srvData.ownerId === auth.uid || isCallerAdmin(auth)) {
    return;
  }
  const memberSnap = await db.collection('server_members').doc(`${serverId}_${auth.uid}`).get();
  if (!memberSnap.exists) {
    throw new functions.https.HttpsError(
      'permission-denied',
      'Bu ses kanalına erişim için sunucu üyesi olmalısınız.',
    );
  }
};

export interface CreateLivekitTokenDeps {
  db: FirebaseFirestore.Firestore;
  apiKey: string;
  apiSecret: string;
  sfuUrl: string;
  nowSec?: () => number;
}

export const handleCreateLivekitToken = async (
  data: Record<string, unknown> | undefined,
  auth: AuthContextLike | null | undefined,
  deps: CreateLivekitTokenDeps,
): Promise<{ token: string; url: string; room: string; identity: string }> => {
  if (!auth || !auth.uid) {
    throw new functions.https.HttpsError('unauthenticated', 'Kullanıcı giriş yapmamış.');
  }

  const room = typeof data?.room === 'string' ? data.room.trim() : '';
  if (!room || room.length > 128 || !/^[a-zA-Z0-9_-]+$/.test(room)) {
    throw new functions.https.HttpsError('invalid-argument', 'Geçersiz LiveKit oda adı.');
  }

  const apiKey = deps.apiKey.trim();
  const apiSecret = deps.apiSecret.trim();
  if (!apiKey || !apiSecret) {
    throw new functions.https.HttpsError(
      'failed-precondition',
      'LIVEKIT_API_KEY veya LIVEKIT_API_SECRET ortam değişkeni yapılandırılmamış.',
    );
  }

  await verifyLivekitRoomAccess(deps.db, auth, room);

  const name = typeof data?.name === 'string' ? data.name.trim() : '';
  const token = signLivekitJwt({
    apiKey,
    apiSecret,
    identity: auth.uid,
    name: name || undefined,
    room,
    nowSec: deps.nowSec ? deps.nowSec() : undefined,
  });

  return {
    token,
    url: deps.sfuUrl,
    room,
    identity: auth.uid,
  };
};

const getLivekitDeps = (): CreateLivekitTokenDeps => ({
  db: admin.firestore(),
  apiKey: process.env.LIVEKIT_API_KEY || '',
  apiSecret: process.env.LIVEKIT_API_SECRET || '',
  sfuUrl: process.env.LIVEKIT_URL || 'wss://ghost-chat-9ek9qk4e.livekit.cloud',
});

/**
 * Doğrulanmış LiveKit SFU oda jetonu üretir (Callable).
 * `LIVEKIT_API_KEY` / `LIVEKIT_API_SECRET` yoksa `failed-precondition` döner.
 */
export const createLivekitToken = functions.runWith({ secrets: livekitSecrets }).https.onCall(async (data, context) => {
  try {
    return await handleCreateLivekitToken(
      data as Record<string, unknown> | undefined,
      context.auth as AuthContextLike | undefined,
      getLivekitDeps(),
    );
  } catch (error: any) {
    if (error instanceof functions.https.HttpsError) throw error;
    functions.logger.error('❌ createLivekitToken hatası:', error);
    throw new functions.https.HttpsError('internal', error.message || 'LiveKit jetonu üretilemedi');
  }
});

const httpsErrorCodeToStatus = (code: string): number => {
  switch (code) {
  case 'unauthenticated':
    return 401;
  case 'permission-denied':
    return 403;
  case 'invalid-argument':
    return 400;
  case 'not-found':
    return 404;
  case 'failed-precondition':
    return 503;
  default:
    return 500;
  }
};

/**
 * Doğrulanmış LiveKit SFU oda jetonu HTTP uç noktası (`Authorization: Bearer <idToken>`).
 * `LIVEKIT_API_KEY` / `LIVEKIT_API_SECRET` yoksa 503 döner.
 */
export const livekitToken = functions.runWith({ secrets: livekitSecrets }).https.onRequest(async (req, res) => {
  if (req.method !== 'POST') {
    res.status(405).json({ error: 'method-not-allowed' });
    return;
  }
  try {
    const authHeader = String(req.headers.authorization || '');
    const match = /^Bearer\s+(.+)$/i.exec(authHeader.trim());
    if (!match) {
      res.status(401).json({ error: 'unauthenticated' });
      return;
    }
    let decoded: admin.auth.DecodedIdToken;
    try {
      decoded = await admin.auth().verifyIdToken(match[1]);
    } catch {
      res.status(401).json({ error: 'unauthenticated' });
      return;
    }
    const auth: AuthContextLike = {
      uid: decoded.uid,
      token: decoded as unknown as AuthContextLike['token'],
    };
    const result = await handleCreateLivekitToken(
      req.body as Record<string, unknown> | undefined,
      auth,
      getLivekitDeps(),
    );
    res.status(200).json(result);
  } catch (error: any) {
    if (error instanceof functions.https.HttpsError) {
      res.status(httpsErrorCodeToStatus(error.code)).json({
        error: error.code,
        message: error.message,
      });
      return;
    }
    functions.logger.error('❌ livekitToken hatası:', error);
    res.status(500).json({ error: 'internal' });
  }
});

const requireGameServerMember = async (serverId: string, uid: string) => {
  const serverRef = admin.firestore().doc(`servers/${serverId}`);
  const memberRef = admin.firestore().doc(`server_members/${serverId}_${uid}`);
  const [server, member] = await Promise.all([serverRef.get(), memberRef.get()]);
  if (!server.exists || (server.data()?.ownerId !== uid && !member.exists)) {
    throw new functions.https.HttpsError('permission-denied', 'Bu sunucunun üyesi değilsin.');
  }
};

/**
 * Okey / 101 / Tavla masası için sunucu tarafında doğrulanan işlemler.
 * Gizli taşlar ve zar durumu yalnızca Admin SDK'nın okuyabildiği game_data'da tutulur.
 */
export const serverGameAction = functions.https.onCall(async (data, context) => {
  if (!context.auth?.uid) {
    throw new functions.https.HttpsError('unauthenticated', 'Giriş yapmalısın.');
  }
  const uid = context.auth.uid;
  const serverId = typeof data?.serverId === 'string' ? data.serverId : '';
  const eventId = typeof data?.eventId === 'string' ? data.eventId : '';
  const action = typeof data?.action === 'string' ? data.action : '';
  if (!/^[A-Za-z0-9_-]{1,128}$/.test(serverId) ||
      !/^[A-Za-z0-9_-]{1,128}$/.test(eventId) || !action) {
    throw new functions.https.HttpsError('invalid-argument', 'Oyun işlemi eksik.');
  }
  await requireGameServerMember(serverId, uid);
  const db = admin.firestore();
  const eventRef = db.doc(`servers/${serverId}/game_events/${eventId}`);
  const stateRef = db.doc(`servers/${serverId}/game_data/${eventId}`);
  const eventSnap = await eventRef.get();
  if (!eventSnap.exists) throw new functions.https.HttpsError('not-found', 'Etkinlik bulunamadı.');
  const event = eventSnap.data()!;
  const seatCount = event.game === 'tavla' ? 2 : 4;

  if (action === 'join') {
    return db.runTransaction(async (tx) => {
      const latest = await tx.get(eventRef);
      if (!latest.exists) throw new functions.https.HttpsError('not-found', 'Etkinlik bulunamadı.');
      const current = latest.data()!;
      if (current.status !== 'open') throw new functions.https.HttpsError('failed-precondition', 'Masa artık açık değil.');
      const seated = Array.isArray(current.playerUids) ? current.playerUids as string[] : [];
      if (seated.includes(uid)) return { playerUids: seated };
      if (seated.length >= seatCount) throw new functions.https.HttpsError('resource-exhausted', 'Masa dolu.');
      const updated = [...seated, uid];
      tx.update(eventRef, { playerUids: updated, updatedAt: admin.firestore.FieldValue.serverTimestamp() });
      return { playerUids: updated };
    });
  }

  if (action === 'leave') {
    return db.runTransaction(async (tx) => {
      const latest = await tx.get(eventRef);
      if (!latest.exists) return { playerUids: [] };
      const current = latest.data()!;
      if (current.hostUid === uid) throw new functions.https.HttpsError('failed-precondition', 'Ev sahibi masayı iptal etmeli.');
      if (current.status !== 'open') throw new functions.https.HttpsError('failed-precondition', 'Başlamış oyundan ayrılamazsın.');
      const seated = (current.playerUids as string[]).filter((player) => player !== uid);
      tx.update(eventRef, { playerUids: seated, updatedAt: admin.firestore.FieldValue.serverTimestamp() });
      return { playerUids: seated };
    });
  }

  if (action === 'cancel') {
    if (event.hostUid !== uid) throw new functions.https.HttpsError('permission-denied', 'Yalnızca ev sahibi iptal edebilir.');
    await db.runTransaction(async (tx) => {
      const latest = await tx.get(eventRef);
      if (!latest.exists) return;
      if (latest.data()?.status !== 'open') throw new functions.https.HttpsError('failed-precondition', 'Başlamış oyun iptal edilemez.');
      tx.update(eventRef, {
        status: 'cancelled',
        lastAction: 'Etkinlik ev sahibi tarafından iptal edildi',
        updatedAt: admin.firestore.FieldValue.serverTimestamp(),
      });
      tx.delete(stateRef);
    });
    return { cancelled: true };
  }

  if (action === 'start') {
    if (event.hostUid !== uid) throw new functions.https.HttpsError('permission-denied', 'Oyunu yalnızca ev sahibi başlatabilir.');
    return db.runTransaction(async (tx) => {
      const latest = await tx.get(eventRef);
      if (!latest.exists) throw new functions.https.HttpsError('not-found', 'Etkinlik bulunamadı.');
      const current = latest.data()!;
      const seated = Array.isArray(current.playerUids) ? current.playerUids as string[] : [];
      const maxPlayers = current.game === 'tavla' ? 2 : 4;
      if (current.status !== 'open' || seated.length !== maxPlayers) {
        throw new functions.https.HttpsError('failed-precondition', 'Masa dolmadan oyun başlayamaz.');
      }
      const game = current.game as GameId;
      if (!['okey_classic', 'okey_101', 'tavla'].includes(game)) {
        throw new functions.https.HttpsError('invalid-argument', 'Oyun türü desteklenmiyor.');
      }
      const initial = createGameState(game, seated);
      tx.create(stateRef, initial as unknown as FirebaseFirestore.DocumentData);
      tx.update(eventRef, {
        status: 'playing',
        startedAt: admin.firestore.FieldValue.serverTimestamp(),
        turnUid: initial.players[initial.turnIndex],
        lastAction: initial.lastAction || 'Oyun başladı',
        updatedAt: admin.firestore.FieldValue.serverTimestamp(),
      });
      return publicGameView(initial, uid);
    });
  }

  if (action === 'get' || action === 'move') {
    const result = await db.runTransaction(async (tx) => {
      const [latestEvent, latestState] = await Promise.all([tx.get(eventRef), tx.get(stateRef)]);
      if (!latestEvent.exists) throw new functions.https.HttpsError('not-found', 'Etkinlik bulunamadı.');
      const current = latestEvent.data()!;
      const seated = Array.isArray(current.playerUids) ? current.playerUids as string[] : [];
      if (!seated.includes(uid)) throw new functions.https.HttpsError('permission-denied', 'Bu masada koltuğun yok.');
      if ((current.status !== 'playing' && current.status !== 'finished') || !latestState.exists) {
        throw new functions.https.HttpsError('failed-precondition', 'Oyun henüz başlamadı.');
      }
      const state = latestState.data() as unknown as GameState;
      if (action === 'get') return publicGameView(state, uid);
      if (current.status !== 'playing') {
        throw new functions.https.HttpsError('failed-precondition', 'Oyun sona erdi.');
      }
      if (typeof data?.move !== 'object' || data.move == null) {
        throw new functions.https.HttpsError('invalid-argument', 'Hamle eksik.');
      }
      let updated: GameState;
      try {
        updated = applyGameAction(state, uid, data.move);
      } catch (error) {
        throw new functions.https.HttpsError('failed-precondition', error instanceof Error ? error.message : 'Geçersiz hamle.');
      }
      tx.set(stateRef, updated as unknown as FirebaseFirestore.DocumentData);
      tx.update(eventRef, {
        status: updated.status,
        turnUid: updated.status === 'finished' ? null : updated.players[updated.turnIndex],
        winnerUid: updated.status === 'finished' ? updated.winnerUid || null : null,
        lastAction: updated.lastAction || '',
        updatedAt: admin.firestore.FieldValue.serverTimestamp(),
      });
      return publicGameView(updated, uid);
    });
    return result;
  }

  throw new functions.https.HttpsError('invalid-argument', 'Bilinmeyen oyun işlemi.');
});
