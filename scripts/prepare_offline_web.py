#!/usr/bin/env python3
"""Generate an atomic, versioned offline app shell after flutter build web."""
import hashlib
import json
from pathlib import Path
import sys

root = Path(sys.argv[1] if len(sys.argv) > 1 else 'build/web')
required = ['index.html', 'flutter_bootstrap.js', 'main.dart.js', 'cache_bridge.js']
for name in required:
    if not (root / name).is_file():
        raise SystemExit(f'Missing build output: {name}')
files = sorted(p for p in root.rglob('*') if p.is_file() and p.name not in
               {'app-shell-sw.js', 'flutter_service_worker.js'} and p.suffix not in {'.map', '.symbols'})
version = hashlib.sha256(Path(__file__).read_bytes())
resources = []
for file in files:
    name = file.relative_to(root).as_posix()
    resources.append(name)
    version.update(name.encode())
    version.update(file.read_bytes())
worker = r'''
const VERSION = __VERSION__;
const FILES = __FILES__;
const PREFIX = 'folks-shell-' + new URL(self.registration.scope).pathname + '-';
const CACHE = PREFIX + VERSION;
const resources = new Set(FILES.map(file => new URL(file.split('/').map(encodeURIComponent).join('/'), self.registration.scope).href));
self.addEventListener('install', event => {
  // If any resource fails, keep the previous complete version.
  event.waitUntil(caches.open(CACHE).then(async cache => {
    await cache.addAll([...resources]);
    await self.skipWaiting();
  }));
});
self.addEventListener('message', event => {
  if (event.data?.type === 'SKIP_WAITING') {
    event.waitUntil(self.skipWaiting());
  }
});
self.addEventListener('activate', event => {
  event.waitUntil((async () => {
    for (const key of await caches.keys()) {
      if (key.startsWith(PREFIX) && key !== CACHE) await caches.delete(key);
    }
    await self.clients.claim();
  })());
});
self.addEventListener('fetch', event => {
  if (event.request.method !== 'GET') return;
  const url = new URL(event.request.url);
  const scope = new URL(self.registration.scope);
  if (url.origin !== scope.origin) return;
  let key = url.href.split('?')[0];
  if (event.request.mode === 'navigate' && (url.pathname === scope.pathname || url.pathname === scope.pathname + 'index.html')) {
    key = new URL('index.html', scope).href;
  }
  // No API responses, credentials, user images, or unknown paths enter this cache.
  if (!resources.has(key)) return;
  event.respondWith(caches.open(CACHE).then(async cache => (await cache.match(key)) || fetch(event.request)));
});
'''
worker = worker.replace('__VERSION__', json.dumps(version.hexdigest()[:20])).replace('__FILES__', json.dumps(resources))
(root / 'app-shell-sw.js').write_text(worker)
print(f'Offline shell: {len(resources)} resources, version {version.hexdigest()[:20]}')
