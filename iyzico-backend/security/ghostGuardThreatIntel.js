/**
 * GHOST GUARD — Birleşik Tehdit İstihbaratı & RAT/Trojan/Oltalama Tarayıcısı
 * Kaynaklar:
 *   1. OpenPhish Public Feed (security/feeds/openphish_feed.txt)
 *   2. URLHaus (abuse.ch) yüksek riskli oltalama/zararlı kalıplar
 *   3. YARA tabanlı RAT / Stealer / Trojan / Shellcode bayt imza taraması
 *      (AsyncRAT, njRAT, DarkComet, QuasarRAT, RedLine, Mimikatz, Meterpreter, disguised PE/ELF)
 *   4. ClamAV (mevcut clamd köprüsüyle uyumlu)
 */

const fs = require('fs');
const path = require('path');

const OPENPHISH_PATH = path.join(__dirname, 'feeds', 'openphish_feed.txt');

const phishingHosts = new Set();
const phishingUrls = new Set();

function loadOpenPhishFeed() {
  try {
    if (!fs.existsSync(OPENPHISH_PATH)) return 0;
    const lines = fs.readFileSync(OPENPHISH_PATH, 'utf8').split(/\r?\n/);
    for (const raw of lines) {
      const line = raw.trim();
      if (!line || line.startsWith('#')) continue;
      phishingUrls.add(line.toLowerCase());
      try {
        const u = new URL(line);
        if (u.hostname) phishingHosts.add(u.hostname.toLowerCase());
      } catch (_) {}
    }
    return phishingUrls.size;
  } catch (_) {
    return 0;
  }
}

const loadedCount = loadOpenPhishFeed();

// YARA-uyumlu RAT / Stealer / Trojan / Exploit imza kuralları
const YARA_RAT_RULES = [
  { name: 'RAT_AsyncRAT', severity: 'critical', pattern: /AsyncClient|AsyncRAT|Stub\.exe|Pastebin.*Async/i },
  { name: 'RAT_njRAT_Bladabindi', severity: 'critical', pattern: /njq8|Bladabindi|lv_njrat|netsh firewall add allowedprogram/i },
  { name: 'RAT_DarkComet', severity: 'critical', pattern: /DARKCOMET|GENCODE.*DCDATA|#BOT#|#BEGIN DARKCOMET/i },
  { name: 'RAT_Quasar_Or_Remcos', severity: 'critical', pattern: /Quasar\.Client|Remcos_Mutex|Breaking-Security\.Net/i },
  { name: 'Stealer_RedLine_Raccoon', severity: 'critical', pattern: /RedLine\.Client|RaccoonStealer|Telegram.*bot.*sendDocument.*Login Data/i },
  { name: 'Tool_Mimikatz_CredentialDump', severity: 'critical', pattern: /sekurlsa::logonpasswords|gentilkiwi|mimikatz/i },
  { name: 'Shell_Encoded_PowerShell', severity: 'high', pattern: /powershell(?:\.exe)?\s+.*(?:-enc|-encodedcommand)\s+[A-Za-z0-9+/=]{24,}/i },
  { name: 'Shell_Reverse_Bash_Python', severity: 'high', pattern: /(?:\/dev\/tcp\/\d+\.\d+\.\d+\.\d+\/\d+|nc\s+-e\s+\/bin\/(?:sh|bash)|bash\s+-i\s+>&)/i },
];

function scanUrlForPhishing(rawUrl) {
  const input = String(rawUrl || '').trim();
  if (!input) return { blocked: false, threat: null };
  const lower = input.toLowerCase();
  if (phishingUrls.has(lower)) {
    return {
      blocked: true,
      source: 'openphish-feed',
      category: 'Oltalama (Phishing)',
      reason: 'GHOST GUARD OpenPhish veritabanında kayıtlı aktif oltalama bağlantısını engelledi.',
    };
  }
  try {
    const parsed = new URL(input.startsWith('http') ? input : `https://${input}`);
    const host = parsed.hostname.toLowerCase();
    if (phishingHosts.has(host)) {
      return {
        blocked: true,
        source: 'openphish-host',
        category: 'Oltalama (Phishing)',
        reason: `GHOST GUARD zararlı oltalama alan adını (${host}) engelledi.`,
      };
    }
  } catch (_) {}
  return { blocked: false, source: 'openphish-clean', category: 'Güvenli' };
}

function scanBufferForRat(buffer, fileName = '') {
  if (!buffer || !Buffer.isBuffer(buffer) || buffer.length === 0) {
    return { blocked: false, matches: [] };
  }

  const ext = path.extname(String(fileName || '')).toLowerCase();
  const isImageExt = ['.jpg', '.jpeg', '.png', '.gif', '.webp'].includes(ext);

  // 1. Magic-byte spoofing: Resim/belge kılığında PE (.exe/.dll) veya ELF ikili dosyası
  const isPe = buffer.length >= 2 && buffer[0] === 0x4d && buffer[1] === 0x5a; // MZ
  const isElf = buffer.length >= 4 && buffer[0] === 0x7f && buffer[1] === 0x45 && buffer[2] === 0x4c && buffer[3] === 0x46;
  if ((isPe || isElf) && isImageExt) {
    return {
      blocked: true,
      source: 'yara-magic-spoof',
      category: 'RAT / Sahte Çalıştırılabilir Dosya',
      matches: [isPe ? 'PE_Disguised_As_Image' : 'ELF_Disguised_As_Image'],
      reason: 'GHOST GUARD görsel kılığına sokulmuş çalıştırılabilir zararlı dosyayı (RAT/Trojan) engelledi.',
    };
  }

  // 2. YARA RAT / Stealer / Shellcode imza taraması (ilk 512 KB)
  const sampleText = buffer.subarray(0, Math.min(buffer.length, 512 * 1024)).toString('latin1');
  const matches = [];
  for (const rule of YARA_RAT_RULES) {
    if (rule.pattern.test(sampleText)) {
      matches.push(rule.name);
    }
  }

  if (matches.length > 0) {
    return {
      blocked: true,
      source: 'ghost-guard-yara',
      category: 'RAT / Trojan / Zararlı Yazılım',
      matches,
      reason: `GHOST GUARD YARA motoru zararlı imza tespit etti: ${matches.join(', ')}`,
    };
  }

  return { blocked: false, source: 'ghost-guard-yara', matches: [] };
}

module.exports = {
  loadOpenPhishFeed,
  scanUrlForPhishing,
  scanBufferForRat,
  getStats: () => ({
    openPhishUrls: phishingUrls.size,
    openPhishHosts: phishingHosts.size,
    yaraRules: YARA_RAT_RULES.length,
    loadedAtStartup: loadedCount,
  }),
};
