#!/usr/bin/env node
/**
 * Ghost Chat — Firebase Firestore -> Microsoft SQL Server (MSSQL) Veri Aktarım Aracı
 *
 * Hibrit mimariye tam uyumludur:
 *  - AKTARILANLAR (MSSQL): users, posts, follows, blocks, user_contacts, likes,
 *    comments, stories, servers, channels, server_members, reports,
 *    announcements, marketplace, scheduled_events, server_folders, server_governance
 *  - FIREBASE'DE KALANLAR (dokunulmaz): messages, channel_messages, notifications,
 *    push_queue, group_dms, group_threads, users/{uid}/private/push
 *
 * Kullanım:
 *   node scripts/migrate_firestore_to_mssql.js --dry-run
 *   node scripts/migrate_firestore_to_mssql.js
 */

require('dotenv').config();
const { initializeApp, getApps, cert } = require('firebase-admin/app');
const { getFirestore } = require('firebase-admin/firestore');
const { isMssqlConfigured, ensureSchema, closePool } = require('../db/mssqlClient');
const repo = require('../db/mssqlRepository');

const COLLECTIONS_TO_MIGRATE = [
  'users',
  'posts',
  'follows',
  'blocks',
  'user_contacts',
  'likes',
  'comments',
  'stories',
  'servers',
  'channels',
  'server_members',
  'reports',
  'announcements',
  'marketplace',
  'scheduled_events',
  'server_folders',
  'server_governance',
];

function normalizeFirestoreValue(val) {
  if (val == null) return null;
  if (typeof val.toDate === 'function') {
    return val.toDate().toISOString();
  }
  if (Array.isArray(val)) {
    return val.map(normalizeFirestoreValue);
  }
  if (typeof val === 'object') {
    const out = {};
    for (const [k, v] of Object.entries(val)) {
      out[k] = normalizeFirestoreValue(v);
    }
    return out;
  }
  return val;
}

async function runMigration({ dryRun = false } = {}) {
  if (!isMssqlConfigured()) {
    throw new Error('MSSQL yapılandırılmamış (.env içinde MSSQL_SERVER, MSSQL_USER, MSSQL_PASSWORD gerekli).');
  }
  const sa = JSON.parse(process.env.FIREBASE_SERVICE_ACCOUNT || '{}');
  if (!Object.keys(sa).length) {
    throw new Error('FIREBASE_SERVICE_ACCOUNT ortam değişkeni tanımlı değil.');
  }
  if (getApps().length === 0) {
    initializeApp({ credential: cert(sa) });
  }

  const db = getFirestore();
  if (!dryRun) {
    console.log('🗄️ MSSQL şeması doğrulanıyor...');
    await ensureSchema();
  }

  const summary = {};
  for (const col of COLLECTIONS_TO_MIGRATE) {
    const snap = await db.collection(col).get();
    let count = 0;
    for (const doc of snap.docs) {
      const normalized = normalizeFirestoreValue(doc.data());
      if (!dryRun) {
        await repo.setDoc(col, doc.id, normalized, { merge: true });
      }
      count += 1;
    }
    summary[col] = count;
    console.log(`${dryRun ? '[DRY-RUN] ' : '✅ '}${col}: ${count} kayıt`);
  }

  // Kullanıcı envanter alt koleksiyonlarını da aktar
  const usersSnap = await db.collection('users').get();
  let invCount = 0;
  for (const userDoc of usersSnap.docs) {
    const invSnap = await db.collection(`users/${userDoc.id}/inventory`).get();
    for (const itemDoc of invSnap.docs) {
      const normalized = normalizeFirestoreValue(itemDoc.data());
      if (!dryRun) {
        await repo.setDoc(`users/${userDoc.id}/inventory`, itemDoc.id, normalized, { merge: true });
      }
      invCount += 1;
    }
  }
  summary['users/*/inventory'] = invCount;
  console.log(`${dryRun ? '[DRY-RUN] ' : '✅ '}users/*/inventory: ${invCount} kayıt`);

  return summary;
}

if (require.main === module) {
  const dryRun = process.argv.includes('--dry-run');
  runMigration({ dryRun })
    .then(async (summary) => {
      console.log('🎉 Aktarım tamamlandı:', JSON.stringify(summary, null, 2));
      await closePool();
      process.exit(0);
    })
    .catch(async (err) => {
      console.error('❌ Aktarım hatası:', err.message);
      await closePool();
      process.exit(1);
    });
}

module.exports = {
  COLLECTIONS_TO_MIGRATE,
  normalizeFirestoreValue,
  runMigration,
};
