const C='toon-v17',S=['./','config.js','manifest.webmanifest','icon-192.png'];
self.addEventListener('install',e=>e.waitUntil(caches.open(C).then(c=>c.addAll(S.map(x=>new Request(x,{cache:'reload'})))).then(()=>self.skipWaiting())));
self.addEventListener('activate',e=>e.waitUntil(caches.keys().then(k=>Promise.all(k.filter(x=>x!==C).map(x=>caches.delete(x)))).then(()=>self.clients.claim())));
self.addEventListener('fetch',e=>{const u=new URL(e.request.url);
if(e.request.method!=='GET'||u.origin!==location.origin||/\/(api|happ_|hdrv_|hcb_|tsc\/|boilerstatus|cgi-bin)/.test(u.pathname)||/(version\.txt|update\.json|weather\.json|climate\.log|tpwa\.token|tile\.json)$/.test(u.pathname))return;
// no-cache: altijd navragen. De Toon geeft geen bewaartermijn mee, dan mag een browser een oude pagina nog dagen gebruiken.
e.respondWith(fetch(e.request,{cache:'no-cache'}).then(r=>{if(r.ok){const cp=r.clone();caches.open(C).then(c=>c.put(e.request,cp))}return r}).catch(()=>caches.match(e.request)))});
// Meldingen van de Toon. De browser eist dat er altijd iets getoond wordt, ook als de inhoud niet te lezen is.
self.addEventListener('push',e=>{let d={};try{d=e.data.json()}catch{}
const o={body:d.b||'Open de app om te kijken.',icon:'icon-192.png',badge:'icon-192.png',lang:'nl',tag:d.k||'toon',renotify:true,timestamp:(d.d||Date.now()/1e3)*1e3,data:{u:d.u||''}};
if(d.p>=5){o.requireInteraction=true;o.vibrate=[400,150,400,150,800]}
e.waitUntil(self.registration.showNotification(d.t||'Je Toon',o))});
self.addEventListener('notificationclick',e=>{e.notification.close();const u=/^[a-z]{1,20}$/.test(e.notification.data&&e.notification.data.u||'')?'#'+e.notification.data.u:'',doel=new URL('./'+u,self.registration.scope).href;
e.waitUntil(self.clients.matchAll({type:'window',includeUncontrolled:true}).then(L=>{const w=L.find(x=>x.url.startsWith(self.registration.scope));return w?w.focus().then(x=>u&&x.postMessage({ga:u.slice(1)})):self.clients.openWindow(doel)}))});
