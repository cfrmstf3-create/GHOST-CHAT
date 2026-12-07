/**
 * Ghost Chat - 6698 Sayılı KVKK Uyumluluk API Rotaları (/api/kvkk/*)
 *
 * - POST /api/kvkk/consent        : Açık rıza ve aydınlatma onaylarını zaman damgalı kaydeder
 * - POST /api/kvkk/request        : KVKK Madde 11 erişim/düzeltme/silme taleplerini kaydeder
 * - GET  /api/kvkk/export         : Kullanıcının MSSQL üzerindeki verilerini JSON olarak döner
 * - POST /api/kvkk/delete-account : Kullanıcının MSSQL üzerindeki kişisel verilerini siler/anonimleştirir
 */

const express = require('express');
const authMiddleware = require('../middleware/authMiddleware');
const { generalLimiter } = require('../middleware/rateLimiters');
const { isMssqlConfigured, getPool, loadDriver } = require('../db/mssqlClient');

const router = express.Router();

const ALLOWED_REQUEST_TYPES = new Set([
  'access',
  'rectification',
  'erasure',
  'objection',
  'withdrawConsent',
]);

router.post('/consent', authMiddleware, generalLimiter, async (req, res) => {
  try {
    const version = String(req.body?.version || '2026.1').slice(0, 32);
    const disclosure = req.body?.disclosureAcknowledged === true;
    const marketing = req.body?.marketingConsent === true;
    const analytics = req.body?.analyticsConsent === true;
    const crossBorder = req.body?.crossBorderConsent === true;

    if (isMssqlConfigured()) {
      const pool = await getPool();
      const sql = loadDriver();
      await pool
        .request()
        .input('user_id', sql.NVarChar(128), req.user.uid)
        .input('version', sql.NVarChar(32), version)
        .input('disclosure', sql.Bit, disclosure ? 1 : 0)
        .input('marketing', sql.Bit, marketing ? 1 : 0)
        .input('analytics', sql.Bit, analytics ? 1 : 0)
        .input('cross_border', sql.Bit, crossBorder ? 1 : 0)
        .input('ip_addr', sql.NVarChar(64), String(req.ip || '').slice(0, 64))
        .query(`
          INSERT INTO dbo.kvkk_consents (
            user_id, disclosure_version, disclosure_acknowledged,
            marketing_consent, analytics_consent, cross_border_consent, ip_address
          ) VALUES (
            @user_id, @version, @disclosure,
            @marketing, @analytics, @cross_border, @ip_addr
          );
        `);
    }

    return res.json({
      success: true,
      recordedAt: new Date().toISOString(),
      version,
    });
  } catch (err) {
    console.error('❌ KVKK consent error:', err.message);
    return res.status(500).json({ success: false, error: 'KVKK onay kaydı oluşturulamadı.' });
  }
});

router.post('/request', authMiddleware, generalLimiter, async (req, res) => {
  try {
    const reqType = String(req.body?.type || 'access').trim();
    if (!ALLOWED_REQUEST_TYPES.has(reqType)) {
      return res.status(400).json({ success: false, error: 'Geçersiz KVKK başvuru türü.' });
    }
    const id = String(req.body?.id || `kvkk_${Date.now()}`).slice(0, 128);
    const details = String(req.body?.details || '').trim().slice(0, 2000);

    if (isMssqlConfigured()) {
      const pool = await getPool();
      const sql = loadDriver();
      await pool
        .request()
        .input('id', sql.NVarChar(128), id)
        .input('user_id', sql.NVarChar(128), req.user.uid)
        .input('req_type', sql.NVarChar(40), reqType)
        .input('details', sql.NVarChar(sql.MAX), details)
        .query(`
          IF NOT EXISTS (SELECT 1 FROM dbo.kvkk_requests WHERE id = @id)
            INSERT INTO dbo.kvkk_requests (id, user_id, request_type, details, status)
            VALUES (@id, @user_id, @req_type, @details, N'received');
        `);
    }

    return res.json({
      success: true,
      id,
      status: 'received',
      slaDays: 30, // KVKK m.13 gereği en geç 30 gün içinde yanıt
    });
  } catch (err) {
    console.error('❌ KVKK request error:', err.message);
    return res.status(500).json({ success: false, error: 'KVKK talebi kaydedilemedi.' });
  }
});

router.get('/export', authMiddleware, generalLimiter, async (req, res) => {
  try {
    if (!isMssqlConfigured()) {
      return res.json({
        success: true,
        userId: req.user.uid,
        source: 'local',
        data: {},
      });
    }
    const pool = await getPool();
    const sql = loadDriver();
    const uid = req.user.uid;

    const [userRes, postsRes, consentsRes, reqsRes] = await Promise.all([
      pool.request().input('uid', sql.NVarChar(128), uid).query('SELECT id, username, email, full_name, bio, created_at FROM dbo.users WHERE id = @uid'),
      pool.request().input('uid', sql.NVarChar(128), uid).query('SELECT id, content, tag, created_at FROM dbo.posts WHERE author_uid = @uid'),
      pool.request().input('uid', sql.NVarChar(128), uid).query('SELECT disclosure_version, disclosure_acknowledged, marketing_consent, analytics_consent, cross_border_consent, recorded_at FROM dbo.kvkk_consents WHERE user_id = @uid ORDER BY recorded_at DESC'),
      pool.request().input('uid', sql.NVarChar(128), uid).query('SELECT id, request_type, status, created_at FROM dbo.kvkk_requests WHERE user_id = @uid ORDER BY created_at DESC'),
    ]);

    return res.json({
      success: true,
      exportedAt: new Date().toISOString(),
      data: {
        profile: userRes.recordset[0] || null,
        posts: postsRes.recordset,
        consents: consentsRes.recordset,
        requests: reqsRes.recordset,
      },
    });
  } catch (err) {
    console.error('❌ KVKK export error:', err.message);
    return res.status(500).json({ success: false, error: 'Veri dışa aktarılamadı.' });
  }
});

router.post('/delete-account', authMiddleware, generalLimiter, async (req, res) => {
  try {
    const uid = req.user.uid;
    if (isMssqlConfigured()) {
      const pool = await getPool();
      const sql = loadDriver();
      const tx = new sql.Transaction(pool);
      await tx.begin();
      try {
        await new sql.Request(tx).input('uid', sql.NVarChar(128), uid).query('DELETE FROM dbo.follows WHERE follower_id = @uid OR following_id = @uid');
        await new sql.Request(tx).input('uid', sql.NVarChar(128), uid).query('DELETE FROM dbo.blocks WHERE blocker_uid = @uid OR blocked_uid = @uid');
        await new sql.Request(tx).input('uid', sql.NVarChar(128), uid).query('DELETE FROM dbo.user_contacts WHERE owner_uid = @uid OR contact_uid = @uid');
        await new sql.Request(tx).input('uid', sql.NVarChar(128), uid).query('DELETE FROM dbo.likes WHERE user_id = @uid');
        await new sql.Request(tx).input('uid', sql.NVarChar(128), uid).query('DELETE FROM dbo.comments WHERE author_uid = @uid');
        await new sql.Request(tx).input('uid', sql.NVarChar(128), uid).query('DELETE FROM dbo.stories WHERE author_uid = @uid');
        await new sql.Request(tx).input('uid', sql.NVarChar(128), uid).query('DELETE FROM dbo.posts WHERE author_uid = @uid');
        await new sql.Request(tx).input('uid', sql.NVarChar(128), uid).query('DELETE FROM dbo.server_members WHERE user_id = @uid');
        await new sql.Request(tx).input('uid', sql.NVarChar(128), uid).query('DELETE FROM dbo.user_inventory WHERE user_id = @uid');
        await new sql.Request(tx).input('uid', sql.NVarChar(128), uid).query('DELETE FROM dbo.users WHERE id = @uid');
        await new sql.Request(tx).input('uid', sql.NVarChar(128), uid).query("DELETE FROM dbo.app_documents WHERE doc_id = @uid AND collection_path = N'users'");
        await tx.commit();
      } catch (txErr) {
        await tx.rollback();
        throw txErr;
      }
    }
    return res.json({ success: true, erased: true, uid });
  } catch (err) {
    console.error('❌ KVKK delete-account error:', err.message);
    return res.status(500).json({ success: false, error: 'Hesap verileri silinemedi.' });
  }
});

module.exports = {
  router,
  ALLOWED_REQUEST_TYPES,
};
