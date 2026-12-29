// Lets the web app open without a connection. The newest version always comes
// first: the stored copy is only used when the network cannot be reached.

const CACHE = 'app';

const isAppFile = (url) =>
  url.origin === location.origin && !url.pathname.startsWith('/auth/') && !url.pathname.startsWith('/privacy');

addEventListener('install', () => skipWaiting());
addEventListener('activate', (event) => event.waitUntil(clients.claim()));

addEventListener('message', (event) => {
  const files = event.data.filter((f) => isAppFile(new URL(f)));
  event.waitUntil(
    caches.open(CACHE).then((cache) => Promise.allSettled(files.map((f) => cache.add(f)))),
  );
});

addEventListener('fetch', (event) => {
  const { request } = event;
  const url = new URL(request.url);
  if (request.method !== 'GET' || !isAppFile(url)) return;
  // Every page is the same app, whatever follows the "?".
  const key = request.mode === 'navigate' ? location.origin + '/' : request;
  event.respondWith(
    (async () => {
      const cache = await caches.open(CACHE);
      try {
        const response = await fetch(request);
        if (response.ok) event.waitUntil(cache.put(key, response.clone()));
        return response;
      } catch (e) {
        const stored = await cache.match(key);
        if (stored) return stored;
        throw e;
      }
    })(),
  );
});
