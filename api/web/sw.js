const cache = 'remote-shell-2.11.0'
const files = [
  './',
  'web.css',
  'app.js',
  'attachments.js',
  'voice.js',
  'winter.js',
  'mic.js',
  'gate.js',
  'cache.js',
  'remote.svg',
  'manifest.webmanifest',
  'icon-192.png',
  'icon-512.png',
  'vendor/markdown-it.min.js',
  'vendor/cyrillic.woff2',
  'vendor/latin.woff2',
  'vendor/icons.ttf',
  'vendor/workletProcessor.js',
  'vendor/rnnoise.wasm',
]
const shell = new Set(files.map((x) => new URL(x, self.location).href))
self.addEventListener('install', (e) =>
  e.waitUntil(
    caches
      .open(cache)
      .then((c) => c.addAll(files))
      .then(() => self.skipWaiting()),
  ),
)
self.addEventListener('activate', (e) =>
  e.waitUntil(
    (async () => {
      for (const id of await caches.keys())
        if (id.startsWith('remote-shell-') && id !== cache) await caches.delete(id)
      await self.clients.claim()
    })(),
  ),
)
self.addEventListener('fetch', (e) => {
  if (e.request.method === 'GET' && shell.has(e.request.url))
    e.respondWith(caches.open(cache).then(async (c) => (await c.match(e.request)) || fetch(e.request)))
})
