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
exports.checkSupporterStatus = exports.iyzicoWebhook = exports.createIyzicoPayment = void 0;
const functions = __importStar(require("firebase-functions"));
const admin = __importStar(require("firebase-admin"));
const Iyzipay = __importStar(require("iyzipay"));
admin.initializeApp();
// İyzico yapılandırması
// Environment variables (.env dosyasından veya Firebase secrets'tan)
const getIyzicoClient = () => {
    const apiKey = process.env.IYZICO_API_KEY || 'sandbox-XNfEvWovi11qwVH0gzFRovLp995ywSjO';
    const secretKey = process.env.IYZICO_SECRET_KEY || 'sandbox-s4b6LQrAxydo5LHza2T8zQ3vHzzdhWUw';
    return new Iyzipay({
        apiKey: apiKey,
        secretKey: secretKey,
        uri: 'https://sandbox-api.iyzipay.com', // Production: https://api.iyzipay.com
    });
};
// Ödeme planları
const PLANS = {
    'monthly': { price: '50.00', name: 'Aylık Supporter' },
    'yearly': { price: '300.00', name: 'Yıllık Supporter' },
    'onetime': { price: '100.00', name: 'Tek Seferlik Bağış' },
};
/**
 * İyzico ödeme isteği oluştur
 *
 * Flutter uygulamasından çağrılır.
 * İyzico checkout form URL'i döndürür.
 */
exports.createIyzicoPayment = functions.https.onCall(async (data, context) => {
    var _a;
    try {
        // Kullanıcı authentication kontrolü
        if (!context.auth) {
            throw new functions.https.HttpsError('unauthenticated', 'Kullanıcı giriş yapmamış.');
        }
        const { planId, userId, userEmail, userName, price, planName } = data;
        // Parametre kontrolü
        if (!planId || !userId || !userEmail || !userName) {
            throw new functions.https.HttpsError('invalid-argument', 'Eksik parametreler.');
        }
        // Plan kontrolü
        if (!PLANS[planId]) {
            throw new functions.https.HttpsError('invalid-argument', 'Geçersiz plan ID.');
        }
        const plan = PLANS[planId];
        const conversationId = `ghost_${userId}_${Date.now()}`;
        functions.logger.info(`💳 İyzico ödeme oluşturuluyor: ${conversationId}`, {
            planId,
            userId,
            price: plan.price,
        });
        // İyzico ödeme isteği
        const iyzico = getIyzicoClient();
        const request = {
            locale: Iyzipay.LOCALE.TR,
            conversationId: conversationId,
            price: plan.price,
            paidPrice: plan.price,
            currency: Iyzipay.CURRENCY.TRY,
            basketId: `basket_${userId}_${Date.now()}`,
            paymentGroup: Iyzipay.PAYMENT_GROUP.PRODUCT,
            callbackUrl: `https://us-central1-${process.env.GCLOUD_PROJECT}.cloudfunctions.net/iyzicoWebhook`,
            enabledInstallments: [1],
            buyer: {
                id: userId,
                name: userName.split(' ')[0] || 'Ghost',
                surname: userName.split(' ')[1] || 'User',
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
        // İyzico'ya istek gönder
        const result = await new Promise((resolve, reject) => {
            iyzico.checkoutFormInitialize.create(request, (err, result) => {
                if (err) {
                    reject(err);
                }
                else {
                    resolve(result);
                }
            });
        });
        if (result.status === 'success') {
            // Ödeme bilgilerini Firestore'a kaydet (takip için)
            await admin.firestore().collection('payments').doc(result.token).set({
                userId,
                planId,
                planName: plan.name,
                price: plan.price,
                conversationId,
                token: result.token,
                status: 'pending',
                createdAt: admin.firestore.FieldValue.serverTimestamp(),
            });
            functions.logger.info(`✅ İyzico checkout form oluşturuldu: ${result.token}`);
            return {
                success: true,
                checkoutFormUrl: result.paymentPageUrl,
                token: result.token,
            };
        }
        else {
            functions.logger.error('❌ İyzico hata:', result);
            throw new functions.https.HttpsError('internal', result.errorMessage || 'İyzico hatası');
        }
    }
    catch (error) {
        functions.logger.error('❌ createIyzicoPayment hatası:', error);
        throw new functions.https.HttpsError('internal', error.message || 'Ödeme oluşturulamadı');
    }
});
/**
 * İyzico webhook - Ödeme bildirimi
 *
 * İyzico ödeme tamamlandığında bu endpoint'i çağırır.
 * Kullanıcıya supporter badge'i verir.
 */
exports.iyzicoWebhook = functions.https.onRequest(async (req, res) => {
    try {
        const { token } = req.body;
        if (!token) {
            res.status(400).send('Token eksik');
            return;
        }
        functions.logger.info(`🔔 İyzico webhook alındı: ${token}`);
        // İyzico'dan ödeme sonucunu al
        const iyzico = getIyzicoClient();
        const result = await new Promise((resolve, reject) => {
            iyzico.checkoutForm.retrieve({ token }, (err, result) => {
                if (err) {
                    reject(err);
                }
                else {
                    resolve(result);
                }
            });
        });
        if (result.status === 'success' && result.paymentStatus === 'SUCCESS') {
            // Ödeme başarılı!
            const paymentDoc = await admin.firestore().collection('payments').doc(token).get();
            const paymentData = paymentDoc.data();
            if (!paymentData) {
                functions.logger.error('❌ Payment doc bulunamadı:', token);
                res.status(404).send('Payment not found');
                return;
            }
            const userId = paymentData.userId;
            const planId = paymentData.planId;
            functions.logger.info(`✅ Ödeme başarılı! Kullanıcı: ${userId}, Plan: ${planId}`);
            // Kullanıcıya supporter badge ver
            await grantSupporterBadge(userId, planId);
            // Payment durumunu güncelle
            await admin.firestore().collection('payments').doc(token).update({
                status: 'success',
                paymentId: result.paymentId,
                completedAt: admin.firestore.FieldValue.serverTimestamp(),
            });
            res.status(200).send('OK');
        }
        else {
            functions.logger.warn('⚠️ Ödeme başarısız:', result.errorMessage);
            // Payment durumunu güncelle
            await admin.firestore().collection('payments').doc(token).update({
                status: 'failed',
                errorMessage: result.errorMessage,
                failedAt: admin.firestore.FieldValue.serverTimestamp(),
            });
            res.status(200).send('FAILED');
        }
    }
    catch (error) {
        functions.logger.error('❌ Webhook hatası:', error);
        res.status(500).send('Internal error');
    }
});
/**
 * Kullanıcıya supporter badge ver
 */
async function grantSupporterBadge(userId, planId) {
    try {
        const userRef = admin.firestore().collection('users').doc(userId);
        const userDoc = await userRef.get();
        if (!userDoc.exists) {
            functions.logger.error('❌ Kullanıcı bulunamadı:', userId);
            return;
        }
        const userData = userDoc.data();
        const currentBadges = (userData === null || userData === void 0 ? void 0 : userData.badge) || [];
        // SUPPORTER badge'i ekle (eğer yoksa)
        if (!currentBadges.includes('SUPPORTER')) {
            await userRef.update({
                badge: admin.firestore.FieldValue.arrayUnion('SUPPORTER'),
                supporterSince: admin.firestore.FieldValue.serverTimestamp(),
                supporterPlan: planId,
            });
            functions.logger.info(`👑 Supporter badge verildi: ${userId}`);
        }
        else {
            functions.logger.info(`ℹ️ Kullanıcı zaten supporter: ${userId}`);
        }
    }
    catch (error) {
        functions.logger.error('❌ Badge verme hatası:', error);
        throw error;
    }
}
/**
 * Supporter durumunu kontrol et
 */
exports.checkSupporterStatus = functions.https.onCall(async (data, context) => {
    var _a;
    try {
        if (!context.auth) {
            throw new functions.https.HttpsError('unauthenticated', 'Giriş yapılmamış');
        }
        const { userId } = data;
        const userDoc = await admin.firestore().collection('users').doc(userId).get();
        const userData = userDoc.data();
        const isSupporter = ((_a = userData === null || userData === void 0 ? void 0 : userData.badge) === null || _a === void 0 ? void 0 : _a.includes('SUPPORTER')) || false;
        return {
            isSupporter,
            supporterSince: (userData === null || userData === void 0 ? void 0 : userData.supporterSince) || null,
            supporterPlan: (userData === null || userData === void 0 ? void 0 : userData.supporterPlan) || null,
        };
    }
    catch (error) {
        functions.logger.error('❌ checkSupporterStatus hatası:', error);
        throw new functions.https.HttpsError('internal', error.message);
    }
});
//# sourceMappingURL=index.js.map