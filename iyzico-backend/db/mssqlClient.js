/**
 * Microsoft SQL Server (MSSQL) Connection Pool & Schema Bootstrapper
 *
 * Ortam değişkenleri:
 *   MSSQL_SERVER                   (zorunlu — örn. localhost veya myserver.database.windows.net)
 *   MSSQL_PORT                     (varsayılan: 1433)
 *   MSSQL_DATABASE                 (varsayılan: GhostChat)
 *   MSSQL_USER                     (zorunlu)
 *   MSSQL_PASSWORD                 (zorunlu)
 *   MSSQL_ENCRYPT                  (varsayılan: true; Azure SQL için true olmalı)
 *   MSSQL_TRUST_SERVER_CERTIFICATE (varsayılan: false; yerel dev için true yapılabilir)
 *   MSSQL_POOL_MAX                 (varsayılan: 10)
 *   MSSQL_AUTO_INIT                (varsayılan: false; true ise başlangıçta mssql_schema.sql uygulanır)
 */

const fs = require('fs');
const path = require('path');

let mssqlDriver = null;
function loadDriver() {
  if (!mssqlDriver) {
    mssqlDriver = require('mssql');
  }
  return mssqlDriver;
}

function isMssqlConfigured() {
  return Boolean(
    (process.env.MSSQL_SERVER || '').trim() &&
    (process.env.MSSQL_USER || '').trim() &&
    (process.env.MSSQL_PASSWORD || '').trim()
  );
}

function buildMssqlConfig() {
  const encrypt = String(process.env.MSSQL_ENCRYPT || 'true').toLowerCase() !== 'false';
  const trustServerCertificate =
    String(process.env.MSSQL_TRUST_SERVER_CERTIFICATE || 'false').toLowerCase() === 'true';

  return {
    server: (process.env.MSSQL_SERVER || 'localhost').trim(),
    port: Number(process.env.MSSQL_PORT || 1433),
    database: (process.env.MSSQL_DATABASE || 'GhostChat').trim(),
    user: (process.env.MSSQL_USER || '').trim(),
    password: (process.env.MSSQL_PASSWORD || '').trim(),
    pool: {
      max: Math.max(2, Math.min(50, Number(process.env.MSSQL_POOL_MAX || 10))),
      min: 0,
      idleTimeoutMillis: 30000,
    },
    options: {
      encrypt,
      trustServerCertificate,
      enableArithAbort: true,
    },
    connectionTimeout: 15000,
    requestTimeout: 30000,
  };
}

let poolPromise = null;

async function getPool() {
  if (!isMssqlConfigured()) {
    throw new Error('MSSQL yapılandırılmamış (MSSQL_SERVER / MSSQL_USER / MSSQL_PASSWORD eksik).');
  }
  if (!poolPromise) {
    const sql = loadDriver();
    const config = buildMssqlConfig();
    const pool = new sql.ConnectionPool(config);
    poolPromise = pool.connect().catch((err) => {
      poolPromise = null;
      throw err;
    });
  }
  return poolPromise;
}

async function closePool() {
  if (!poolPromise) return;
  try {
    const pool = await poolPromise;
    await pool.close();
  } catch (_) {
    // ignore close errors during shutdown
  } finally {
    poolPromise = null;
  }
}

/**
 * mssql_schema.sql dosyasındaki GO ile ayrılmış T-SQL bloklarını çalıştırır.
 */
async function ensureSchema() {
  if (!isMssqlConfigured()) return false;
  const schemaPath = path.join(__dirname, 'mssql_schema.sql');
  const raw = fs.readFileSync(schemaPath, 'utf8');
  const batches = raw
    .split(/^\s*GO\s*$/gim)
    .map((b) => b.trim())
    .filter(Boolean);

  const pool = await getPool();
  for (const batch of batches) {
    await pool.request().batch(batch);
  }
  return true;
}

async function pingMssql() {
  if (!isMssqlConfigured()) return { ok: false, configured: false };
  try {
    const pool = await getPool();
    await pool.request().query('SELECT 1 AS ok');
    return { ok: true, configured: true };
  } catch (err) {
    return { ok: false, configured: true, error: err.message };
  }
}

module.exports = {
  isMssqlConfigured,
  buildMssqlConfig,
  getPool,
  closePool,
  ensureSchema,
  pingMssql,
  loadDriver,
};
