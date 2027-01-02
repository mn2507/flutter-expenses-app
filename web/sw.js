// Lets the web app open without a connection, and quickly with one. Files under
// /v/ belong to one version and never change, so the stored copy is used. For
// everything else the newest comes first: the stored copy is only used when the
// network cannot be reached.

const CACHE = 'app-2';

const isAppFile = (url) =>
  url.origin === location.origin && !url.pathname.startsWith('/auth/') && !url.pathname.startsWith('/privacy');
const versionOf = (url) => new URL(url).pathname.match(/^\/v\/[^/]+\//)?.[0];

// The page knows whether problems may be reported, see reports.js.
const tell = async ({ name, stack }) => {
  for (const page of await clients.matchAll()) page.postMessage({ name, stack });
};
addEventListener('error', (event) => event.error && tell(event.error));

addEventListener('install', () => skipWaiting());
addEventListener('activate', (event) =>
  event.waitUntil(
    (async () => {
      for (const name of await caches.keys()) if (name !== CACHE) await caches.delete(name);
      await clients.claim();
    })(),
  ),
);

// The page tells which files it loaded, once it is running.
addEventListener('message', (event) => {
  const files = event.data.filter((f) => isAppFile(new URL(f)));
  const version = files.map(versionOf).find(Boolean);
  event.waitUntil(
    (async () => {
      const cache = await caches.open(CACHE);
      const stored = (await cache.keys()).map((r) => r.url);
      const old = version ? stored.filter((f) => (versionOf(f) ?? version) !== version) : [];
      await Promise.allSettled([
        ...old.map((f) => cache.delete(f)),
        // The first visit loaded these before this worker was there.
        ...files.filter((f) => !stored.includes(f)).map((f) => cache.add(f)),
      ]);
    })(),
  );
});

addEventListener('fetch', (event) => {
  const { request } = event;
  const url = new URL(request.url);
  if (request.method !== 'GET' || !isAppFile(url)) return;
  // The app is one page, whatever follows the "?". Another page must not be
  // stored in its place.
  if (request.mode === 'navigate' && url.pathname !== '/') return;
  const key = request.mode === 'navigate' ? location.origin + '/' : request;
  event.respondWith(
    (async () => {
      const cache = await caches.open(CACHE);
      if (versionOf(request.url)) {
        const stored = await cache.match(key);
        if (stored) return stored;
      }
      try {
        const response = await fetch(request);
        if (response.ok) event.waitUntil(cache.put(key, response.clone()).catch(tell));
        return response;
      } catch (e) {
        const stored = await cache.match(key);
        if (stored) return stored;
        throw e;
      }
    })(),
  );
});
