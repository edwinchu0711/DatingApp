// Firebase Cloud Messaging service worker for the Folks web app.
// Handles background push notifications while the app is closed or in the
// background. The Flutter app itself registers this file via
// FirebaseMessaging.getToken() (firebase_messaging_web).
//
// NOTE: the Firebase config below must match lib/firebase_options.dart (web),
// and the deployed path (/dating-app-pages/) must match the GitHub Pages repo.
importScripts('https://www.gstatic.com/firebasejs/10.12.2/firebase-app-compat.js');
importScripts('https://www.gstatic.com/firebasejs/10.12.2/firebase-messaging-compat.js');

firebase.initializeApp({
  apiKey: 'AIzaSyAlDuYjKw2NvMNUAGbG_lEEMdYqckZFm4k',
  appId: '1:646275855157:web:e0de223894b88e5f7e927c',
  messagingSenderId: '646275855157',
  projectId: 'mis-project-753b3',
  authDomain: 'mis-project-753b3.firebaseapp.com',
  storageBucket: 'mis-project-753b3.firebasestorage.app',
  measurementId: 'G-69FVLMD7CW',
});

const messaging = firebase.messaging();

messaging.onBackgroundMessage((payload) => {
  const notificationTitle = payload.notification?.title ?? '新訊息';
  const notificationOptions = {
    body: payload.notification?.body ?? '',
    icon: '/dating-app-pages/icons/Icon-192.png',
    badge: '/dating-app-pages/icons/Icon-192.png',
    data: payload.data,
  };
  self.registration.showNotification(notificationTitle, notificationOptions);
});

self.addEventListener('notificationclick', (event) => {
  event.notification.close();
  // The Flutter app picks up the notification payload on startup via
  // FirebaseMessaging.onMessageOpenedApp / getInitialMessage and navigates
  // to the right chat room, so we just focus/open the app root.
  const url = '/dating-app-pages/';
  event.waitUntil(
    clients.matchAll({ type: 'window', includeUncontrolled: true }).then((list) => {
      for (const client of list) {
        if ('focus' in client) {
          client.navigate(url);
          return client.focus();
        }
      }
      return clients.openWindow(url);
    }),
  );
});
