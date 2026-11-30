"use strict";
var __createBinding = (this && this.__createBinding) || (Object.create ? (function(o, m, k, k2) {
    if (k2 === undefined) k2 = k;
    var desc = Object.getOwnPropertyDescriptor(m, k);
    if (!desc || ("get" in desc ? !m.__esModule : desc.writable || desc.configurable)) {
      desc = { enumerable: true, get: function() { return m[k]; } };
    }
    Object.defineProperty(o, k2, desc);
}) : (function(o, m, k, k2) {
    if (k2 === undefined) k2 = k;
    o[k2] = m[k];
}));
var __setModuleDefault = (this && this.__setModuleDefault) || (Object.create ? (function(o, v) {
    Object.defineProperty(o, "default", { enumerable: true, value: v });
}) : function(o, v) {
    o["default"] = v;
});
var __importStar = (this && this.__importStar) || function (mod) {
    if (mod && mod.__esModule) return mod;
    var result = {};
    if (mod != null) for (var k in mod) if (k !== "default" && Object.prototype.hasOwnProperty.call(mod, k)) __createBinding(result, mod, k);
    __setModuleDefault(result, mod);
    return result;
};
Object.defineProperty(exports, "__esModule", { value: true });
exports.dispatchPushQueue = exports.setAdminRole = exports.checkSupporterStatus = exports.iyzicoWebhook = exports.createIyzicoPayment = void 0;
const functions = __importStar(require("firebase-functions"));
const admin = __importStar(require("firebase-admin"));
const Iyzipay = __importStar(require("iyzipay"));
const crypto = __importStar(require("crypto"));
admin.initializeApp();
const getIyzicoSecret = () => {
    const secretKey = process.env.IYZICO_SECRET_KEY;
    if (!secretKey) {
        throw new functions.https.HttpsError('failed-precondition', 'IYZICO_SECRET_KEY ortam değişkeni yapılandırılmamış.');
    }
    return secretKey;
};
const getIyzicoClient = () => {
    const apiKey = process.env.IYZICO_API_KEY;
    const secretKey = getIyzicoSecret();
    if (!apiKey) {
        throw new functions.https.HttpsError('failed-precondition', 'IYZICO_API_KEY ortam değişkeni yapılandırılmamış.');
    }
    return new Iyzipay({
        apiKey,
        secretKey,
        uri: process.env.IYZICO_URI || 'https://sandbox-api.iyzipay.com',
    });
};
const verifyWebhookSignature = (rawBody, signature, secretKey) => {
    if (!signature || !secretKey)
        return false;
    const expected = crypto
        .createHmac('sha256', secretKey)
        .update(rawBody, 'utf8')
        .digest('base64');
    const sigBuf = Buffer.from(signature, 'utf8');
    const expBuf = Buffer.from(expected, 'utf8');
    if (sigBuf.length !== expBuf.length)
        return false;
    return crypto.timingSafeEqual(sigBuf, expBuf);
};
// Ödeme planları (fiyat her zaman sunucu tarafından belirlenir)
const PLANS = {
    monthly: { price: '50.00', name: 'Aylık Supporter' },
    yearly: { price: '300.00', name: 'Yıllık Supporter' },
    onetime: { price: '100.00', name: 'Tek Seferlik Bağış' },
};
/**
 * İyzico ödeme isteği oluştur
 */
exports.createIyzicoPayment = functions.https.onCall(async (data, context) => {
    var _a;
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
            throw new functions.https.HttpsError('permission-denied', 'Yalnızca kendi hesabınız için ödeme oluşturabilirsiniz.');
        }
        if (!PLANS[planId]) {
            throw new functions.https.HttpsError('invalid-argument', 'Geçersiz plan ID.');
        }
        const plan = PLANS[planId];
        const conversationId = `ghost_${userId}_${Date.now()}`;
        const iyzico = getIyzicoClient();
        const request = {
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
                ip: ((_a = context.rawRequest) === null || _a === void 0 ? void 0 : _a.ip) || '127.0.0.1',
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
        const result = await new Promise((resolve, reject) => {
            iyzico.checkoutFormInitialize.create(request, (err, res) => {
                if (err)
                    reject(err);
                else
                    resolve(res);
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
    }
    catch (error) {
        if (error instanceof functions.https.HttpsError)
            throw error;
        functions.logger.error('❌ createIyzicoPayment hatası:', error);
        throw new functions.https.HttpsError('internal', error.message || 'Ödeme oluşturulamadı');
    }
});
/**
 * İyzico webhook - HMAC-SHA256 imza doğrulamalı
 */
exports.iyzicoWebhook = functions.https.onRequest(async (req, res) => {
    try {
        const signature = req.headers['x-iyzico-signature'];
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
        const result = await new Promise((resolve, reject) => {
            iyzico.checkoutForm.retrieve({ token }, (err, resData) => {
                if (err)
                    reject(err);
                else
                    resolve(resData);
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
    }
    catch (error) {
        functions.logger.error('❌ Webhook hatası:', error);
        res.status(500).send('Internal error');
    }
});
async function grantSupporterBadge(userId, planId) {
    const userRef = admin.firestore().collection('users').doc(userId);
    const userDoc = await userRef.get();
    if (!userDoc.exists)
        return;
    const userData = userDoc.data() || {};
    const currentBadges = Array.isArray(userData.badge)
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
exports.checkSupporterStatus = functions.https.onCall(async (data, context) => {
    if (!context.auth) {
        throw new functions.https.HttpsError('unauthenticated', 'Giriş yapılmamış');
    }
    const targetUid = (data === null || data === void 0 ? void 0 : data.userId) || context.auth.uid;
    const isAdmin = context.auth.token.admin === true || context.auth.token.role === 'admin';
    if (targetUid !== context.auth.uid && !isAdmin) {
        throw new functions.https.HttpsError('permission-denied', 'Başka kullanıcının supporter durumunu sorgulayamazsınız.');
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
exports.setAdminRole = functions.https.onCall(async (data, context) => {
    if (!context.auth) {
        throw new functions.https.HttpsError('unauthenticated', 'Giriş yapılmamış.');
    }
    const callerIsAdmin = context.auth.token.admin === true || context.auth.token.role === 'admin';
    if (!callerIsAdmin) {
        throw new functions.https.HttpsError('permission-denied', 'Bu işlem için admin yetkisi gerekir.');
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
exports.dispatchPushQueue = functions.firestore
    .document('push_queue/{pushId}')
    .onCreate(async (snap) => {
    const data = snap.data() || {};
    const targetUid = typeof data.targetUid === 'string' ? data.targetUid : '';
    const title = typeof data.title === 'string' ? data.title.slice(0, 120) : 'GHOST CHAT';
    const body = typeof data.body === 'string' ? data.body.slice(0, 240) : '';
    try {
        if (!targetUid)
            return;
        const tokenDoc = await admin.firestore()
            .doc(`users/${targetUid}/private/push`)
            .get();
        const raw = tokenDoc.get('tokens');
        const tokens = raw && typeof raw === 'object'
            ? Object.keys(raw).filter((t) => t.length > 0)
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
            const stale = [];
            response.responses.forEach((item, index) => {
                var _a;
                const code = ((_a = item.error) === null || _a === void 0 ? void 0 : _a.code) || '';
                if (code === 'messaging/registration-token-not-registered' ||
                    code === 'messaging/invalid-registration-token') {
                    stale.push(tokens[index]);
                }
            });
            if (stale.length > 0 && raw && typeof raw === 'object') {
                const next = Object.assign({}, raw);
                for (const token of stale)
                    delete next[token];
                await tokenDoc.ref.set({ tokens: next }, { merge: true });
            }
        }
    }
    catch (error) {
        functions.logger.error('dispatchPushQueue', error);
    }
    finally {
        await snap.ref.delete().catch(() => undefined);
    }
});
//# sourceMappingURL=index.js.map