import {test} from 'node:test';
import assert from 'node:assert/strict';
import {randomUUID} from 'node:crypto';
import {strFromU8,unzipSync} from 'fflate';
import path from 'node:path';
import {createApp} from './index.mjs';

async function fixture(extraStaff=[]){

  const app=await createApp({dataDirectory:path.resolve('outputs','services-'+randomUUID()),production:false,push:false});
  await new Promise(resolve=>app.server.listen(0,'127.0.0.1',resolve));
  const base=`http://127.0.0.1:${app.server.address().port}`,password='Test-only-'+randomUUID(),cookies={},members={};
  async function call(route,user='admin',body,status=200){
    const response=await fetch(base+'/api/'+route,{method:body?'POST':'GET',headers:{Cookie:cookies[user]??'',...(body?{'Content-Type':'application/json',Origin:base}:{})},body:body?JSON.stringify(body):undefined});
    const data=await response.json();assert.equal(response.status,status,`${user} ${route}: ${JSON.stringify(data)}`);return data;
  }
  async function login(username){const response=await fetch(base+'/api/auth/login',{method:'POST',headers:{'Content-Type':'application/json'},body:JSON.stringify({username,password})});assert.equal(response.status,200);cookies[username]=response.headers.get('set-cookie').split(';')[0];}
  await app.auth.createOwner({name:'Admin',username:'admin',password});await login('admin');
  for(const [name,role,branch]of [['reception','reception','zahra'],['tailora','tailor','zahra'],['tailorb','tailor','zahra'],['manager','manager','zahra'],['supervisor','supervisor','zahra'],['other','reception','avenues'],...extraStaff]){
    members[name]=(await call('members','admin',{name,username:name,role,branches:[branch],password})).id;await login(name);
  }
  const invoice=(extra={})=>({id:randomUUID(),branch:'zahra',kind:'sale',lines:[{id:'1001',qty:2,price:2000,note:'Two skirts'},{id:'1001',qty:1,price:2000,note:'Third skirt'}],payments:[],...extra});
  async function detail(id,user='admin'){return call('tracking/'+id,user);}
  async function action(id,user,body,status=200){const current=await detail(id,user);return call('tracking/'+id,user,{version:current.job.version,...body},status);}
  async function finish(id,user,taskId){await action(id,user,{action:'progress',taskIds:[taskId],status:'In Progress'});await action(id,user,{action:'progress',taskIds:[taskId],status:'Awaiting Review'});return action(id,'reception',{action:'review',taskIds:[taskId],approved:true});}
  return {app,base,cookies,members,call,invoice,detail,action,finish};
}

test('Branch invoices assign active tailors who can start and submit their own services',async()=>{
  const {app,call,members,invoice,detail,action}=await fixture();
  try{
    assert.deepEqual((await call('tailors?branch=zahra','reception')).map(tailor=>tailor.id),[members.tailora,members.tailorb]);
    await call('tailors?branch=avenues','reception',undefined,403);
    await call('tailors?branch=zahra','tailora',undefined,403);
    await call('members','admin',{id:members.tailorb,name:'tailorb',username:'tailorb',role:'tailor',branches:['zahra'],active:0});
    assert.deepEqual((await call('tailors?branch=zahra','reception')).map(tailor=>tailor.id),[members.tailora]);

    const sale=await call('orders','reception',invoice());
    const ids=(await detail(sale.id)).job.tasks.map(task=>task.id);
    await call('orders/'+sale.id,'reception',{action:'assign',tailorId:members.tailora,taskIds:ids,version:sale.version});
    const tracking=await call('tracking?branch=zahra','tailora');
    assert.equal(tracking.jobs[0].bill,sale.bill);
    await action(sale.id,'tailora',{action:'progress',status:'In Progress',taskIds:[ids[0]]});
    await action(sale.id,'tailora',{action:'progress',status:'Awaiting Review',taskIds:ids});
    assert.ok((await detail(sale.id)).job.tasks.every(task=>task.status==='Awaiting Review'));
    assert.equal((await call('orders/'+sale.id)).order.status,'Ongoing');
    assert.ok((await call('notifications','reception')).items.some(alert=>alert.type==='review'&&alert.order_id===sale.id));
    await action(sale.id,'tailora',{action:'ready',taskIds:ids},403);
    await action(sale.id,'reception',{action:'ready',taskIds:ids});
    assert.equal((await call('orders/'+sale.id)).order.status,'Prepared');
  }finally{await app.close();}
});

test('Ready, accounting, payment reconciliation, customer tracking and monthly Excel',async()=>{
  const {app,base,cookies,members,call,invoice}=await fixture([['accountant','accounting','zahra']]);
  try {
    await call('discount-codes','reception',{id:'sponsor20',name:'Club',percent:20},403);
    await call('discount-codes','admin',{id:'Sponsor20',name:'Club',sponsor:'Sponsor',percent:20});
    assert.ok((await call('coupons','reception')).some(code=>code.id==='sponsor20'));
    const customer=await call('customers','reception',{name:'Portal Test',phone:'55551234',address:'Primary address'});
    const separateCustomer=await call('customers','other',{name:'Separate Customer'});
    const addresses='customers/'+customer.id+'/addresses';
    const home=await call(addresses,'reception',{action:'save',label:'Home',address:'Street 1',branch:'zahra'});
    await call(addresses,'reception',{action:'save',label:'Office',address:'Street 2',branch:'zahra'});
    await call(addresses,'reception',{action:'save',id:home.id,label:'Home',address:'Street 3',branch:'zahra'});
    await call('customers/'+separateCustomer.id+'/addresses','reception',{action:'remove',id:home.id,branch:'zahra'});
    const sale=await call('orders','reception',invoice({customerId:customer.id,coupon:'SPONSOR20',tailorId:members.tailora,
      payments:[{amount:3000,method:'Upay'},{amount:1800,method:'K-NET'}]}));
    await call('orders','other',invoice({branch:'avenues',customerId:separateCustomer.id}));
    await call('orders/'+sale.id+'/ready','other',{version:sale.version},403);
    await call('orders/'+sale.id+'/ready','tailorb',{version:sale.version},403);
    await call('orders/'+sale.id+'/ready','accountant',{version:sale.version},409);
    await call('orders/'+sale.id+'/ready','reception',{version:sale.version});
    const ready=await call('orders/'+sale.id,'accountant');
    assert.equal(ready.order.status,'Prepared');
    assert.equal(ready.order.total,4800);
    assert.equal(ready.payments.length,2);
    await call('orders/'+sale.id,'accountant',{action:'payment',amount:1,version:ready.order.version},403);
    await call('data?branch=avenues','accountant',undefined,403);
    await call('expenses','accountant',{branch:'zahra',amount:100},403);
    await call('expenses','reception',{id:randomUUID(),branch:'zahra',category:'Supplies',description:'Supplies',amount:200,method:'Upay'});
    const daily=await call('today-sales?branch=zahra','accountant');
    assert.equal(daily.totals.sales,4800);
    assert.equal(daily.methods.find(row=>row.method==='Upay').expected,2800);
    assert.equal(daily.methods.find(row=>row.method==='K-NET').expected,1800);
    const history=await call('customers/'+customer.id+'?branch=zahra','reception');
    assert.deepEqual(history.customer.addresses.map(a=>a.address),['Street 3','Street 2']);
    assert.equal(history.summary.points,960);
    await call('customers/'+customer.id+'/portal','reception',{action:'issue',branch:'zahra'},403);
    const link=await call('customers/'+customer.id+'/portal','admin',{action:'issue',branch:'zahra'});
    const portal=await call('customer-portal','anonymous',{token:link.token});
    assert.equal(portal.points,960);
    assert.deepEqual(portal.orders.map(row=>row.bill),[sale.bill]);
    assert.ok(!JSON.stringify(portal).includes(customer.phone));
    await call('customers/'+customer.id+'/portal','admin',{action:'revoke',branch:'zahra'});
    await call('customer-portal','anonymous',{token:link.token},404);
    await call('preferences','accountant',{theme:'dark'});
    assert.equal((await call('boot','accountant')).theme,'dark');
    assert.equal((await call('boot','reception')).theme,'system');

    await call('analysis','accountant',undefined,403);
    const analysis=await call('analysis');
    assert.ok(analysis.services.some(service=>service.code==='1001'&&service.quantity===6));
    const response=await fetch(base+'/api/analysis/export',{headers:{Cookie:cookies.admin}});
    assert.equal(response.status,200);
    assert.match(response.headers.get('content-type'),/spreadsheetml/);
    const archive=unzipSync(new Uint8Array(await response.arrayBuffer()));
    const report=strFromU8(archive['xl/workbook.xml']);
    for(const sheet of ['Invoices','Payments','Expenses','Staff work','User changes','Deliveries','Top services','Alert history']){
      assert.ok(report.includes('name="'+sheet+'"'));
    }
    assert.ok(strFromU8(archive['xl/worksheets/sheet2.xml']).includes('Upay'));
    assert.ok(strFromU8(archive['xl/worksheets/sheet5.xml']).includes('discount.updated'));
    await call('orders/'+sale.id,'admin',{
      action:'refund',id:randomUUID(),version:ready.order.version,lines:[{index:0,qty:1}],
      reason:'Customer returned one service',method:'Upay',
    });
    assert.equal((await call('customers/'+customer.id+'?branch=zahra','reception')).summary.points,640);
  }finally{await app.close();}
});

test('split services, reception quality checks and fault/no-fault backjob credits',async()=>{
  const f=await fixture(),{app,call,members,invoice,detail,action,finish}=f;
  try{
    const sale=await call('orders','admin',invoice({tailorId:members.tailora}));
    const original=(await detail(sale.id)).job.tasks;assert.equal(original.length,2);
    await call('orders/'+sale.id,'reception',{action:'assign',version:sale.version,taskIds:[original[1].id],tailorId:members.tailorb});
    const a=await detail(sale.id,'tailora'),b=await detail(sale.id,'tailorb');
    assert.equal(a.job.tasks.length,1);assert.equal(a.job.lines.length,1);assert.equal(b.job.lines.length,1);
    assert.ok(!('price' in a.job.tasks[0])&&!('price' in a.job.lines[0])&&!('phone' in a.job));
    await action(sale.id,'tailora',{action:'progress',taskIds:[original[1].id],status:'In Progress'},403);
    await action(sale.id,'tailora',{action:'progress',taskIds:[original[0].id],status:'Completed'},403);
    await action(sale.id,'tailora',{action:'progress',taskIds:[original[0].id],status:'In Progress'});
    const submitted=await action(sale.id,'tailora',{action:'progress',taskIds:[original[0].id],status:'Awaiting Review'});
    assert.equal(submitted.job_status,'Awaiting Review');
    await action(sale.id,'supervisor',{action:'review',taskIds:[original[0].id],approved:true},403);
    const current=await detail(sale.id);await call('orders/'+sale.id,'reception',{action:'status',status:'Prepared',version:current.job.version},400);
    assert.ok((await call('notifications','reception')).items.some(n=>n.type==='review'));
    await action(sale.id,'reception',{action:'review',taskIds:[original[0].id],approved:false,note:'Please correct the hem'});
    await action(sale.id,'tailora',{action:'progress',taskIds:[original[0].id],status:'Awaiting Review'});
    const approve=await detail(sale.id);
    const results=await Promise.all([0,1].map(()=>fetch(f.base+'/api/tracking/'+sale.id,{method:'POST',headers:{Cookie:f.cookies.reception,'Content-Type':'application/json',Origin:f.base},body:JSON.stringify({action:'review',taskIds:[original[0].id],approved:true,version:approve.job.version})})));
    assert.deepEqual(results.map(r=>r.status).sort(),[200,409]);
    await finish(sale.id,'tailorb',original[1].id);assert.equal((await detail(sale.id)).job.job_status,'Completed');
    const ready=await detail(sale.id);await call('orders/'+sale.id,'admin',{action:'status',status:'Prepared',version:ready.job.version});
    let credits=app.storage.sqlite.prepare('SELECT tailor_id,SUM(amount) amount FROM work_credits GROUP BY tailor_id').all();
    assert.equal(credits.find(c=>c.tailor_id===members.tailora).amount,4000);
    let back=await action(sale.id,'reception',{action:'backjob',parentTaskId:original[0].id,quantity:1,tailorId:members.tailorb,fault:'tailor',note:'Previous hem was uneven'});
    const back1=back.tasks.find(t=>t.kind==='backjob');assert.equal(back.job_status,'Pending');
    assert.equal((await call('orders/'+sale.id)).order.status,'Ongoing');
    await finish(sale.id,'tailorb',back1.id);
    credits=app.storage.sqlite.prepare('SELECT tailor_id,SUM(amount) amount FROM work_credits GROUP BY tailor_id').all();
    assert.equal(credits.find(c=>c.tailor_id===members.tailora).amount,2000);assert.equal(credits.find(c=>c.tailor_id===members.tailorb).amount,4000);
    back=await action(sale.id,'reception',{action:'backjob',parentTaskId:back1.id,quantity:1,tailorId:members.tailora,fault:'no_fault',note:'Customer requested another fit while the previous tailor was away'});
    const back2=back.tasks.find(t=>t.parent_task_id===back1.id);await finish(sale.id,'tailora',back2.id);
    const dashboard=await call('dashboard?branch=all');assert.equal(dashboard.totals.total,6000);
    assert.equal(dashboard.tailorPerformance.find(c=>c.id===members.tailora).amount,4000);assert.equal(dashboard.tailorPerformance.find(c=>c.id===members.tailorb).amount,4000);
    assert.ok((await call('notifications','manager')).items.some(n=>n.type==='backjob'));
    await call('tracking/'+sale.id,'other',undefined,403);
    const customer=await call('orders/'+sale.id+'/customer-status','reception');assert.ok(!JSON.stringify(customer).includes('uneven'));assert.ok(!JSON.stringify(customer).includes(members.tailora));
    assert.ok(app.storage.sqlite.prepare('SELECT COUNT(*) n FROM integration_events').get().n>0);
  }finally{await app.close();}
});

test('Admin grants, item quantities, immutable linked documents, refund races and paid cancellations',async()=>{
  const {app,call,members,invoice}=await fixture();
  try{
    const sale=await call('orders','admin',invoice({discount:333,payments:[{amount:5667,method:'Cash'}]}));
    const refund={action:'refund',id:randomUUID(),version:sale.version,lines:[{index:0,qty:1}],reason:'Customer returned one skirt',method:'Cash'};
    await call('orders/'+sale.id,'reception',refund,403);
    await call('members','admin',{id:members.reception,name:'Reception',username:'reception',role:'reception',branches:['zahra'],permissions:{refund:true,cancel:true}});
    const first=await call('orders/'+sale.id,'reception',refund);assert.equal(first.total,5667);assert.equal(first.refunded_total,1889);assert.equal(first.paid,3778);assert.equal(first.due,0);
    assert.equal(first.adjustment.document_type,'refund');assert.equal(first.adjustment.parent_order_id,sale.id);
    assert.equal((await call('orders/'+sale.id,'reception',refund)).adjustment.id,first.adjustment.id);
    await call('orders/'+sale.id,'reception',{...refund,id:randomUUID(),version:first.version,lines:[{index:0,qty:2}]},400);
    const charge=await call('orders/'+sale.id,'reception',{action:'charge',id:randomUUID(),version:first.version,name:'Delivery fee',amount:1500,paid:0});
    assert.equal(charge.total,5667);assert.equal(charge.adjustment.total,1500);assert.equal(charge.adjustment.document_type,'charge');
    const detail=await call('orders/'+sale.id);assert.equal(detail.related.length,2);assert.equal(detail.refundOptions[0].remaining_qty,1);
    assert.equal((await call('exceptions?branch=all&type=refund','supervisor')).items.length,1);
    await call('exceptions?branch=zahra&type=refund','other',undefined,403);
    await call('exceptions?branch=zahra&type=refund','tailora',undefined,403);
    assert.equal((await call('orders/'+first.adjustment.id)).order.due,0);
    await call('orders/'+sale.id,'reception',{action:'cancel',id:randomUUID(),version:charge.version,reason:'Customer request',method:'Cash'},400);
    const cancelled=await call('orders/'+sale.id,'reception',{action:'cancel',id:randomUUID(),version:charge.version,reasonCode:'Customer request',reason:'Customer cancelled remaining services',method:'Cash'});
    assert.equal(cancelled.status,'Voided');assert.equal(cancelled.total,5667);assert.equal(cancelled.refunded_total,5667);assert.equal(cancelled.paid,0);
    assert.equal(cancelled.adjustment.document_type,'cancellation');assert.equal(cancelled.adjustment.total,3778);
    assert.equal(app.storage.sqlite.prepare('SELECT SUM(amount) n FROM payments WHERE order_id=?').get(sale.id).n,0);
    assert.ok((await call('notifications','supervisor')).items.some(n=>n.type==='cancellation'));
    assert.ok((await call('notifications','manager')).items.some(n=>n.type==='refund'));
    assert.equal((await call('orders/'+charge.adjustment.id)).order.due,1500);
    await call('members','admin',{id:members.reception,name:'Reception',username:'reception',role:'reception',branches:['zahra'],permissions:{refund:false,cancel:false}});
    await call('orders/'+charge.adjustment.id,'reception',{action:'refund',id:randomUUID(),version:0,full:true,reason:'Delivery cancelled',method:'Cash'},403);
    await call('orders/'+charge.adjustment.id,'other',undefined,403);
  }finally{await app.close();}
});

test('concurrent partial refunds preserve discount rounding and never return more than was paid',async()=>{
  const f=await fixture(),{app,call,invoice}=f;
  try{
    const sale=await call('orders','admin',invoice({lines:[{id:'1001',qty:3,price:2000}],discount:1000,payments:[{amount:5000,method:'Cash'}]}));
    const refund=(version)=>({id:randomUUID(),action:'refund',version,lines:[{index:0,qty:1}],reason:'Return one garment',method:'Cash'});
    await call('orders/'+sale.id,'admin',{...refund(sale.version),cashRefund:0},400);
    const first=await call('orders/'+sale.id,'admin',refund(sale.version));assert.equal(first.adjustment.total,1666);
    const attempts=await Promise.all([0,1].map(()=>fetch(f.base+'/api/orders/'+sale.id,{method:'POST',headers:{Cookie:f.cookies.admin,'Content-Type':'application/json',Origin:f.base},body:JSON.stringify(refund(first.version))})));
    assert.deepEqual(attempts.map(r=>r.status).sort(),[200,409]);
    const current=(await call('orders/'+sale.id)).order;
    const final=await call('orders/'+sale.id,'admin',{id:randomUUID(),action:'refund',version:current.version,full:true,reason:'Return final garment',method:'Cash'});
    assert.equal(final.adjustment.total,1667);assert.equal(final.refunded_total,5000);assert.equal(final.paid,0);assert.equal(final.due,0);
    assert.equal(app.storage.sqlite.prepare("SELECT SUM(total) n FROM orders WHERE parent_order_id=? AND document_type='refund'").get(sale.id).n,5000);
    assert.equal(app.storage.sqlite.prepare('SELECT SUM(amount) n FROM payments WHERE order_id=?').get(sale.id).n,0);
    await call('orders/'+sale.id,'admin',refund(final.version),400);
    const withExtra=await call('orders','admin',invoice({lines:[{id:'1001',qty:1,price:2000}],extra:1000,payments:[{amount:3000,method:'Cash'}]}));
    const serviceRefund=await call('orders/'+withExtra.id,'admin',{id:randomUUID(),action:'refund',version:withExtra.version,lines:[{index:0,qty:1}],reason:'Return garment',method:'Cash'});
    assert.equal(serviceRefund.net_total,1000);assert.equal((await call('tracking?branch=zahra')).jobs.some(j=>j.id===withExtra.id),false);
    const remaining=await call('orders/'+withExtra.id,'admin',{id:randomUUID(),action:'refund',version:serviceRefund.version,full:true,reason:'Return remaining extra charge',method:'Cash'});
    assert.equal(remaining.adjustment.total,1000);assert.equal(remaining.refunded_total,3000);assert.equal(remaining.paid,0);
  }finally{await app.close();}
});

test('dishdasha measurements survive held-order conversion and reach the assigned tailor', async () => {
  const {app,call,invoice,detail,members} = await fixture();
  try {
    const {catalogue} = await call('boot','reception');
    const product = catalogue.find(item => item.id === 'dishdasha-tailoring');
    assert.equal(product.measurementFields.length, 21);
    const measurements = {
      frontLength:'56.5', backLength:'59', shoulder:'20.5', chest:'29.5',
      chestHalf:'14.75', waist:'29.5', waistHalf:'14.5', hip:'30.5',
      armhole:'22', armholeHalf:'11', neck:'20', wrist:'7.5', bottomWidth:'17',
      pocketHeight:'13', elbow:'8.5', collarLength:'21', pocketWidth:'5.2',
      pocketLength:'5.5', sleeveLength:'24.2', cuffLength:'4', cuffWidth:'7.5',
    };
    const tailoring = {
      measurements, sleeveStyle:'Classic', penPocket:'no', customerAgreed:true,
      instructions:'Use white thread.',
    };
    const line = {id:product.id, qty:2, price:10000, tailoring};
    const invalid = {...line, tailoring:{...tailoring, measurements:{waistHalf:'-14.5'}}};
    await call('orders','reception',invoice({lines:[invalid]}),400);
    const held = await call('orders','reception',invoice({kind:'held',lines:[line]}));
    const {order} = await call('orders/'+held.id,'reception');
    assert.deepEqual(order.lines[0].tailoring, tailoring);
    const sale = await call('orders','reception',invoice({
      sourceId:held.id, sourceVersion:held.version, tailorId:members.tailora,
      lines:order.lines, payments:[{amount:20000,method:'K-NET'}],
    }));
    assert.equal(sale.lines.length, 1);
    assert.equal(sale.total, 20000);
    assert.deepEqual(sale.lines[0].tailoring, tailoring);
    const notes = sale.lines[0].note;
    for (const {id,label} of product.measurementFields) {
      assert.ok(notes.includes(label + ': ' + measurements[id] + '"'));
    }
    assert.match(notes, /Sleeve style: Classic\nPen pocket: No\nCustomer agreed to the measurements\nUse white thread\./);
    const {job} = await detail(sale.id,'tailora');
    assert.equal(job.tasks[0].note, notes);
    assert.equal(job.tasks[0].quantity, 2);
  } finally {
    await app.close();
  }
});

test('Reception and the assigned Supervisor can start and mark work ready',async()=>{
  const {app,call,invoice,detail,action,members}=await fixture();
  try{
    const sale=await call('orders','reception',invoice({tailorId:members.tailora}));
    const {job}=await detail(sale.id);
    const taskIds=job.tasks.map(task=>task.id);
    await action(sale.id,'tailora',{action:'ready',taskIds},403);
    await call('tracking/'+sale.id,'other',{action:'start',version:job.version,taskIds},403);
    const started=await action(sale.id,'reception',{action:'start',taskIds});
    assert.equal(started.job_status,'In Progress');
    const first=await action(sale.id,'supervisor',{action:'ready',taskIds:[taskIds[0]]});
    assert.equal(first.job_status,'In Progress');
    assert.equal(first.tasks[0].approved_by,members.supervisor);
    assert.equal((await call('orders/'+sale.id)).order.status,'Ongoing');
    const ready=await action(sale.id,'reception',{action:'ready',taskIds:[taskIds[1]]});
    assert.equal(ready.job_status,'Completed');
    assert.equal((await call('orders/'+sale.id)).order.status,'Prepared');
    await action(sale.id,'reception',{action:'ready',taskIds:[taskIds[1]]},409);
    assert.equal(app.storage.sqlite.prepare('SELECT SUM(amount) amount FROM work_credits WHERE order_id=?').get(sale.id).amount,6000);
  }finally{await app.close();}
});

test('all tailoring products have garment fields and office staff can sign the issued invoice once', async () => {
  const {app,members,call,invoice,detail} = await fixture();
  try {
    const boot = await call('boot','reception');
    const catalogue = boot.catalogue.filter(product => product.category === 'Tailoring');
    assert.ok(catalogue.length >= 18);
    for (const product of catalogue) {
      assert.ok(product.measurementFields.length > 0,product.name);
      assert.equal(new Set(product.measurementFields.map(field => field.id)).size,product.measurementFields.length);
    }
    const blouse = catalogue.find(product => product.id === '1336');
    const trousers = catalogue.find(product => product.id === '1335');
    const fields = product => product.measurementFields.map(field => field.id);
    assert.ok(fields(blouse).includes('bust') && fields(blouse).includes('sleeveLength'));
    assert.ok(!fields(blouse).includes('inseam'));
    assert.ok(fields(trousers).includes('inseam') && !fields(trousers).includes('bust'));

    const line = {id:blouse.id,qty:1,price:5000,tailoring:{measurements:{bust:'38.5',sleeveLength:'23'}}};
    await call('orders','reception',invoice({lines:[{...line,tailoring:{measurements:{inseam:'25'}}}]}),400);
    const sale = await call('orders','reception',invoice({tailorId:members.tailora,lines:[line]}));
    assert.equal(sale.lines[0].tailoring.measurements.bust,'38.5');
    assert.deepEqual(sale.lines[0].measurementFields.map(field => field.id),['bust','sleeveLength']);
    assert.match((await detail(sale.id,'tailora')).job.tasks[0].note,/Bust: 38.5"/);

    const route = 'orders/'+sale.id;
    const strokes = [[[100,100],[200,210],[350,95]],[[400,100],[420,95]]];
    const sign = {action:'sign',version:sale.version,strokes};
    assert.equal((await call(route,'reception')).signature,null);
    await call(route,'other',sign,403);
    await call(route,'tailora',sign,403);
    await call(route,'reception',{...sign,version:sign.version+1},409);
    await call(route,'reception',{...sign,strokes:[[[10,10]]]},400);
    await call(route,'reception',{...sign,strokes:[[[10,10],[2001,40]]]},400);
    const [signed,retry] = await Promise.all([call(route,'reception',sign),call(route,'reception',sign)]);
    assert.deepEqual(signed,retry);
    assert.deepEqual(signed.strokes,strokes);
    assert.deepEqual((await call(route,'reception')).signature,signed);
    await call(route,'reception',{...sign,strokes:[[[5,10],[100,50]]]},409);
    assert.equal(app.storage.sqlite.prepare("SELECT COUNT(*) n FROM audit WHERE action='invoice.signed' AND entity=?").get(sale.id).n,1);
    const data = await call('data?branch=zahra','reception');
    assert.ok(!JSON.stringify(data).includes(JSON.stringify(strokes)));
    assert.ok(!JSON.stringify(await call(route+'/customer-status','reception')).includes(JSON.stringify(strokes)));
  } finally {
    await app.close();
  }
});
