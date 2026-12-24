// guarda o jogo no telemóvel para abrir sem internet
const C='graxa-55375022',F=['./','index.html','manifest.webmanifest','icone-180.png','icone-192.png','icone-512.png','icone-m512.png'];
self.addEventListener('install',e=>e.waitUntil(caches.open(C).then(c=>c.addAll(F.map(f=>new Request(f,{cache:'reload'})))).then(()=>self.skipWaiting())));
self.addEventListener('activate',e=>e.waitUntil(caches.keys().then(k=>Promise.all(k.filter(n=>n.startsWith('graxa-')&&n!==C).map(n=>caches.delete(n)))).then(()=>self.clients.claim())));
self.addEventListener('fetch',e=>{if(e.request.method!=='GET'||new URL(e.request.url).origin!==location.origin)return;e.respondWith(caches.open(C).then(c=>c.match(e.request,{ignoreSearch:true})).then(m=>m||fetch(e.request)))});
