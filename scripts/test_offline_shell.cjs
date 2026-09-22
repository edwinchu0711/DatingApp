const fs = require('node:fs');
const vm = require('node:vm');
const assert = require('node:assert/strict');
const source = fs.readFileSync('build/web/app-shell-sw.js', 'utf8');

(async () => {
  for (const base of ['/', '/dating-app-pages/']) {
    const handlers = {};
    const stored = new Map();
    const names = new Set(['firebase-push-cache', 'other-site-cache']);
    let skipped = false;
    const scope = `https://example.test${base}`;
    const cache = {
      addAll: async urls => { for (const url of urls) stored.set(url, `cached:${url}`); },
      match: async key => stored.get(key),
    };
    vm.runInNewContext(source, {
      URL, Set,
      self: { registration: {scope}, addEventListener: (type, handler) => handlers[type] = handler,
        clients: {claim: async () => {}},
        skipWaiting: async () => { skipped = true; },
      },
      caches: {open: async key => {names.add(key); return cache;}, keys: async () => [...names], delete: async key => names.delete(key)},
      fetch: async () => { throw Error('offline'); },
    });
    let pending;
    handlers.install({waitUntil: promise => pending = promise});
    await pending;
    assert.equal(skipped, true);
    assert(stored.has(`${scope}index.html`));
    assert(stored.has(`${scope}main.dart.js`));
    const encodedName = fs.readdirSync('build/web/assets/assets/images').find(name => name.includes('%'));
    assert(encodedName, 'fixture must include an already percent-encoded filename');
    const encodedUrl = `${scope}assets/assets/images/${encodeURIComponent(encodedName)}`;
    assert(stored.has(encodedUrl), 'literal percent signs in filesystem names must be encoded for HTTP');
    assert([...stored.keys()].some(url => url.includes('NotoSansTC.ttf')));
    const request = (url, mode = 'cors', method = 'GET') => {
      let response;
      handlers.fetch({request: {url, mode, method}, respondWith: value => response = value});
      return response;
    };
    assert.equal(await request(`${scope}?push_chat_surface=pair`, 'navigate'), `cached:${scope}index.html`);
    assert.equal(await request(`${scope}main.dart.js`), `cached:${scope}main.dart.js`);
    assert.equal(request(`${scope}api/messages/private`), undefined);
    assert.equal(request('https://service.misproject.us.ci/api/messages/private'), undefined);
    assert.equal(request(`${scope}index.html`, 'cors', 'POST'), undefined);
    handlers.activate({waitUntil: promise => pending = promise});
    await pending;
    handlers.message({
      data: {type: 'SKIP_WAITING'},
      waitUntil: promise => pending = promise,
    });
    await pending;
    assert.equal(skipped, true);
    assert(names.has('firebase-push-cache'));
    assert(names.has('other-site-cache'));
  }
  console.log('Offline shell: root/subpath navigation, offline resources, API exclusion and push cache isolation passed.');
})().catch(error => {console.error(error); process.exitCode = 1;});
