import * as functions from 'firebase-functions';
import * as admin from 'firebase-admin';
import * as Iyzipay from 'iyzipay';
import * as crypto from 'crypto';

admin.initializeApp();

const getIyzicoSecret = (): string => {
  const secretKey = process.env.IYZICO_SECRET_KEY;
  if (!secretKey) {
    throw new functions.https.HttpsError(
      'failed-precondition',
      'IYZICO_SECRET_KEY ortam değişkeni yapılandırılmamış.'
    );
  }
  return secretKey;
};

const getIyzicoClient = () => {
  const apiKey = process.env.IYZICO_API_KEY;
  const secretKey = getIyzicoSecret();
  if (!apiKey) {
    throw new functions.https.HttpsError(
      'failed-precondition',
      'IYZICO_API_KEY ortam değişkeni yapılandırılmamış.'
    );
  }

  return new Iyzipay({
    apiKey,
    secretKey,
    uri: process.env.IYZICO_URI || 'https://sandbox-api.iyzipay.com',
  });
};

const verifyWebhookSignature = (
  rawBody: string,
  signature: string | undefined,
  secretKey: string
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
const PLANS: Record<string, { price: string; name: string }> = {
  monthly: { price: '50.00', name: 'Aylık Supporter' },
  yearly: { price: '300.00', name: 'Yıllık Supporter' },
  onetime: { price: '100.00', name: 'Tek Seferlik Bağış' },
};

/**
 * İyzico ödeme isteği oluştur
 */
export const createIyzicoPayment = functions.https.onCall(async (data, context) => {
  try {
    if (!context.auth) {
      throw new functions.https.HttpsError('unauthenticated', 'Kullanıcı giriş yapmamış.');
    }

    const { planId, userId, userEmail, userName } = data;
    if (!planId || !userId || !userEmail || !userName) {
      throw new functions.https.HttpsError('invalid-argument', 'Eksik parametreler.');
    }

    // Başka kullanıcı adına ödeme oluşturulmasını engelle
    if (context.auth.uid !== userId) {
      throw new functions.https.HttpsError(
        'permission-denied',
        'Yalnızca kendi hesabınız için ödeme oluşturabilirsiniz.'
      );
    }

    if (!PLANS[planId]) {
      throw new functions.https.HttpsError('invalid-argument', 'Geçersiz plan ID.');
    }

    const plan = PLANS[planId];
    const conversationId = `ghost_${userId}_${Date.now()}`;
    const iyzico = getIyzicoClient();

    const request: Record<string, unknown> = {
      locale: Iyzipay.LOCALE.TR,
      conversationId,
      price: plan.price,
      paidPrice: plan.price,
      currency: Iyzipay.CURRENCY.TRY,
      basketId: `basket_${userId}_${Date.now()}`,
      paymentGroup: Iyzipay.PAYMENT_GROUP.PRODUCT,
      callbackUrl: `https://us-central1-${process.env.GCLOUD_PROJECT}.cloudfunctions.net/iyzicoWebhook`,
      enabledInstallments: [1],
      buyer: {
        id: userId,
        name: String(userName).split(' ')[0] || 'Ghost',
        surname: String(userName).split(' ')[1] || 'User',
        gsmNumber: '+905555555555',
        email: userEmail,
        identityNumber: '11111111111',
        registrationAddress: 'Ghost Chat User',
        ip: context.rawRequest?.ip || '127.0.0.1',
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
      basketItems: [
        {
          id: planId,
          name: plan.name,
          category1: 'Digital',
          category2: 'Supporter Badge',
          itemType: Iyzipay.BASKET_ITEM_TYPE.VIRTUAL,
          price: plan.price,
        },
      ],
    };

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

/**
 * İyzico webhook - HMAC-SHA256 imza doğrulamalı
 */
export const iyzicoWebhook = functions.https.onRequest(async (req, res) => {
  try {
    const signature = req.headers['x-iyzico-signature'] as string | undefined;
    const rawBody = req.rawBody ? req.rawBody.toString('utf8') : JSON.stringify(req.body);
    const secretKey = process.env.IYZICO_SECRET_KEY || '';

    if (!verifyWebhookSignature(rawBody, signature, secretKey)) {
      functions.logger.warn('🔒 İyzico webhook geçersiz imza');
      res.status(403).send('Invalid signature');
      return;
    }

    const { token } = req.body;
    if (!token || typeof token !== 'string') {
      res.status(400).send('Token eksik');
      return;
    }

    const iyzico = getIyzicoClient();
    const result: any = await new Promise((resolve, reject) => {
      iyzico.checkoutForm.retrieve({ token }, (err: any, resData: any) => {
        if (err) reject(err);
        else resolve(resData);
      });
    });

    if (result.status === 'success' && result.paymentStatus === 'SUCCESS') {
      const paymentRef = admin.firestore().collection('payments').doc(token);
      const paymentDoc = await paymentRef.get();
      const paymentData = paymentDoc.data();

      if (!paymentData) {
        res.status(404).send('Payment not found');
        return;
      }

      if (paymentData.status !== 'success') {
        await grantSupporterBadge(paymentData.userId, paymentData.planId);
        await paymentRef.update({
          status: 'success',
          paymentId: result.paymentId,
          completedAt: admin.firestore.FieldValue.serverTimestamp(),
        });
      }

      res.status(200).send('OK');
      return;
    }

    await admin.firestore().collection('payments').doc(token).update({
      status: 'failed',
      errorMessage: result.errorMessage,
      failedAt: admin.firestore.FieldValue.serverTimestamp(),
    });
    res.status(200).send('FAILED');
  } catch (error: any) {
    functions.logger.error('❌ Webhook hatası:', error);
    res.status(500).send('Internal error');
  }
});

async function grantSupporterBadge(userId: string, planId: string): Promise<void> {
  const userRef = admin.firestore().collection('users').doc(userId);
  const userDoc = await userRef.get();
  if (!userDoc.exists) return;

  const userData = userDoc.data() || {};
  const currentBadges: unknown[] = Array.isArray(userData.badge)
    ? userData.badge
    : [];

  if (!currentBadges.includes('SUPPORTER')) {
    await userRef.update({
      badge: admin.firestore.FieldValue.arrayUnion('SUPPORTER'),
      supporterSince: admin.firestore.FieldValue.serverTimestamp(),
      supporterPlan: planId,
    });
  }
}

/**
 * Supporter durumunu kontrol et (yalnızca kendi hesabı veya admin)
 */
export const checkSupporterStatus = functions.https.onCall(async (data, context) => {
  if (!context.auth) {
    throw new functions.https.HttpsError('unauthenticated', 'Giriş yapılmamış');
  }

  const targetUid = data?.userId || context.auth.uid;
  const isAdmin =
    context.auth.token.admin === true || context.auth.token.role === 'admin';
  if (targetUid !== context.auth.uid && !isAdmin) {
    throw new functions.https.HttpsError(
      'permission-denied',
      'Başka kullanıcının supporter durumunu sorgulayamazsınız.'
    );
  }

  const userDoc = await admin.firestore().collection('users').doc(targetUid).get();
  const userData = userDoc.data() || {};
  const badgeVal = userData.badge;
  const isSupporter = Array.isArray(badgeVal)
    ? badgeVal.includes('SUPPORTER')
    : String(badgeVal || '').includes('SUPPORTER');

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
  const callerIsAdmin =
    context.auth.token.admin === true || context.auth.token.role === 'admin';
  if (!callerIsAdmin) {
    throw new functions.https.HttpsError(
      'permission-denied',
      'Bu işlem için admin yetkisi gerekir.'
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

/**
 * Kanal webhook'u. Anahtar yalnızca hash olarak durur.
 * Gövde: { token, text }
 */
export const ghostWebhook = functions.https.onRequest(async (req, res) => {
  if (req.method !== 'POST') {
    res.status(405).send('POST');
    return;
  }
  const token = String(req.body?.token || '');
  const text = String(req.body?.text || '').trim();
  if (token.length < 20 || token.length > 200 || text.length < 1 || text.length > 2000) {
    res.status(400).send('bad');
    return;
  }
  const tokenHash = crypto.createHash('sha256').update(token, 'utf8').digest('hex');
  const snap = await admin
    .firestore()
    .collection('channel_webhooks')
    .where('tokenHash', '==', tokenHash)
    .limit(1)
    .get();
  if (snap.empty) {
    res.status(404).send('no');
    return;
  }
  const hook = snap.docs[0].data();
  const channelId = String(hook.channelId || '');
  const name = String(hook.name || 'Webhook').slice(0, 80);
  if (!channelId) {
    res.status(404).send('no');
    return;
  }
  const id = `cmsg_hook_${Date.now()}`;
  await admin.firestore().collection('channel_messages').doc(id).set({
    id,
    channelId,
    text,
    senderUid: 'webhook',
    senderUsername: name,
    createdAt: admin.firestore.FieldValue.serverTimestamp(),
  });
  res.status(200).json({ ok: true });
});
