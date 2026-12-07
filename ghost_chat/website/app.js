'use strict';

// ─────────────────────────────── Dil (TR / EN) ───────────────────────────────
let currentLang = localStorage.getItem('ghost_web_lang') || 'tr';
let release = null; // version.json içeriği
let detectedPlatform = 'windows';

function t(tr, en) {
  return currentLang === 'en' ? en : tr;
}

function setLang(lang) {
  currentLang = lang === 'en' ? 'en' : 'tr';
  localStorage.setItem('ghost_web_lang', currentLang);
  document.documentElement.lang = currentLang;

  document.getElementById('btn-tr')?.classList.toggle('active', currentLang === 'tr');
  document.getElementById('btn-en')?.classList.toggle('active', currentLang === 'en');

  document.querySelectorAll('[data-tr]').forEach((el) => {
    const val = el.getAttribute(currentLang === 'en' ? 'data-en' : 'data-tr');
    if (val) el.textContent = val;
  });

  renderMockChannel(activeMockIndex);
  renderRelease();
}

// ───────────────────────── Platform algılama ve indirme ─────────────────────
function detectPlatform() {
  const ua = (navigator.userAgent || '').toLowerCase();
  if (ua.includes('android')) return 'android';
  if (ua.includes('linux') && !ua.includes('android')) return 'linux';
  return 'windows';
}

const PLATFORM_NAMES = { windows: 'Windows', android: 'Android', linux: 'Linux' };

function renderRelease() {
  const platforms = release?.platforms || {};

  document.querySelectorAll('.download-card').forEach((card) => {
    const key = card.dataset.platform;
    card.classList.toggle('recommended', key === detectedPlatform);
    const info = platforms[key];
    if (!info) return;

    const ver = card.querySelector('.js-ver');
    if (ver && info.version) ver.textContent = info.version;

    const size = card.querySelector('.js-size');
    if (size && info.sizeMb > 0) size.textContent = `${info.sizeMb} MB`;

    const dl = card.querySelector('.js-dl');
    if (dl && typeof info.url === 'string' && info.url.startsWith('https://')) {
      dl.setAttribute('href', info.url);
    }

    const shaRow = card.querySelector('.js-sha-row');
    if (shaRow && /^[a-f0-9]{64}$/i.test(info.sha256 || '')) {
      shaRow.hidden = false;
      card.querySelector('.js-sha-short').textContent =
        `SHA-256 ${info.sha256.slice(0, 10)}…${info.sha256.slice(-8)}`;
      const btn = card.querySelector('.js-sha-copy');
      btn.onclick = () => copyText(info.sha256, btn);
    }
  });

  // Hero: algılanan cihaza göre doğrudan indirme.
  const heroBtn = document.getElementById('hero-dl');
  const heroLabel = document.getElementById('hero-dl-label');
  const heroInfo = platforms[detectedPlatform];
  if (heroBtn && heroInfo?.url?.startsWith('https://')) {
    heroBtn.setAttribute('href', heroInfo.url);
  }
  if (heroLabel) {
    heroLabel.textContent = t(
      `${PLATFORM_NAMES[detectedPlatform]} için ücretsiz indir`,
      `Download free for ${PLATFORM_NAMES[detectedPlatform]}`,
    );
  }

  if (release?.version) {
    document.querySelectorAll('.js-version').forEach((el) => {
      el.textContent = `v${release.version}`;
    });
    document.querySelectorAll('.js-version-label').forEach((el) => {
      el.textContent = t(
        `Yeni: v${release.version} · arama kararlılığı`,
        `New: v${release.version} · call stability`,
      );
    });
  }
}

async function loadRelease() {
  try {
    const res = await fetch('version.json', { cache: 'no-cache' });
    if (!res.ok) return;
    release = await res.json();
    renderRelease();
  } catch {
    // Çevrimdışı: HTML'deki varsayılan bağlantılar geçerli kalır.
  }
}

// ─────────────────────────────── Kopyalama ──────────────────────────────────
async function copyText(text, btn) {
  if (!navigator.clipboard?.writeText || !btn) return;
  const orig = btn.textContent;
  try {
    await navigator.clipboard.writeText(text);
    btn.textContent = t('Kopyalandı', 'Copied');
    btn.classList.add('copied');
    setTimeout(() => {
      btn.textContent = orig;
      btn.classList.remove('copied');
    }, 1800);
  } catch {
    btn.textContent = t('Kopyalanamadı', 'Copy failed');
    setTimeout(() => {
      btn.textContent = orig;
    }, 1800);
  }
}

// ──────────────────────────── Uygulama önizlemesi ───────────────────────────
let activeMockIndex = 0;
const mockChannels = [
  {
    pillTr: 'Uçtan uca şifreli',
    pillEn: 'End-to-end encrypted',
    titleTr: 'Ayşe',
    titleEn: 'Ayşe',
    subTr: 'Bu yazışmayı yalnızca ikiniz okuyabilirsiniz',
    subEn: 'Only the two of you can read this',
    msgs: [
      { av: 'AY', user: 'Ayşe', time: '20:14', tr: 'Akşam ses odasına geliyor musun?', en: 'Joining the voice room tonight?' },
      { av: 'CE', user: 'Cafer', time: '20:15', tr: 'Geliyorum, ekranı da paylaşırım.', en: "I'm coming, I'll share my screen too.", noteTr: 'Kilitli gönderildi', noteEn: 'Sent encrypted' },
    ],
  },
  {
    pillTr: '142 çevrimiçi',
    pillEn: '142 online',
    titleTr: '# genel',
    titleEn: '# general',
    subTr: 'Ghost Topluluğu',
    subEn: 'Ghost Community',
    msgs: [
      { av: 'MK', user: 'Mert', time: '20:18', tr: 'Bu akşamki turnuva 21:00\'de, ses odasında buluşuyoruz.', en: "Tonight's tournament is at 21:00, meet in the voice room." },
      { av: 'EL', user: 'Elif', time: '20:19', tr: 'Şu linke bakın: hediye-nitro.example', en: 'Check this link: free-gift.example', noteTr: 'GHOST Guard: şüpheli bağlantı', noteEn: 'GHOST Guard: suspicious link', warn: true },
    ],
  },
  {
    pillTr: 'Ses odası',
    pillEn: 'Voice room',
    titleTr: 'Ses Odası · 4 kişi',
    titleEn: 'Voice Room · 4 people',
    subTr: 'Kamera · ekran paylaşımı · bas-konuş',
    subEn: 'Camera · screen share · push-to-talk',
    msgs: [
      { av: 'GC', user: 'Ghost', time: t('CANLI', 'LIVE'), tr: 'Mert, Elif, Ayşe ve sen odadasınız.', en: 'Mert, Elif, Ayşe and you are in the room.', noteTr: 'Bağlantı iyi · 38 ms', noteEn: 'Connection good · 38 ms' },
    ],
  },
];

function escapeHtml(s) {
  return String(s).replace(/[&<>"']/g, (c) => ({ '&': '&amp;', '<': '&lt;', '>': '&gt;', '"': '&quot;', "'": '&#39;' }[c]));
}

function renderMockChannel(idx) {
  const ch = mockChannels[idx] || mockChannels[0];
  const feed = document.getElementById('mock-feed');
  if (!feed) return;
  document.getElementById('mock-pill').textContent = t(ch.pillTr, ch.pillEn);
  document.getElementById('mock-title').textContent = t(ch.titleTr, ch.titleEn);
  document.getElementById('mock-sub').textContent = t(ch.subTr, ch.subEn);

  feed.innerHTML = ch.msgs
    .map((m) => {
      const note = m.noteTr ? t(m.noteTr, m.noteEn) : '';
      return `
        <div class="msg-item">
          <div class="msg-avatar">${escapeHtml(m.av)}</div>
          <div>
            <div class="msg-meta">${escapeHtml(m.user)} <span>${escapeHtml(m.time)}</span></div>
            <div class="msg-text">${escapeHtml(t(m.tr, m.en))}</div>
            ${note ? `<div class="msg-note${m.warn ? ' warn' : ''}">${escapeHtml(note)}</div>` : ''}
          </div>
        </div>`;
    })
    .join('');
}

function switchMock(idx, btn) {
  activeMockIndex = idx;
  document.querySelectorAll('.chan-btn').forEach((b) => b.classList.remove('active'));
  btn?.classList.add('active');
  renderMockChannel(idx);
}

// ─────────────────────── Tarayıcıda AES-256-GCM denemesi ────────────────────
let demoCryptoKey = null;
let lastEnvelope = null;
const DEMO_AAD = 'uid_alice|uid_bob';

function bufToB64(buf) {
  return btoa(String.fromCharCode(...new Uint8Array(buf)));
}

function b64ToBuf(b64) {
  const bin = atob(b64);
  const out = new Uint8Array(bin.length);
  for (let i = 0; i < bin.length; i++) out[i] = bin.charCodeAt(i);
  return out;
}

async function ensureDemoKey() {
  if (demoCryptoKey) return demoCryptoKey;
  demoCryptoKey = await crypto.subtle.generateKey({ name: 'AES-GCM', length: 256 }, true, ['encrypt', 'decrypt']);
  const raw = new Uint8Array(await crypto.subtle.exportKey('raw', demoCryptoKey));
  const digest = new Uint8Array(await crypto.subtle.digest('SHA-512', raw));
  const groups = [];
  for (let i = 0; i < 12; i++) {
    const chunk = (digest[i * 3] << 16) | (digest[i * 3 + 1] << 8) | digest[i * 3 + 2];
    groups.push(String(chunk % 100000).padStart(5, '0'));
  }
  const safetyEl = document.getElementById('safety-num');
  if (safetyEl) safetyEl.textContent = groups.join(' ');
  return demoCryptoKey;
}

async function runLiveEncrypt() {
  const inputEl = document.getElementById('plain-input');
  const outEl = document.getElementById('cipher-output');
  const statusEl = document.getElementById('decrypt-status');
  if (!inputEl || !outEl || !statusEl || !window.crypto?.subtle) return;

  try {
    const key = await ensureDemoKey();
    const iv = crypto.getRandomValues(new Uint8Array(12));
    const aad = new TextEncoder().encode(DEMO_AAD);
    const cipherBuf = await crypto.subtle.encrypt(
      { name: 'AES-GCM', iv, additionalData: aad },
      key,
      new TextEncoder().encode(inputEl.value || 'Ghost Chat'),
    );

    lastEnvelope = { v: 1, alg: 'X25519-HKDF-AES256GCM', n: bufToB64(iv), c: bufToB64(cipherBuf) };
    outEl.textContent = 'e2ee:v1:' + btoa(JSON.stringify(lastEnvelope));

    const decrypted = await crypto.subtle.decrypt({ name: 'AES-GCM', iv, additionalData: aad }, key, cipherBuf);
    statusEl.className = 'lab-status ok';
    statusEl.textContent = t(
      `✓ Kilit açıldı: "${new TextDecoder().decode(decrypted)}"`,
      `✓ Unlocked: "${new TextDecoder().decode(decrypted)}"`,
    );
  } catch {
    statusEl.className = 'lab-status bad';
    statusEl.textContent = t(
      'Şifreleme demosu başlatılamadı.',
      'The encryption demo could not start.',
    );
  }
}

async function runTamperTest() {
  if (!lastEnvelope) await runLiveEncrypt();
  if (!lastEnvelope) return;
  const outEl = document.getElementById('cipher-output');
  const statusEl = document.getElementById('decrypt-status');
  const key = await ensureDemoKey();
  const cipherBytes = b64ToBuf(lastEnvelope.c);
  cipherBytes[0] ^= 0xff;
  outEl.textContent = 'e2ee:v1:' + btoa(JSON.stringify({ ...lastEnvelope, c: bufToB64(cipherBytes) }));

  try {
    await crypto.subtle.decrypt(
      { name: 'AES-GCM', iv: b64ToBuf(lastEnvelope.n), additionalData: new TextEncoder().encode(DEMO_AAD) },
      key,
      cipherBytes,
    );
  } catch {
    statusEl.className = 'lab-status bad';
    statusEl.textContent = t(
      '✕ Paket değiştirildiği için kilit açılmadı.',
      '✕ The packet was changed, so the lock refused to open.',
    );
  }
}

// ─────────────────────────────── Başlangıç ──────────────────────────────────
document.addEventListener('DOMContentLoaded', () => {
  detectedPlatform = detectPlatform();
  setLang(currentLang);
  void loadRelease();
  void runLiveEncrypt();
});
