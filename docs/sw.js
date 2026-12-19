// Keep cache operations inside this project's namespace on GitHub Pages.
const prefix = 'quickbreak-shell-';
const current = prefix + '1';
const files = ['./','index.html','app.css','app.js','install.js','app.webmanifest',
  'icon-192.png','icon-512.png','pose.js', 'license.txt'];
self.addEventListener('install', event => {
  event.waitUntil(caches.open(current).then(cache => cache.addAll(
    files.map(file => new Request(file, {cache:'reload'})))));
});
self.addEventListener('activate', event => {
  event.waitUntil((async () => {
    for (const key of await caches.keys()) {
      if (key.startsWith(prefix) && key !== current) await caches.delete(key);
    }
    await self.clients.claim();
  })());
});
self.addEventListener('fetch', event => {
  const request = event.request;
  if (request.method !== 'GET' || !request.url.startsWith(self.registration.scope)) return;
  event.respondWith(caches.open(current).then(async cache =>
    (await cache.match(request, {ignoreSearch:true})) || fetch(request)));
});
