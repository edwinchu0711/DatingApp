import 'cache_bridge_fixture_stub.dart'
    if (dart.library.js_interop) 'cache_bridge_fixture_web.dart'
    as platform;

/// Browser widget tests use MemoryCacheStore and do not load web/index.html.
/// Supply only its invalidation registration hook, never real browser storage.
void prepareCacheBridgeFixture() => platform.prepareCacheBridgeFixture();
