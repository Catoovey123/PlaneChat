// PlaneChat service worker — offline app-shell cache.
// Needs https/localhost + a supporting browser. Chrome/Android/
// desktop: installable PWA, shell offline after first load.
// Bluefy: service-worker support limited/unreliable — Bluetooth
// still works, don't count on install. iOS Safari: install exists
// but no Web Bluetooth. file://: no service worker.
// Bump CACHE when shell files change.
const CACHE = "planechat-shell-v1";
const SHELL = [
  "./", "./index.html", "./planechat.html",
  "./css/app.css",
  "./js/app.js", "./js/protocol.js", "./js/transport.js",
  "./js/storage.js",
  "./manifest.webmanifest",
  "./icons/icon.svg", "./icons/icon-192.png", "./icons/icon-512.png",
];

self.addEventListener("install", (event) => {
  event.waitUntil(
    caches.open(CACHE)
      .then((cache) => Promise.allSettled(SHELL.map((u) => cache.add(u))))
      .then(() => self.skipWaiting()));
});

self.addEventListener("activate", (event) => {
  event.waitUntil(
    caches.keys()
      .then((keys) => Promise.all(
        keys.filter((k) => k !== CACHE).map((k) => caches.delete(k))))
      .then(() => self.clients.claim()));
});

self.addEventListener("fetch", (event) => {
  const { request } = event;
  if (request.method !== "GET") return;
  const url = new URL(request.url);
  if (url.origin !== self.location.origin) return;
  event.respondWith(
    caches.match(request, { ignoreSearch: true }).then((cached) => {
      const network = fetch(request).then((response) => {
        if (response.ok) {
          const copy = response.clone();
          caches.open(CACHE).then((cache) => cache.put(request, copy));
        }
        return response;
      }).catch(() => cached);
      return cached || network;
    }));
});
