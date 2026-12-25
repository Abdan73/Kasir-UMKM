const CACHE_NAME = 'pos-sembako-shell-v2';
const ASSETS = [
  './',
  './index.html',
  './manifest.webmanifest'
];

self.addEventListener('install', (event) => {
  event.waitUntil(
    caches.open(CACHE_NAME).then((cache) => cache.addAll(ASSETS)).then(() => self.skipWaiting())
  );
});

self.addEventListener('activate', (event) => {
  event.waitUntil(
    caches.keys().then((keys) =>
      Promise.all(keys.filter((k) => k !== CACHE_NAME).map((k) => caches.delete(k)))
    ).then(() => self.clients.claim())
  );
});

self.addEventListener('fetch', (event) => {
  if (event.request.method !== 'GET') return;
  const url = new URL(event.request.url);
  if (url.origin !== self.location.origin) return;

  const isShellDoc =
    event.request.mode === 'navigate' ||
    url.pathname.endsWith('/') ||
    url.pathname.endsWith('/index.html') ||
    url.pathname.endsWith('/manifest.webmanifest');

  const fetchWithTimeout_ = async (request, timeoutMs = 4000) => {
    const controller = new AbortController();
    const timer = setTimeout(() => controller.abort(), timeoutMs);
    try {
      return await fetch(request, { signal: controller.signal });
    } finally {
      clearTimeout(timer);
    }
  };

  const offlineFallbackHtml = () =>
    new Response(
      `<!DOCTYPE html><html lang="id"><head><meta charset="UTF-8"><meta name="viewport" content="width=device-width,initial-scale=1"><title>Offline - POS Kasir</title><style>body{margin:0;min-height:100dvh;display:flex;align-items:center;justify-content:center;padding:20px;font-family:system-ui,-apple-system,sans-serif;background:#0f172a;color:#e2e8f0}.box{max-width:360px;width:100%;background:#1e293b;border:1px solid #334155;border-radius:14px;padding:20px;text-align:center}h2{margin:0 0 8px;font-size:18px}p{margin:0 0 16px;font-size:13px;color:#94a3b8;line-height:1.5}button{width:100%;padding:11px;border:0;border-radius:10px;background:#0f766e;color:#fff;font-weight:700;font-size:13px;cursor:pointer}</style></head><body><div class="box"><h2>Koneksi Terputus</h2><p>Halaman kasir belum sempat tersimpan di cache perangkat ini. Periksa jaringan lalu coba muat ulang.</p><button onclick="location.reload()">Muat Ulang</button></div></body></html>`,
      { status: 503, statusText: 'Service Unavailable', headers: { 'Content-Type': 'text/html; charset=utf-8' } }
    );

  if (isShellDoc) {
    event.respondWith(
      fetchWithTimeout_(event.request, 3500)
        .then((res) => {
          if (res && res.ok) {
            const copy = res.clone();
            caches.open(CACHE_NAME).then((c) => c.put(event.request, copy));
          }
          return res;
        })
        .catch(async () => {
          const cached =
            (await caches.match(event.request)) ||
            (await caches.match('./index.html')) ||
            (await caches.match('./'));
          return cached || offlineFallbackHtml();
        })
    );
    return;
  }

  event.respondWith(
    caches.match(event.request).then(async (cached) => {
      try {
        const res = await fetchWithTimeout_(event.request, 4500);
        if (res && res.ok) {
          const copy = res.clone();
          caches.open(CACHE_NAME).then((c) => c.put(event.request, copy));
        }
        return res;
      } catch (_) {
        if (cached) return cached;
        if (event.request.destination === 'document') return offlineFallbackHtml();
        return new Response('', { status: 504, statusText: 'Gateway Timeout' });
      }
    })
  );
