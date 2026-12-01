// Bilingual TR / EN switcher
let currentLang = localStorage.getItem('ghost_web_lang') || 'tr';

function setLang(lang) {
  currentLang = lang === 'en' ? 'en' : 'tr';
  localStorage.setItem('ghost_web_lang', currentLang);
  document.documentElement.lang = currentLang;

  const btnTr = document.getElementById('btn-tr');
  const btnEn = document.getElementById('btn-en');
  if (btnTr && btnEn) {
    btnTr.classList.toggle('active', currentLang === 'tr');
    btnEn.classList.toggle('active', currentLang === 'en');
  }

  document.querySelectorAll('[data-tr]').forEach((el) => {
    const val = el.getAttribute(currentLang === 'en' ? 'data-en' : 'data-tr');
    if (val) el.textContent = val;
  });

  renderMockChannel(activeMockIndex);
  detectUserOS();
}

// OS Detection for Official Download Center
function detectUserOS() {
  const ua = (navigator.userAgent || '').toLowerCase();
  const titleEl = document.getElementById('os-rec-title');
  const btnEl = document.getElementById('os-rec-btn');

  document.querySelectorAll('.download-card').forEach((c) => c.classList.remove('recommended'));

  let target = 'linux';
  let labelTr = 'Linux (x86_64) Kurulum Betiği — v3.5.0';
  let labelEn = 'Linux (x86_64) Installer Script — v3.5.0';
  let href = 'https://huggingface.co/datasets/gezgin1314/ghost-chat-downloads/resolve/main/GHOST_CHAT_Linux_Kurulum_x64.sh?download=true';

  if (ua.includes('android')) {
    target = 'android';
    labelTr = 'Android APK İstemcisi — v3.5.0 (49 MB)';
    labelEn = 'Android APK Client — v3.5.0 (49 MB)';
    href = 'https://huggingface.co/datasets/gezgin1314/ghost-chat-downloads/resolve/main/GHOST_CHAT_Android.apk?download=true';
  } else if (ua.includes('win')) {
    target = 'windows';
    labelTr = 'Windows 64-bit Kurulum Sihirbazı — yayınlanan paket (17 MB)';
    labelEn = 'Windows 64-bit Setup Installer — published package (17 MB)';
    href = 'https://huggingface.co/datasets/gezgin1314/ghost-chat-downloads/resolve/main/GHOST_CHAT_Kurulum_x64.exe?download=true';
  } else {
    target = 'linux';
    labelTr = 'Linux (x86_64) Kurulum Betiği — v3.5.0 (27 MB)';
    labelEn = 'Linux (x86_64) Installer Script — v3.5.0 (27 MB)';
    href = 'https://huggingface.co/datasets/gezgin1314/ghost-chat-downloads/resolve/main/GHOST_CHAT_Linux_Kurulum_x64.sh?download=true';
  }

  const card = document.getElementById(`dl-card-${target}`);
  if (card) card.classList.add('recommended');
  if (titleEl) titleEl.textContent = currentLang === 'en' ? labelEn : labelTr;
  if (btnEl) btnEl.setAttribute('href', href);
}

// Copy helper for terminal command & SHA-256 checksums
function copyText(text, btn) {
  navigator.clipboard?.writeText(text).then(() => {
    const orig = btn.textContent;
    btn.textContent = currentLang === 'en' ? 'Copied' : 'Kopyalandı';
    btn.style.color = '#34d399';
    setTimeout(() => {
      btn.textContent = orig;
      btn.style.color = '';
    }, 1800);
  });
}

// Interactive Hero App Mockup
let activeMockIndex = 0;
const mockChannels = [
  {
    pill: 'Kilitli sohbet',
    titleTr: 'Ayşe · sadece ikiniz',
    titleEn: 'Ayşe · just the two of you',
    sub: 'Bu yazışmayı başkası okuyamaz',
    msgs: [
      {
        av: 'AY',
        user: 'Ayşe',
        time: '20:14',
        tr: 'Kamp ateşine geliyor musun? Mangalda yer var.',
        en: 'Coming to the campfire? There is room by the grill.',
      },
      {
        av: 'CE',
        user: 'Cafer',
        time: '20:15',
        tr: 'Geliyorum. İskelenin ucundan sesim kısık gelsin, ateşin yanına oturunca açılır.',
        en: 'On my way. I will sound quiet from the pier and loud once I sit by the fire.',
        guardTr: 'Bu mesaj kilitli gitti',
        guardEn: 'This message left locked',
      },
    ],
  },
  {
    pill: '142 kişi çevrimiçi',
    titleTr: '#genel · bu akşam',
    titleEn: '#general · tonight',
    sub: '142 kişi çevrimiçi',
    msgs: [
      {
        av: 'MK',
        user: 'Mert',
        time: '20:18',
        tr: 'Kütüphanede yer var. Rakı masasına geçince bağırarak konuşmayın.',
        en: 'The library has seats. Please do not shout once you move to the rakı table.',
        guardTr: 'Şüpheli bağlantılar sohbette uyarılır',
        guardEn: 'Suspicious links get a warning in chat',
      },
    ],
  },
  {
    pill: '3D oda · mekansal ses',
    titleTr: 'Kamp ateşi · 4 kişi ayakta',
    titleEn: 'Campfire · 4 people standing',
    sub: 'Yürü · otur · yakın olanı duy',
    msgs: [
      {
        av: 'GC',
        user: 'Oda',
        time: 'CANLI',
        tr: 'Ateşin yanındakinin sesi dolu. İskelenin ucundakinin sesi kısık.',
        en: 'The person by the fire is loud. The one at the end of the pier is quiet.',
        guardTr: 'Mesafe kazancı açık · Ctrl+Shift+M mikrofon',
        guardEn: 'Distance gain on · Ctrl+Shift+M mic',
      },
    ],
  },
];

function renderMockChannel(idx) {
  const ch = mockChannels[idx] || mockChannels[0];
  const pill = document.getElementById('mock-pill');
  const title = document.getElementById('mock-title');
  const sub = document.getElementById('mock-sub');
  const feed = document.getElementById('mock-feed');
  if (!feed) return;

  pill.textContent = ch.pill;
  title.textContent = currentLang === 'en' ? ch.titleEn : ch.titleTr;
  sub.textContent = ch.sub;

  feed.innerHTML = ch.msgs
    .map((m) => {
      const text = currentLang === 'en' ? m.en : m.tr;
      const guard = currentLang === 'en' ? m.guardEn : m.guardTr;
      return `
        <div class="msg-item">
          <div class="msg-avatar">${m.av}</div>
          <div>
            <div class="msg-meta">${m.user} <span>${m.time}</span></div>
            <div class="msg-text">${text}</div>
            ${guard ? `<div class="guard-alert">${guard}</div>` : ''}
          </div>
        </div>
      `;
    })
    .join('');
}

function switchMock(idx, btn) {
  activeMockIndex = idx;
  document.querySelectorAll('.chan-btn').forEach((b) => b.classList.remove('active'));
  if (btn) btn.classList.add('active');
  renderMockChannel(idx);
}

// Real Browser WebCrypto AES-256-GCM Sandbox
let demoCryptoKey = null;
let lastEnvelope = null;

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
  demoCryptoKey = await crypto.subtle.generateKey(
    { name: 'AES-GCM', length: 256 },
    true,
    ['encrypt', 'decrypt']
  );
  const raw = new Uint8Array(await crypto.subtle.exportKey('raw', demoCryptoKey));
  const digest = new Uint8Array(await crypto.subtle.digest('SHA-512', raw));
  const groups = [];
  for (let i = 0; i < 12; i++) {
    const chunk = (digest[i * 3] << 16) | (digest[i * 3 + 1] << 8) | digest[i * 3 + 2];
    groups.push(String(chunk % 100000).padStart(5, '0'));
  }
  const safetyEl = document.getElementById('safety-num');
  if (safetyEl) {
    safetyEl.textContent =
      groups.slice(0, 6).join(' ') + '  ·  ' + groups.slice(6).join(' ');
  }
  return demoCryptoKey;
}

async function runLiveEncrypt() {
  const inputEl = document.getElementById('plain-input');
  const outEl = document.getElementById('cipher-output');
  const statusEl = document.getElementById('decrypt-status');
  if (!inputEl || !outEl || !statusEl) return;

  const key = await ensureDemoKey();
  const iv = crypto.getRandomValues(new Uint8Array(12));
  const aad = new TextEncoder().encode('uid_alice|uid_bob');
  const encoded = new TextEncoder().encode(inputEl.value || 'Ghost Chat');

  const cipherBuf = await crypto.subtle.encrypt(
    { name: 'AES-GCM', iv, additionalData: aad },
    key,
    encoded
  );

  lastEnvelope = {
    v: 1,
    alg: 'X25519-HKDF-AES256GCM',
    aad: 'uid_alice|uid_bob',
    n: bufToB64(iv),
    c: bufToB64(cipherBuf),
  };

  const wire = 'e2ee:v1:' + btoa(JSON.stringify(lastEnvelope));
  outEl.textContent = wire;

  const decrypted = await crypto.subtle.decrypt(
    { name: 'AES-GCM', iv, additionalData: aad },
    key,
    cipherBuf
  );
  const clearText = new TextDecoder().decode(decrypted);
  statusEl.style.color = 'var(--success)';
  statusEl.textContent =
    currentLang === 'en'
      ? `The lock opened. The sentence is: "${clearText}"`
      : `Kilit açıldı. Cümle şu: "${clearText}"`;
}

async function runTamperTest() {
  const outEl = document.getElementById('cipher-output');
  const statusEl = document.getElementById('decrypt-status');
  if (!lastEnvelope) await runLiveEncrypt();

  const key = await ensureDemoKey();
  const cipherBytes = b64ToBuf(lastEnvelope.c);
  cipherBytes[0] ^= 0xff;

  outEl.textContent =
    'e2ee:v1:' +
    btoa(JSON.stringify({ ...lastEnvelope, c: bufToB64(cipherBytes) }));

  try {
    await crypto.subtle.decrypt(
      {
        name: 'AES-GCM',
        iv: b64ToBuf(lastEnvelope.n),
        additionalData: new TextEncoder().encode('uid_alice|uid_bob'),
      },
      key,
      cipherBytes
    );
  } catch {
    statusEl.style.color = 'var(--danger)';
    statusEl.textContent =
      currentLang === 'en'
        ? 'One letter was changed, so the lock refused to open.'
        : 'Bir harf değiştiği için kilit açılmadı.';
  }
}

document.addEventListener('DOMContentLoaded', () => {
  setLang(currentLang);
  runLiveEncrypt();
});
