{{flutter_js}}
{{flutter_build_config}}

const appBase = new URL('.', document.baseURI);
_flutter.loader.load({config: {canvasKitBaseUrl: new URL('canvaskit/', appBase).href}});

// Public app resources only; account content is managed by cache_bridge.js.
if ('serviceWorker' in navigator) {
  addEventListener('load', () => {
    navigator.serviceWorker.register(new URL('app-shell-sw.js', appBase), {scope: appBase.pathname})
      .catch(error => console.info('Offline app shell unavailable:', error));
  });
}
