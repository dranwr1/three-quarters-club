"use strict";

const CACHE_NAME = "three-quarters-club-static-v1";
const STATIC_ASSETS = [
  "./index.html",
  "./manifest.json",
  "./apple-touch-icon.png",
  "./icon.svg",
  "./IMG_2885.jpeg"
];

self.addEventListener("install",event=>{
  event.waitUntil(
    caches.open(CACHE_NAME)
      .then(cache=>cache.addAll(STATIC_ASSETS))
      .then(()=>self.skipWaiting())
  );
});

self.addEventListener("activate",event=>{
  event.waitUntil(
    caches.keys()
      .then(keys=>Promise.all(
        keys
          .filter(key=>key.startsWith("three-quarters-club-static-")&&key!==CACHE_NAME)
          .map(key=>caches.delete(key))
      ))
      .then(()=>self.clients.claim())
  );
});

self.addEventListener("fetch",event=>{
  const request=event.request;
  if(request.method!=="GET")return;

  const url=new URL(request.url);
  if(url.origin!==self.location.origin)return;

  const appBase=new URL(self.registration.scope);
  const appPath=appBase.pathname;
  const isAppNavigation=request.mode==="navigate"&&
    (url.pathname===appPath||url.pathname===`${appPath}index.html`);
  if(isAppNavigation){
    event.respondWith(
      fetch(request).then(async response=>{
        if(response.ok&&response.type==="basic"){
          const cache=await caches.open(CACHE_NAME);
          await cache.put(new URL("./index.html",appBase).href,response.clone());
        }
        return response;
      }).catch(async()=>{
        const cachedIndex=await caches.match(new URL("./index.html",appBase).href);
        return cachedIndex||Response.error();
      })
    );
    return;
  }

  const assetUrl=STATIC_ASSETS
    .map(asset=>new URL(asset,appBase))
    .find(asset=>asset.pathname===url.pathname&&url.search==="");
  if(!assetUrl)return;

  event.respondWith(
    caches.match(assetUrl.href).then(cached=>cached||fetch(request))
  );
});
