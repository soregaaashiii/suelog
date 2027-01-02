const CACHE = "suelog-offline-v1"
const OFFLINE = "/offline.html"
self.addEventListener("install", event => {
  event.waitUntil(caches.open(CACHE).then(cache => cache.add(OFFLINE)))
})
self.addEventListener("activate", event => {
  event.waitUntil(caches.keys().then(keys => Promise.all(keys.filter(key => key.startsWith("suelog-offline-") && key !== CACHE).map(key => caches.delete(key)))).then(() => self.clients.claim()))
})
self.addEventListener("fetch", event => {
  const request = event.request, url = new URL(request.url)
  if (request.method !== "GET" || request.mode !== "navigate" || url.origin !== self.location.origin) return
  if (!/^\/(?:$|map$|saved$|statistics$|guide\/smoking$|en\/guide\/smoking$|chains(?:\/[^/]+)*$|areas(?:\/[^/]+)*$|stations(?:\/[^/]+)*$|shops\/[1-9][0-9]*$|articles(?:\/[^/]+)?$|umeda(?:\/[^/]+)*$|namba(?:\/[^/]+)*$)/.test(url.pathname)) return
  // Never cache a page, a shop record, authentication, form or affiliate URL.
  event.respondWith(fetch(request).catch(async () => (await caches.match(OFFLINE)) || new Response("通信できません。店舗情報は表示できません。", { status: 503, headers: { "Content-Type": "text/plain; charset=utf-8" } })))
})
