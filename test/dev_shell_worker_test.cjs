const test = require('node:test');
const assert = require('node:assert/strict');
const fs = require('node:fs');
const vm = require('node:vm');
const path = require('node:path');

test('development worker retires old shell without touching account data', async () => {
  const listeners = {};
  const calls = [];
  vm.runInNewContext(fs.readFileSync(path.join(__dirname, '../web/app-shell-sw.js'), 'utf8'), {
    self: {
      addEventListener: (name, callback) => { listeners[name] = callback; },
      skipWaiting: async () => { calls.push('skipWaiting'); },
      clients: {claim: async () => { calls.push('claim'); }},
      registration: {unregister: async () => { calls.push('unregister'); }},
    },
    // No caches/storage APIs: accessing them would fail this test.
  });
  const pending = [];
  listeners.install({waitUntil: promise => pending.push(promise)});
  await Promise.all(pending);
  listeners.activate({waitUntil: promise => pending.push(promise)});
  await Promise.all(pending);
  assert.deepEqual(calls, ['skipWaiting', 'claim', 'unregister']);
  assert.equal(listeners.fetch, undefined);
});
