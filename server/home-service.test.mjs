import {test} from 'node:test';
import assert from 'node:assert/strict';
import {randomUUID} from 'node:crypto';
import path from 'node:path';
import {createApp} from './index.mjs';
import {createHomeServicePricing} from './home-service.mjs';

test('Booking price parsing excludes disabled or invalid areas and never falls back to a fixed fee',async()=>{
  let rows=[{areaEn:'Five',price:5,active:true},{areaEn:'Seven',price:7},{areaEn:'Ten',price:10},{areaEn:'Disabled',price:5,active:false},{areaEn:'Bad',price:'bad'},{areaEn:'Negative',price:-1},{areaEn:'Precise',price:'5.0001'}];
  const pricing=createHomeServicePricing({fetcher:async()=>new Response(JSON.stringify(rows))});
  assert.deepEqual((await pricing.prices()).areas.map(r=>r.fee),[5000,7000,10000]);
  await assert.rejects(pricing.quote({areaName:'Seven',fee:5000}),e=>e.status===409);
  assert.equal((await pricing.quote({areaName:'Ten',fee:10000})).fee,10000);
  rows=[];await assert.rejects(pricing.prices(),e=>e.status===503);
  await assert.rejects(createHomeServicePricing({fetcher:async()=>{throw new Error('offline');}}).prices(),e=>e.status===503);
  await assert.rejects(createHomeServicePricing({fetcher:async()=>new Response('not JSON')}).prices(),e=>e.status===503);
});

test('Booking-priced Home Service works in any authorized branch, snapshots prices and excludes tailor credit',async()=>{
  let price=7,online=true;
  const app=await createApp({dataDirectory:path.resolve('outputs','home-service-'+randomUUID()),production:false,push:false,
    homeService:{fetcher:async()=>online?new Response(JSON.stringify([{areaEn:'Customer area',price,active:true}])):new Response('{}',{status:503})}});
  await new Promise(resolve=>app.server.listen(0,'127.0.0.1',resolve));
  const base='http://127.0.0.1:'+app.server.address().port,password='Test-'+randomUUID(),cookies={};
  async function call(route,user='admin',body,status=200){const response=await fetch(base+'/api/'+route,{method:body?'POST':'GET',headers:{Cookie:cookies[user]||'',...(body?{'Content-Type':'application/json',Origin:base}:{})},body:body?JSON.stringify(body):undefined});const result=await response.json();assert.equal(response.status,status,JSON.stringify(result));return result;}
  async function login(username){const response=await fetch(base+'/api/auth/login',{method:'POST',headers:{'Content-Type':'application/json'},body:JSON.stringify({username,password})});cookies[username]=response.headers.get('set-cookie').split(';')[0];}
  try{
    await app.auth.createOwner({name:'Admin',username:'admin',password});await login('admin');
    for(const [username,role]of [['reception','reception'],['tailor','tailor']]){await call('members','admin',{username,name:username,role,branches:['zahra'],password});await login(username);}
    assert.equal((await call('home-service-prices?branch=zahra','reception')).areas[0].fee,7000);
    await call('home-service-prices?branch=avenues','reception',undefined,403);
    await call('home-service-prices?branch=zahra','tailor',undefined,403);
    const homeService={areaName:'Customer area',fee:7000};
    const body={id:randomUUID(),branch:'zahra',kind:'sale',lines:[{id:'1001',qty:1,price:2000}],homeService,payments:[{amount:9000,method:'Cash'}]};
    let sale=await call('orders','reception',body);
    assert.equal(sale.total,9000);assert.equal(sale.extra,7000);assert.equal(sale.paid,9000);
    assert.deepEqual(sale.home_service_details,{...homeService,source:'booking'});
    assert.equal(sale.lines.length,1);assert.equal(sale.delivery_fee,0);
    assert.equal(app.storage.sqlite.prepare('SELECT count(*) n FROM customer_deliveries').get().n,0);
    const tasks=(await call('orders/'+sale.id)).tasks;assert.equal(tasks.length,1);assert.equal(tasks[0].quantity,1);
    price=10;
    assert.equal((await call('orders/'+sale.id)).order.home_service_details.fee,7000);
    assert.equal((await call('orders','reception',body)).id,sale.id,'A retried saved invoice keeps its snapshot');
    const changedId=randomUUID();await call('orders','reception',{...body,id:changedId},409);
    assert.equal(app.storage.sqlite.prepare('SELECT count(*) n FROM orders WHERE id=?').get(changedId).n,0);
    await call('orders','admin',{...body,id:randomUUID(),homeService:{...homeService,fee:1}},409);
    await call('orders','admin',{...body,id:randomUUID(),lines:[{id:'1358',qty:1,price:5000}]},400);
    const other=await call('orders','admin',{...body,id:randomUUID(),branch:'avenues',homeService:{...homeService,fee:10000},payments:[]});
    assert.equal(other.total,12000);
    const held=await call('orders','reception',{...body,id:randomUUID(),kind:'held',homeService:{...homeService,fee:10000},payments:[]});
    const converted=await call('orders','reception',{...body,id:randomUUID(),sourceId:held.id,sourceVersion:held.version,homeService:held.home_service_details,payments:[]});
    assert.equal(converted.extra,10000);assert.equal(converted.total,12000);
    online=false;await call('home-service-prices?branch=zahra','reception',undefined,503);
    await call('orders','reception',{...body,id:randomUUID()},503);
    sale=(await call('orders/'+sale.id)).order;
    const result=await call('orders/'+sale.id,'admin',{action:'refund',id:randomUUID(),version:sale.version,full:true,reason:'Test refund',method:'Cash',cashRefund:9000});
    assert.equal(result.adjustment.total,9000);
  }finally{await app.close();}
});
