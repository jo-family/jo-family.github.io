// 아버지 유튜브 v002 - 앱 설치용 (항상 최신 화면을 인터넷에서 받음)
self.addEventListener('install', e => self.skipWaiting());
self.addEventListener('activate', e => e.waitUntil(self.clients.claim()));
self.addEventListener('fetch', e => { if (e.request.method === 'GET') e.respondWith(fetch(e.request)); });