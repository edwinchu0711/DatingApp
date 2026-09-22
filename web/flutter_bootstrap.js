{{flutter_js}}
{{flutter_build_config}}

const appBase = new URL('.', document.baseURI);
_flutter.loader.load({config: {canvasKitBaseUrl: new URL('canvaskit/', appBase).href}});

// Public app resources only; account content is managed by cache_bridge.js.
if ('serviceWorker' in navigator) {
  addEventListener('load', () => {
    const hadController = Boolean(navigator.serviceWorker.controller);
    let reloading = false;
    navigator.serviceWorker.addEventListener('controllerchange', () => {
      if (!hadController || reloading) return;
      reloading = true;
      window.location.reload();
    });
    navigator.serviceWorker.register(new URL('app-shell-sw.js', appBase), {
      scope: appBase.pathname,
      updateViaCache: 'none',
    }).then(async registration => {
      await registration.update();
      registration.waiting?.postMessage({type: 'SKIP_WAITING'});
    }).catch(error => console.info('Offline app shell unavailable:', error));
  });
}
