// Development-only replacement for a previously installed release app shell.
// scripts/build_web.sh replaces this file with the versioned offline worker.
// Without a valid script at this URL, flutter run serves index.html instead,
// so the old cache-first worker cannot update and keeps serving the old app.
// Never delete caches, IndexedDB, cookies, or account data here.
self.addEventListener('install', event => {
  event.waitUntil(self.skipWaiting());
});
self.addEventListener('message', event => {
  if (event.data?.type === 'SKIP_WAITING') {
    event.waitUntil(self.skipWaiting());
  }
});
self.addEventListener('activate', event => {
  event.waitUntil((async () => {
    await self.clients.claim();
    await self.registration.unregister();
  })());
});
// No fetch handler: development requests always reach the running dev server.
