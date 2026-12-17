// 봉다방 v008 (찜 공유 받기) - 앱 설치용. 화면(html)은 항상 인터넷에서 최신본을 받음
self.addEventListener('install', e => self.skipWaiting());
self.addEventListener('activate', e => e.waitUntil(self.clients.claim()));
self.addEventListener('fetch', e => {
  const r = e.request;
  if (r.method !== 'GET') return;
  if (r.mode === 'navigate') {
    e.respondWith(fetch(r.url, { cache: 'no-cache' }).catch(() => fetch(r)));
  } else {
    e.respondWith(fetch(r));
  }
});