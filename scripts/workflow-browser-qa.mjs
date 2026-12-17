import {spawn} from 'node:child_process';
import {mkdirSync,writeFileSync} from 'node:fs';
import path from 'node:path';
import {randomUUID} from 'node:crypto';
import assert from 'node:assert/strict';
import {createApp} from '../server/index.mjs';
const output=path.resolve('outputs');mkdirSync(output,{recursive:true});
const browserDeliveries=new Map();
const app=await createApp({dataDirectory:path.join(output,'workflow-browser-'+randomUUID()),production:false,inventory:{url:'http://127.0.0.1:65530',key:'Browser-test-'+randomUUID(),start:false,fetcher:async(url,options)=>{
  if(url.pathname.endsWith('/catalogue'))return Response.json({version:2,branches:[{id:'B008',name:'Inventory Zahra'}],areas:[{name:'QA Area',nameAr:'',zone:'One',chargeFils:2000}]});
  if(options.body){const body=JSON.parse(options.body);const result={requestId:body.requestId,id:'DEL-QA-'+body.requestId,fromBranchId:body.fromBranchId,invoiceNo:body.invoiceNo,status:body.desiredStatus,revision:body.revision,driverName:'',etaLabel:'',etaAt:'',updatedAt:new Date().toISOString(),deliveredAt:'',chargeFils:body.chargeFils};browserDeliveries.set(body.requestId,result);return Response.json(result);}
  return Response.json(browserDeliveries.get(decodeURIComponent(url.pathname.split('/').at(-1))));
}}});
await new Promise(resolve=>app.server.listen(0,'127.0.0.1',resolve));
const base=`http://127.0.0.1:${app.server.address().port}`,password='QA-'+randomUUID(),sessions={};
await app.auth.createOwner({name:'QA Admin',username:'qa.admin',email:'admin@qa.test',password});
async function login(name,username){const r=await fetch(base+'/api/auth/login',{method:'POST',headers:{'Content-Type':'application/json'},body:JSON.stringify({username,password})});assert.equal(r.status,200);sessions[name]=r.headers.get('set-cookie').split(';')[0].split('=')[1];}
await login('admin','qa.admin');
async function post(route,body){const r=await fetch(base+'/api/'+route,{method:'POST',headers:{'Content-Type':'application/json',Cookie:'te_pos_session='+sessions.admin},body:JSON.stringify(body)});assert.equal(r.status,200,await r.clone().text());return r.json();}
await post('inventory-connection',{mappings:[{branch:'zahra',inventoryBranchId:'B008'}]});
await post('members',{name:'QA Reception',email:'reception@qa.test',role:'reception',branches:['zahra'],password});
await post('members',{name:'QA Manager',username:'qa.manager',role:'manager',branches:['zahra'],password});
await post('members',{name:'QA Supervisor',username:'qa.supervisor',role:'supervisor',branches:['zahra','avenues'],password});
const tailor=await post('members',{name:'QA Tailor',email:'tailor@qa.test',role:'tailor',branches:['zahra'],password});
const fixingTailor=await post('members',{name:'QA Fixing Tailor',username:'qa.fixer',role:'tailor',branches:['zahra'],password});
const offShiftStaff=await post('members',{name:'QA Off-shift Reception',username:'qa.offshift',role:'reception',branches:['zahra'],password});
await post('shifts/'+offShiftStaff.id,{enabled:true,weekly:[],exceptions:[],revision:0});
const denied=await fetch(base+'/api/auth/login',{method:'POST',headers:{'Content-Type':'application/json'},body:JSON.stringify({username:'qa.offshift',password})});
assert.equal(denied.status,403);assert.equal((await denied.json()).code,'SHIFT_BLOCKED');
await post('members',{name:'Other Branch Tailor',email:'other@qa.test',role:'tailor',branches:['avenues'],password});
const customer=await post('customers',{name:'QA Customer',phone:'55551234',address:'Kuwait City'});
let mainInvoice=await post('orders',{id:randomUUID(),branch:'zahra',kind:'sale',customerId:customer.id,tailorId:tailor.id,lines:[{id:'1001',qty:1,price:2000,note:'Hem to 90 cm'}],payments:[],dueDate:'2026-11-03',notes:'QA garment instructions'});
const deliveryInvoiceResult=await post('orders/'+mainInvoice.id,{action:'charge',id:randomUUID(),version:mainInvoice.version,chargeKind:'delivery',name:'Delivery fee',amount:2000});mainInvoice=deliveryInvoiceResult;
async function get(route){const response=await fetch(base+'/api/'+route,{headers:{Cookie:'te_pos_session='+sessions.admin}});assert.equal(response.status,200);return response.json();}
await login('manager','qa.manager');await login('supervisor','qa.supervisor');await login('reception','reception@qa.test');await login('tailor','tailor@qa.test');
const child=spawn(process.env.CHROME_BIN||'C:/Program Files/Google/Chrome/Application/chrome.exe',['--headless=new','--force-renderer-accessibility','--disable-gpu','--no-first-run','--no-default-browser-check','--remote-debugging-port=9334',`--user-data-dir=${path.join(output,'workflow-chrome-profile')}`,'about:blank'],{stdio:'ignore',windowsHide:true});
const sleep=ms=>new Promise(resolve=>setTimeout(resolve,ms));let ws;
try{
  let pages;for(let n=0;n<50;n++){try{pages=await(await fetch('http://127.0.0.1:9334/json/list')).json();if(pages.length)break;}catch{}await sleep(200);}
  assert.ok(pages?.length,'Chrome did not start.');ws=new WebSocket(pages.find(p=>p.type==='page').webSocketDebuggerUrl);
  await new Promise((resolve,reject)=>{ws.onopen=resolve;ws.onerror=reject;});
  let sequence=0;const pending=new Map(),errors=[];
  ws.onmessage=e=>{const m=JSON.parse(e.data);if(m.id){const p=pending.get(m.id);if(p){pending.delete(m.id);m.error?p.reject(m.error):p.resolve(m.result);}}else if(m.method==='Runtime.exceptionThrown')errors.push(m.params.exceptionDetails.exception?.description??m.params.exceptionDetails.text);};
  const send=(method,params={})=>new Promise((resolve,reject)=>{const id=++sequence;pending.set(id,{resolve,reject});ws.send(JSON.stringify({id,method,params}));});
  const evaluate=async expression=>(await send('Runtime.evaluate',{expression,returnByValue:true,awaitPromise:true,userGesture:true})).result?.value;
  const screenshot=async name=>{const image=await send('Page.captureScreenshot',{format:'png',captureBeyondViewport:false});writeFileSync(path.join(output,name+'.png'),Buffer.from(image.data,'base64'));};
  async function wait(expression){for(let n=0;n<100;n++){if(await evaluate(expression))return;if(n%5===0&&!expression.includes('flt-semantics-placeholder'))await evaluate("document.querySelector('flt-semantics-placeholder')?.click()");await sleep(150);}await screenshot('workflow-failure');writeFileSync(path.join(output,'workflow-browser-dom.txt'),await evaluate('document.body.outerHTML'));throw new Error('Browser timeout: '+expression);}
  async function click(label){await wait(`(()=>{const e=[...document.querySelectorAll('[role=button]')].find(e=>(e.getAttribute('aria-label')||e.textContent||'').trim().split(String.fromCharCode(10))[0].trim()===${JSON.stringify(label)});if(!e)return false;e.click();return true;})()`);await sleep(300);}
  async function fill(label,text){
    const expression=`(()=>{const e=[...document.querySelectorAll('input,textarea,[role=textbox]')].find(e=>(e.getAttribute('aria-label')||'').includes(${JSON.stringify(label)}));if(!e)return null;const r=e.getBoundingClientRect();return {x:r.x+r.width/2,y:r.y+r.height/2};})()`;
    await wait(`!!(${expression})`);const point=await evaluate(expression);
    await send('Input.dispatchMouseEvent',{type:'mousePressed',...point,button:'left',clickCount:1});
    await send('Input.dispatchMouseEvent',{type:'mouseReleased',...point,button:'left',clickCount:1});
    await send('Input.insertText',{text});await sleep(500);
  }
  async function exportInvoice(label,name,width,expectedText=['Hem to 90 cm']){
    const before=new Set((await(await fetch('http://127.0.0.1:9334/json/list')).json()).map(p=>p.id));
    await click(label);let target;
    for(let n=0;n<50;n++){target=(await(await fetch('http://127.0.0.1:9334/json/list')).json()).find(p=>!before.has(p.id)&&p.type==='page');if(target)break;await sleep(150);}
    assert.ok(target,'Invoice preview did not open');const socket=new WebSocket(target.webSocketDebuggerUrl);
    await new Promise((resolve,reject)=>{socket.onopen=resolve;socket.onerror=reject;});
    let id=0;const pending=new Map();socket.onmessage=e=>{const m=JSON.parse(e.data);if(m.id){const p=pending.get(m.id);pending.delete(m.id);m.error?p.reject(m.error):p.resolve(m.result);}};
    const call=(method,params={})=>new Promise((resolve,reject)=>{const token=++id;pending.set(token,{resolve,reject});socket.send(JSON.stringify({id:token,method,params}));});
    try{
      await call('Page.enable');await call('Runtime.enable');await call('Emulation.setDeviceMetricsOverride',{width,height:1000,deviceScaleFactor:1,mobile:false});
      for(let n=0;n<50;n++){const r=await call('Runtime.evaluate',{expression:"typeof sizePaper==='function'||typeof prepare==='function'",returnByValue:true});if(r.result.value)break;await sleep(100);}
      await call('Runtime.evaluate',{expression:"(typeof sizePaper==='function'?sizePaper:prepare)()",awaitPromise:true});
      const details=(await call('Runtime.evaluate',{expression:"JSON.stringify({text:document.body.innerText,overflow:document.documentElement.scrollWidth>innerWidth,paper:document.querySelector('#paper').textContent})",returnByValue:true})).result.value;
      const info=JSON.parse(details);for(const text of expectedText)assert.ok(info.text.includes(text),'Invoice must contain: '+text);assert.equal(info.overflow,false);assert.ok(info.paper.includes(name.includes('whatsapp')?'108mm':'80mm'));
      if(name==='invoice-tailor-work'){assert.ok(!info.text.includes('55551234'));assert.ok(!info.text.includes('2.000'));}
      const pdf=await call('Page.printToPDF',{preferCSSPageSize:true,printBackground:true,displayHeaderFooter:false,marginTop:0,marginBottom:0,marginLeft:0,marginRight:0});
      writeFileSync(path.join(output,name+'.pdf'),Buffer.from(pdf.data,'base64'));
      const picture=await call('Page.captureScreenshot',{format:'png',captureBeyondViewport:true});writeFileSync(path.join(output,name+'.png'),Buffer.from(picture.data,'base64'));
      await call('Page.close');
    }finally{socket.close();}
  }
  const has=text=>`(document.body.innerText.includes(${JSON.stringify(text)})||[...document.querySelectorAll('input,textarea')].some(e=>(e.value||'').includes(${JSON.stringify(text)}))||[...document.querySelectorAll('[aria-label]')].some(e=>(e.getAttribute('aria-label')||'').includes(${JSON.stringify(text)})))`;
  async function account(role){await send('Network.setCookie',{name:'te_pos_session',value:sessions[role],url:base,httpOnly:true,sameSite:'Strict'});await send('Page.navigate',{url:base+'/pos/'});await wait("!!document.querySelector('flt-semantics-placeholder')");await evaluate("document.querySelector('flt-semantics-placeholder').click()");if(role!=='tailor')await click('Zahra Complex');await wait(has(role==='admin'?'Admin Dashboard':role==='reception'?'Reception Dashboard':role==='manager'?'Branch Manager Dashboard':role==='supervisor'?'Supervisor Dashboard':'Tailor Dashboard'));await sleep(400);}
  await send('Page.enable');await send('Runtime.enable');await send('Network.enable');await send('Emulation.setDeviceMetricsOverride',{width:1440,height:900,deviceScaleFactor:1,mobile:false});
  if(!process.env.CHECKOUT_ONLY){
  await account('admin');await screenshot('admin-dashboard');
  await wait('!!navigator.serviceWorker.controller');
  const appManifest=await send('Page.getAppManifest');assert.equal(JSON.parse(appManifest.data).display,'standalone');
  const installability=await send('Page.getInstallabilityErrors');assert.deepEqual(installability.installabilityErrors,[],'Chrome PWA install requirements');
  const cached=await evaluate("(async()=>{const names=await caches.keys();const urls=[];for(const name of names.filter(n=>n.startsWith('te-pos-offline-'))){const cache=await caches.open(name);urls.push(...(await cache.keys()).map(r=>new URL(r.url).pathname));}return urls;})()");
  assert.ok(cached.includes('/pos/offline.html'));assert.ok(cached.every(url=>!url.startsWith('/api/')));
  await click('Manage users');await click('Add branch');await wait(has('Invoice code'));await screenshot('admin-add-branch');await click('Cancel');
  // Widget tests exercise both fields and form submission; seed this browser fixture through the API.
  await post('branches',{name:'QA New Branch',code:'NB'});await account('admin');await click('Manage users');await wait(has('QA New Branch'));
  const adminBranches=await evaluate("fetch('/api/boot').then(r=>r.json()).then(b=>b.branches)");assert.ok(adminBranches.some(b=>b.name==='QA New Branch'));assert.ok(adminBranches.some(b=>b.id==='aventura'));await screenshot('admin-branches');
  await click('Inventory delivery connection');await wait(has('Save branch mappings'));await screenshot('inventory-connection');
  await send('Emulation.setDeviceMetricsOverride',{width:390,height:844,deviceScaleFactor:1,mobile:true});await sleep(300);await screenshot('inventory-connection-phone');await click('Close');
  await send('Emulation.setDeviceMetricsOverride',{width:1440,height:900,deviceScaleFactor:1,mobile:false});
  await click('Analysis');await click('Alert history');await click('Off-shift alerts');await wait(has('Scheduled day off')+'||'+has('Outside scheduled shift'));await screenshot('admin-shift-alerts');
  await send('Emulation.setDeviceMetricsOverride',{width:390,height:844,deviceScaleFactor:1,mobile:true});await sleep(400);await screenshot('admin-shift-alerts-phone');await click('Close');
  await send('Emulation.setDeviceMetricsOverride',{width:1440,height:900,deviceScaleFactor:1,mobile:false});
  await click('Administration');await click('Working hours for QA Off-shift Reception');await wait(has('Save working hours'));await screenshot('admin-working-hours');
  await send('Emulation.setDeviceMetricsOverride',{width:390,height:844,deviceScaleFactor:1,mobile:true});await sleep(400);await screenshot('admin-working-hours-phone');
  await click('Add weekly period');await wait(has('Use shift period'));await screenshot('admin-shift-period-phone');await click('Use shift period');
  await click('Add dated exception');await wait(has('Use dated exception'));await screenshot('admin-shift-exception-phone');await click('Use dated exception');
  await click('Save working hours');await wait(has('Working hours saved.'));
  const savedSchedule=await get('shifts/'+offShiftStaff.id);assert.equal(savedSchedule.policy.weekly.length,1);assert.equal(savedSchedule.policy.exceptions.length,1);
  await send('Emulation.setDeviceMetricsOverride',{width:1440,height:900,deviceScaleFactor:1,mobile:false});

  await account('manager');assert.equal(await evaluate(has('Administration')),false);await screenshot('manager-dashboard');
  await account('supervisor');assert.equal(await evaluate(has('Administration')),false);assert.equal(await evaluate(has('Manage users')),false);await wait(has('Assigned branches'));await screenshot('supervisor-dashboard');
  const supervised=await evaluate("fetch('/api/boot').then(r=>r.json()).then(b=>b.branches.map(b=>b.id))");assert.deepEqual(supervised.sort(),['avenues','zahra']);
  assert.equal(await evaluate("fetch('/api/notifications').then(r=>r.json()).then(d=>d.items.some(n=>n.type==='off_shift'))"),false);
  await send('Emulation.setDeviceMetricsOverride',{width:390,height:844,deviceScaleFactor:1,mobile:true});await sleep(500);await screenshot('supervisor-dashboard-phone');
  await send('Emulation.setDeviceMetricsOverride',{width:1440,height:900,deviceScaleFactor:1,mobile:false});
  await account('reception');await screenshot('reception-dashboard');await click('POS');await wait(has('Hem- Skirt'));await screenshot('reception-pos');await click('Walk-in customer');await fill('Find customer','55551234');await click('QA Customer');await wait(has('Last bill date'));await screenshot('customer-details');await click('Select customer');await click('Hem- Skirt');assert.equal(await evaluate(has('Service notes / measurements')),false);await evaluate("[...document.querySelectorAll('[role=button]')].filter(e=>(e.getAttribute('aria-label')||e.textContent||'').trim().split(String.fromCharCode(10))[0].trim()==='Hem- Skirt').at(-1).click()");await wait(has('Service notes / measurements'));await screenshot('service-notes');await click('Cancel');await click('Dashboard');await click('Tracking');await wait(has('Tailor Tracking & Assignment'));await screenshot('reception-tracking');
  await click('Invoice / WhatsApp');await wait(has('WhatsApp invoice'));await screenshot('invoice-assignment');
  await click('Assign tailor');await wait(has('Assign later / Unassigned'));assert.equal(await evaluate(has('Other Branch Tailor')),false);
  await click('Assign later / Unassigned');await wait(has('Tailor: Unassigned'));
  await click('Assign tailor');await click('QA Tailor');await wait(has('Tailor: QA Tailor'));
  await exportInvoice('Print receipt / Save PDF','invoice-print',500);
  await exportInvoice('WhatsApp PDF / mobile layout','invoice-whatsapp',390);
  await exportInvoice('Print tailor work slips','invoice-tailor-work',500);
  await click('WhatsApp invoice');await wait(has('Save WhatsApp PDF'));await screenshot('whatsapp-invoice-dialog');
  await account('reception');await click('Tracking');await click('Invoice / WhatsApp');await click('Customer home delivery');await click('Enter delivery address and phone');await wait(has('Save delivery draft'));await screenshot('customer-delivery-editor');
  await send('Emulation.setDeviceMetricsOverride',{width:390,height:844,deviceScaleFactor:1,mobile:true});await sleep(300);await screenshot('customer-delivery-editor-phone');await click('Save delivery draft');await wait(has('Awaiting reception approval'));await app.deliveries.flush();await click('Refresh delivery');await screenshot('customer-delivery-status-phone');await click('Close');
  assert.equal(browserDeliveries.size,0,'Draft must stay local before Reception sends it');
  await send('Emulation.setDeviceMetricsOverride',{width:1440,height:900,deviceScaleFactor:1,mobile:false});
  await account('tailor');await screenshot('tailor-dashboard');
  await click('Notifications');await wait(has('New tailor assignment'));await screenshot('notification-inbox');await click('Mark all as read');await click('Close');

  const body=await evaluate('document.body.innerText');assert.ok(!body.includes('Total Sales')&&!body.includes('Administration'));
  await click('My Tracking');await wait(has('My Tailor Tracking'));await click('Update progress');await wait(has('Work status'));await click('Save');await wait(has('Tracking updated.'));
  await send('Emulation.setDeviceMetricsOverride',{width:390,height:844,deviceScaleFactor:1,mobile:true});await sleep(500);await screenshot('tailor-tracking-phone');
  const inProgress=(await get('tracking/'+mainInvoice.id)).job;
  await post('tracking/'+mainInvoice.id,{action:'progress',status:'Awaiting Review',version:inProgress.version});
  await send('Emulation.setDeviceMetricsOverride',{width:1440,height:900,deviceScaleFactor:1,mobile:false});
  await account('reception');await click('Tracking');await click('Job details');await wait(has('Check finished work'));await screenshot('reception-service-check');
  await click('Check finished work');await click('Save');await wait(has('Work checked and approved.'));
  const approved=(await get('tracking/'+mainInvoice.id)).job;assert.equal(approved.job_status,'Completed');
  await account('reception');await click('Tracking');await click('Invoice / WhatsApp');await click('Customer home delivery');await click('Send delivery request');await app.deliveries.flush();await click('Refresh delivery');await wait(has('Ready in inventory'));await send('Emulation.setDeviceMetricsOverride',{width:390,height:844,deviceScaleFactor:1,mobile:true});await sleep(300);await screenshot('approved-delivery-ready-phone');await click('Close');assert.equal(browserDeliveries.size,1);assert.equal([...browserDeliveries.values()][0].fromBranchId,'B008');await send('Emulation.setDeviceMetricsOverride',{width:1440,height:900,deviceScaleFactor:1,mobile:false});
  await post('tracking/'+mainInvoice.id,{action:'backjob',parentTaskId:approved.tasks[0].id,tailorId:fixingTailor.id,quantity:1,fault:'no_fault',note:'Customer requested a further fit',version:approved.version});
  let financial=await post('orders',{id:randomUUID(),branch:'zahra',kind:'sale',customerId:customer.id,lines:[{id:'1001',qty:2,price:2000}],payments:[{amount:4000,method:'Cash'}]});
  financial=await post('orders/'+financial.id,{action:'refund',id:randomUUID(),version:financial.version,lines:[{index:0,qty:1}],reason:'Customer returned one garment',method:'Cash'});
  await post('orders/'+financial.id,{action:'cancel',id:randomUUID(),version:financial.version,reasonCode:'Customer request',reason:'Customer cancelled the remaining service',method:'Cash'});
  await account('supervisor');await click('Refunds');await wait(has('Customer returned one garment'));await screenshot('refund-credit-notes');
  await account('supervisor');await send('Emulation.setDeviceMetricsOverride',{width:390,height:844,deviceScaleFactor:1,mobile:true});await sleep(500);await screenshot('supervisor-exceptions-phone');
  await click('Notifications');await wait(has('Backjob created'));await wait(has('Refund recorded'));await wait(has('Invoice cancelled'));await screenshot('important-notifications-phone');
  }
  // Exercise the compiled first-invoice flow against the real isolated POS API.
  const beforeCheckout=browserDeliveries.size;
  await send('Emulation.setDeviceMetricsOverride',{width:1440,height:900,deviceScaleFactor:1,mobile:false});
  await account('reception');await click('POS');
  const service=(await get('boot')).catalogue.find(p=>p.id==='1001');await click(service.name);await click('Pay & Print');await click('Add home delivery');await wait(has('Add delivery to invoice'));
  // Canvas coordinates are taken from the captured 1440x900 desktop form.
  // Nested Flutter semantic input rectangles do not match the painted fields.
  for(const [y,text]of [[316,'First Invoice Customer'],[372,'55559876'],[440,'Block 10, Street 4, House 2']]){
    await send('Input.dispatchMouseEvent',{type:'mousePressed',x:540,y,button:'left',clickCount:1});await send('Input.dispatchMouseEvent',{type:'mouseReleased',x:540,y,button:'left',clickCount:1});await send('Input.insertText',{text});await sleep(300);
  }
  await screenshot('first-invoice-delivery-editor');
  await send('Emulation.setDeviceMetricsOverride',{width:390,height:844,deviceScaleFactor:1,mobile:true});await sleep(300);await screenshot('first-invoice-delivery-editor-phone');
  await click('Add delivery to invoice');await wait(has('Edit home delivery'));await screenshot('first-invoice-delivery-payment-phone');
  // Flutter's inactive semantic input has an empty native value. The payment
  // screenshot and EditableText widget regression verify the displayed 4.000.
  await click('Record & print');await wait(has('Home delivery included: 2.000 KWD'));
  const first=app.storage.sqlite.prepare('SELECT * FROM orders WHERE delivery_fee>0 ORDER BY created_at DESC LIMIT 1').get();assert.ok(first);assert.equal(first.total,4000);assert.equal(first.paid,4000);assert.equal(first.phone,'55559876');assert.equal(first.address,'Block 10, Street 4, House 2');
  const draft=app.storage.sqlite.prepare('SELECT * FROM customer_deliveries WHERE order_id=?').get(first.id);assert.equal(draft.delivery_invoice_id,first.id);assert.equal(draft.desired_status,'draft');assert.equal(draft.remote_id,'');assert.equal(browserDeliveries.size,beforeCheckout,'The new first invoice must not enter inventory before approval');
  const expectedInvoice=['Home delivery','Block 10, Street 4, House 2','55559876','4.000'];
  await screenshot('first-invoice-delivery-receipt-phone');await exportInvoice('Print receipt / Save PDF','first-invoice-delivery-print',500,expectedInvoice);await exportInvoice('WhatsApp PDF / mobile layout','first-invoice-delivery-whatsapp',390,expectedInvoice);
  await click('Customer home delivery');await wait(has('Awaiting reception approval'));await wait(has('Block 10, Street 4, House 2'));await screenshot('first-invoice-delivery-approval-phone');
  assert.deepEqual(errors,[],'Browser runtime exceptions');console.log(process.env.CHECKOUT_ONLY?'Chrome checkout QA passed: desktop/phone delivery entry, first-invoice services and fee, saved contact details, local-only approval draft and receipt/WhatsApp PDFs. No messages or live inventory requests were sent.':'Chrome workflow QA passed: desktop/phone checkout delivery, one invoice with services and fee, contact details, local-only approval draft, dashboards, assignments, reception review, backjobs, refunds, receipt/WhatsApp/work-slip PDFs, PWA and notification privacy. No WhatsApp messages or live inventory requests were sent.');
  await send('Browser.close').catch(()=>{});
}finally{ws?.close();if(child.exitCode===null)child.kill();await app.close();}
