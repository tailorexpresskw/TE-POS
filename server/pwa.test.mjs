import {mkdtempSync} from 'node:fs';
import {tmpdir} from 'node:os';
import path from 'node:path';
import {createApp} from './index.mjs';
import {test} from 'node:test';
import assert from 'node:assert/strict';
import vm from 'node:vm';
import {readFileSync} from 'node:fs';

test('PWA install assets and service worker keep business data online and notification clicks preserve open carts',async()=>{
  const manifest=JSON.parse(readFileSync('frontend/web/manifest.json','utf8'));
  assert.equal(manifest.display,'standalone');assert.equal(manifest.scope,'/pos/');
  for(const size of ['192x192','512x512'])assert.ok(manifest.icons.some(icon=>icon.sizes===size&&icon.type==='image/png'));
  const handlers={},cached=[],shown=[],messages=[];let focused=false,responded=false;
  const context={URL,fetch:async()=>{throw new Error('offline');},caches:{
    open:async()=>({addAll:async paths=>cached.push(...paths)}),keys:async()=>[],delete:async()=>true,match:async()=>({offline:true}),
  },self:{
    location:{origin:'https://pos.example'},addEventListener:(name,fn)=>handlers[name]=fn,skipWaiting:async()=>{},
    registration:{scope:'https://pos.example/pos/',showNotification:async(title,options)=>shown.push({title,options})},
    clients:{claim:async()=>{},matchAll:async()=>[{url:'https://pos.example/pos/',focus:async()=>{focused=true;},postMessage:message=>messages.push(message)}],openWindow:async()=>{throw new Error('Do not replace an existing open cart.');}},
  }};
  vm.runInNewContext(readFileSync('frontend/web/sw.js','utf8'),context);
  let pending;
  handlers.install({waitUntil:p=>pending=p});await pending;
  assert.ok(cached.includes('./offline.html'));assert.ok(cached.every(p=>!p.includes('/api/')&&!p.includes('main.dart.js')));
  handlers.fetch({request:{mode:'same-origin',url:'https://pos.example/api/data'},respondWith:()=>{responded=true;}});assert.equal(responded,false);
  handlers.fetch({request:{mode:'navigate',url:'https://pos.example/pos/'},respondWith:p=>pending=p});assert.equal((await pending).offline,true);
  handlers.push({data:{json:()=>({notificationId:'notice-1',body:'PRIVATE CUSTOMER DETAILS'})},waitUntil:p=>pending=p});await pending;
  assert.equal(shown[0].options.tag,'notice-1');assert.ok(!JSON.stringify(shown).includes('PRIVATE CUSTOMER DETAILS'));
  handlers.notificationclick({notification:{close(){}},waitUntil:p=>pending=p});await pending;
  assert.equal(focused,true);assert.equal(messages[0].type,'open-notifications');
});


test('POS assets can revalidate and session data still bypasses caches', async ()=>{
  const dataDirectory=mkdtempSync(path.join(tmpdir(),'te-pos-pwa-'));
  const app=await createApp({dataDirectory,production:false,push:false});
  try{
    await new Promise(resolve=>app.server.listen(0,'127.0.0.1',resolve));
    const origin='http://127.0.0.1:'+app.server.address().port;
    const asset=origin+'/pos/flutter_bootstrap.js';
    const first=await fetch(asset);
    assert.equal(first.status,200);
    const tag=first.headers.get('etag');
    assert.match(tag,/^W\/".+"$/);
    const bytes=await first.text();
    assert.ok(bytes.includes('main.dart.js'));
    const cached=await fetch(asset,{headers:{'If-None-Match':'"old-version", '+tag.slice(2)}});
    assert.equal(cached.status,304);
    assert.equal(await cached.text(),'');
    assert.equal(cached.headers.get('etag'),tag);
    const changed=await fetch(asset,{method:'HEAD',headers:{'If-None-Match':'"old-version"'}});
    assert.equal(changed.status,200);
    assert.equal(Number(changed.headers.get('content-length')),Buffer.byteLength(bytes));
    const html=await (await fetch(origin+'/pos/')).text();
    assert.ok(html.includes('rel="preload" href="main.dart.js" as="script"'));
    const auth=await fetch(origin+'/api/auth/status',{headers:{'If-None-Match':'*'}});
    assert.equal(auth.status,200);
    assert.equal(auth.headers.get('cache-control'),'no-store');
    assert.equal(auth.headers.get('etag'),null);
  }finally{
    await app.close();
  }
});
