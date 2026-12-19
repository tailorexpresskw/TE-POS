import source from './catalogue.json' with {type:'json'};
import {createHash,randomBytes} from 'node:crypto';
import {dailyReceipts,popularServices,analysisSheets,workbook} from './analytics.ts';
import {OFFICE_ROLES} from './workflow.ts';
import {withTailoringMeasurements} from './tailoring-measurements.ts';
import {validateSignature} from './invoice-signatures.ts';
import {METHODS, STATUSES, COUPONS, JOB_STATUSES, ROLES, minimumPasswordLength, canonicalRole, isManagerRole, check, integer, text, canAccess, calculate, kuwaitDay,netTotal} from './domain.ts';

import {createTracking} from './tracking.ts';
import {createNotifications} from './notifications.ts';
import {createAdjustments} from './adjustments.ts';
import type {Database, DocumentStore, Row} from './storage.ts';

type ShiftControls={branch:(member:Row,branch:string,request?:Request)=>void;read:(member:Row,id:string)=>Row;write:(member:Row,id:string,body:Row)=>Row;alerts:(member:Row,url:URL)=>Row;inbox:(member:Row)=>{items:Row[];unread:number};mark:(member:Row,id:string)=>Row};
type DeliveryControls={configured:boolean;storageDeliveriesUrl:string;config:(member:Row)=>Promise<Row>;saveConfig:(member:Row,body:Row)=>Promise<Row>;options:(sale:Row)=>Promise<Row>;checkoutOptions:(branch:string)=>Promise<Row>;checkout:(member:Row,branch:string,input:Row)=>Promise<Row>;read:(sale:Row)=>Row|null;write:(member:Row,sale:Row,body:Row)=>Promise<Row>};
type HomeServiceControls={prices:()=>Promise<Row>;quote:(input:Row)=>Promise<Row>};
export function createService(runtime: {database: Database; bucket: DocumentStore; authenticate: (request:Request)=>Promise<{userId:string;shiftAccess?:Row}|null>; hashPassword:(password:string,role:string)=>Promise<string>;pushPublicKey?:string;shifts?:ShiftControls;deliveries?:DeliveryControls;homeService?:HomeServiceControls}) {
const now=()=>new Date().toISOString();
const uuid=()=>crypto.randomUUID();
const db=()=>runtime.database;
const stmt=(sql:string,...args:any[])=>db().prepare(sql).bind(...args);
async function all(sql:string,...args:any[]):Promise<Row[]> {return (await stmt(sql,...args).all()).results as Row[];}
async function first(sql:string,...args:any[]):Promise<Row|null> {return stmt(sql,...args).first();}
function log(branch:string, actor:Row, action:string, entity:string, detail='',whenChanged=false) {
  return stmt('INSERT INTO audit (id,branch,actor,action,entity,detail,created_at) SELECT ?,?,?,?,?,?,?'+(whenChanged?' WHERE changes()=1':''),uuid(),branch,actor.user_id,action,entity,detail,now());
}
const notifications=createNotifications(runtime.database,runtime.pushPublicKey,runtime.shifts);
const requestContexts=new WeakMap<Row,Request>();
const branchList=()=>all('SELECT * FROM branches ORDER BY name COLLATE NOCASE');
const workflow={all,first,stmt,db,log,notifications,branchList,branchAccess};
const tracking=createTracking(workflow),adjustments=createAdjustments(workflow);
async function identity(request:Request) {
  const user=await runtime.authenticate(request); check(user,'Sign in to continue.',401);
  const member=await first('SELECT * FROM members WHERE user_id=? AND active=1',user.userId);
  check(member,'Your account has not been given staff access. Ask your administrator.',403);
  member.role=canonicalRole(member.role);check(ROLES.includes(member.role),'Your role is not configured. Ask an administrator.',403);
  member.permissions=JSON.parse(member.permissions??'{}');
  const available=await branchList();
  member.assigned_branches=JSON.parse(member.branches);
  member.shift_access=user.shiftAccess;
  member.branches=member.assigned_branches.filter((id:string)=>available.some(b=>b.id===id&&b.active===1)&&(!user.shiftAccess?.enabled||user.shiftAccess.allowedBranches.includes(id)));
  requestContexts.set(member,request);return member;
}
async function branchAccess(member:Row,branch:string,historical=false) {
  if(member.shift_access?.enabled&&member.assigned_branches?.includes(branch))runtime.shifts?.branch({...member,branches:member.assigned_branches},branch,requestContexts.get(member));
  const record=await first('SELECT * FROM branches WHERE id=?',branch);
  check(record&&canAccess(member as any,branch,[record])&&(record.active===1||(historical&&member.role==='admin')),'You do not have access to this branch.',403);
  return record;
}
function manager(member:Row) {check(isManagerRole(member.role),'Manager access required.',403);}
function admin(member:Row) {check(member.role==='admin','Administrator access required.',403);}
async function catalogue() {
  const overrides=await all('SELECT * FROM prices');
  return source.map(product => {
    const override = overrides.find(item => item.id === product.id);
    return {...withTailoringMeasurements(product),...override,active:override?.active??1};
  });
}
async function order(member:Row,id:string) {
  const result=await first("SELECT o.*,COALESCE((SELECT group_concat(DISTINCT m2.name) FROM work_items w JOIN members m2 ON m2.id=w.tailor_id WHERE w.order_id=o.id AND w.status<>'Cancelled'),m.name) tailor_name,m.active tailor_active FROM orders o LEFT JOIN members m ON m.id=o.tailor_id WHERE o.id=?",id); check(result,'Sale not found.',404); await branchAccess(member,result.branch,true); return result;
}
function decode(row:Row) {return {...row,lines:JSON.parse(row.lines),delivery_details:JSON.parse(row.delivery_details??'{}'),home_service_details:JSON.parse(row.home_service_details??'{}'),net_total:netTotal(row),due:['refund','cancellation'].includes(row.document_type)?0:Math.max(0,netTotal(row)-row.paid)};}
function canSignInvoice(sale: Row) {
  return ['sale','quotation','refund','cancellation'].includes(sale.kind)
    && !['Voided','Refunded'].includes(sale.status);
}

async function invoiceSignature(id: string) {
  const signature = await first('SELECT strokes,signed_at,invoice_version FROM invoice_signatures WHERE order_id=?',id);
  return signature ? {
    strokes:JSON.parse(signature.strokes),
    signedAt:signature.signed_at,
    invoiceVersion:signature.invoice_version,
  } : null;
}

async function signInvoice(member: Row, sale: Row, body: Row) {
  await branchAccess(member,sale.branch);
  const version = integer(body.version,'Invoice version');
  const strokes = validateSignature(body.strokes);
  const encoded = JSON.stringify(strokes);
  // A network retry with the same ink returns the original signature.
  const alreadySigned = async () => {
    const signed = await invoiceSignature(sale.id);
    if (signed) check(JSON.stringify(signed.strokes) === encoded,'This invoice already has a customer signature.',409);
    return signed;
  };
  const existing = await alreadySigned();
  if (existing) return existing;
  check(canSignInvoice(sale),'This invoice is unavailable for signing.',409);
  const timestamp = now();
  const results = await db().batch([
    stmt(`INSERT INTO invoice_signatures(order_id,strokes,invoice_version,signed_at,recorded_by)
      SELECT id,?,version,?,? FROM orders WHERE id=? AND version=?
        AND kind IN ('sale','quotation','refund','cancellation') AND status NOT IN ('Voided','Refunded')
      ON CONFLICT(order_id) DO NOTHING RETURNING order_id`,
      encoded,timestamp,member.id,sale.id,version),
    log(sale.branch,member,'invoice.signed',sale.id,JSON.stringify({version}),true),
  ]);
  if (results[0].results.length) return {strokes,signedAt:timestamp,invoiceVersion:version};
  const duplicate = await alreadySigned();
  check(duplicate,'This invoice changed. Reopen it before signing.',409);
  return duplicate;
}

function dateRange(url:URL) {
  const from=url.searchParams.get('from')||kuwaitDay(); const to=url.searchParams.get('to')||from;
  const start=new Date(from+'T00:00:00+03:00'),end=new Date(to+'T23:59:59.999+03:00');
  check(/^\d{4}-\d{2}-\d{2}$/.test(from)&&/^\d{4}-\d{2}-\d{2}$/.test(to)&&from<=to&&!isNaN(+start)&&!isNaN(+end),'Select a valid date range.');
  return [start.toISOString(),end.toISOString()];
}
async function coupons(activeOnly=true) {
  const codes=await all('SELECT * FROM discount_codes'+(activeOnly?' WHERE active=1':'')+' ORDER BY id');
  return [...COUPONS,...codes.map(({id,name,sponsor,percent,active})=>({id,name,sponsor,percent,active}))];
}
async function customerPoints(id:string) {
  const row=await first(`SELECT COALESCE(SUM((MAX(total-refunded_total,0)+2)/5),0) AS points
    FROM orders WHERE customer_id=? AND kind='sale' AND status NOT IN ('Voided','Refunded')`,id);
  return row?.points??0;
}
function portalHash(token:string) {return createHash('sha256').update(token).digest('hex');}
async function customerPortal(body:Row) {
  const token=body.token;
  check(typeof token==='string'&&/^[A-Za-z0-9_-]{43}$/.test(token),'This customer link is invalid or expired.',404);
  const record=await first(`SELECT c.id,c.name FROM customer_portal_links l JOIN customers c ON c.id=l.customer_id
    WHERE l.token_hash=? AND l.expires_at>?`,portalHash(token),now());
  check(record,'This customer link is invalid or expired.',404);
  const orders=await all(`SELECT o.bill,b.name AS branch,o.status,o.job_status,o.created_at,o.due_date,
    MAX(0,o.total-o.refunded_total) AS total,
    MAX(0,o.total-o.refunded_total-o.paid)+COALESCE((SELECT SUM(MAX(0,child.total-child.refunded_total-child.paid))
      FROM orders child WHERE child.parent_order_id=o.id AND child.kind='sale' AND child.status NOT IN ('Voided','Refunded')),0) AS due,
    COALESCE(NULLIF(d.remote_status,''),d.desired_status,'') AS delivery_status,
    COALESCE(d.eta_label,'') AS eta
    FROM orders o LEFT JOIN branches b ON b.id=o.branch LEFT JOIN customer_deliveries d ON d.order_id=o.id
    WHERE o.customer_id=? AND o.kind='sale' AND o.document_type='invoice' AND o.parent_order_id IS NULL AND o.status NOT IN ('Voided','Refunded')
    ORDER BY o.created_at DESC LIMIT 100`,record.id);
  return {customer:record.name,points:await customerPoints(record.id),orders};
}
async function markOrderReady(member:Row,id:string,body:Row) {
  const sale=await order(member,id);
  await branchAccess(member,sale.branch);
  check(sale.kind==='sale'&&sale.document_type==='invoice','Only the main sale can be marked ready.');
  if(member.role==='tailor')check(await first("SELECT id FROM work_items WHERE order_id=? AND tailor_id=? AND status<>'Cancelled'",id,member.id),'This work is not assigned to you.',403);
  check(['Ongoing','Prepared'].includes(sale.status),'This invoice cannot be marked ready.',409);
  if(sale.status==='Prepared')return {ok:true};
  const version=integer(body.version,'Version');
  check(version===sale.version,'This sale changed. Refresh and try again.',409);
  const pending=(await tracking.tasks(sale)).filter(task=>!['Completed','Cancelled'].includes(task.status));
  if(pending.length&&OFFICE_ROLES.includes(member.role)){
    check(pending.every(task=>task.tailor_id),'Assign a tailor to every unfinished service first.',409);
    await tracking.progress(member,id,{action:'ready',version,taskIds:pending.map(task=>task.id)});
  } else {
    check(!pending.length,'Reception must approve the unfinished services first.',409);
    const [updated]=await db().batch([
      stmt("UPDATE orders SET status='Prepared',version=version+1,updated_at=? WHERE id=? AND version=? AND status='Ongoing' RETURNING id",now(),id,version),
      log(sale.branch,member,'sale.status',id,'Prepared',true),
    ]);
    check(updated.results.length,'This sale changed. Refresh and try again.',409);
  }
  return {ok:true};
}
async function read(member:Row,path:string[],url:URL):Promise<any> {
  if(path[0]==='preferences'){
    return await first('SELECT theme FROM member_preferences WHERE member_id=?',member.id)??{theme:'system'};
  }
  if(path[0]==='today-sales'){
    check(member.role!=='tailor','Sales access required.',403);
    const selected=text(url.searchParams.get('branch'),100);
    const ids=selected==='all'
      ? (member.role==='admin'?(await branchList()).map(branch=>branch.id):member.branches)
      : [(await branchAccess(member,selected,true)).id];
    const date=kuwaitDay();
    const [start,end]=dateRange(new URL('http://localhost?from='+date));
    return dailyReceipts(all,start,end,ids);
  }
  if(path[0]==='analysis'){
    admin(member);
    const [start,end]=dateRange(url);
    const [services,alerts,security]=await Promise.all([
      popularServices(all,start,end,25),
      all(`SELECT n.title,n.message,n.created_at,n.read_at,b.name AS branch,m.name AS staff,o.bill
        FROM notifications n JOIN members m ON m.id=n.member_id JOIN orders o ON o.id=n.order_id
        LEFT JOIN branches b ON b.id=n.branch WHERE n.created_at BETWEEN ? AND ?
        ORDER BY n.created_at DESC,n.id DESC LIMIT 250`,start,end),
      all(`SELECT first_at AS created_at,staff_name AS staff,reason AS message,source,attempts
        FROM security_alerts WHERE first_at BETWEEN ? AND ? ORDER BY first_at DESC LIMIT 250`,start,end),
    ]);
    return {services,alerts,security};
  }
  if(path[0]==='discount-codes'){admin(member);return coupons(false);}
  if(path[0]==='home-service-prices'){
    check(['admin','manager','supervisor','reception','cashier'].includes(member.role),'Office staff access required.',403);
    await branchAccess(member,text(url.searchParams.get('branch'),100));
    check(runtime.homeService,'Home Service pricing is unavailable.',503);
    return runtime.homeService.prices();
  }
  if(path[0]==='inventory-connection'){admin(member);check(runtime.deliveries,'Delivery integration is unavailable.',503);return runtime.deliveries.config(member);}
  if(path[0]==='shifts'){admin(member);check(runtime.shifts,'Shift controls are not configured.',503);return path[1]==='alerts'?runtime.shifts.alerts(member,url):runtime.shifts.read(member,text(path[1],100));}
  if(path[0]==='notifications')return notifications.read(member,path);
  if(path[0]==='boot') {
    const available=(await branchList()).filter(b=>b.active===1);
    const staff=await all('SELECT id,name,role,branches,active FROM members WHERE active=1');
    const visibleStaff=staff.map((s):Row=>({...s,role:canonicalRole(s.role),branches:JSON.parse(s.branches)})).filter(s=>member.role==='admin'||(member.role==='tailor'?s.id===member.id:s.branches.some((b:string)=>canAccess(member as any,b,available))));
    return {member,branches:available.filter(b=>canAccess(member as any,b.id,available)),catalogue:['tailor','accounting'].includes(member.role)?[]:await catalogue(),methods:member.role==='tailor'?[]:METHODS,statuses:STATUSES,jobStatuses:JOB_STATUSES,coupons:['tailor','accounting'].includes(member.role)?[]:await coupons(),staff:visibleStaff,theme:(await first('SELECT theme FROM member_preferences WHERE member_id=?',member.id))?.theme??'system'};
  }
  if(member.role==='accounting')check(path[0]==='data'||(path[0]==='orders'&&path[1]&&!path[2]),'Accounting access is limited to sales and payments.',403);
  if(path[0]==='tracking')return tracking.read(member,path[1],url);
  if(member.role!=='accounting')tracking.office(member);
  if(path[0]==='tailors'){
    const branch=text(url.searchParams.get('branch'),100);
    await branchAccess(member,branch);
    const staff=await all(`SELECT id,name,role,branches FROM members WHERE active=1 AND role='tailor'
      AND EXISTS(SELECT 1 FROM json_each(members.branches) WHERE value=?) ORDER BY name COLLATE NOCASE,id`,branch);
    return staff.map(person=>({...person,branches:JSON.parse(person.branches)}));
  }
  if(path[0]==='coupons')return coupons();
  if(path[0]==='delivery-options'){const branch=text(url.searchParams.get('branch'),100);await branchAccess(member,branch);check(runtime.deliveries,'Delivery integration is unavailable.',503);return runtime.deliveries.checkoutOptions(branch);}
  if(path[0]==='dashboard'){const [start,end]=dateRange(url);return tracking.dashboard(member,url,start,end);}
  if(path[0]==='exceptions'){const [start,end]=dateRange(url);return tracking.exceptions(member,url,start,end);}
  if(path[0]==='customers') {
    if(path[1]) {
      const branch=text(url.searchParams.get('branch'),100);await branchAccess(member,branch);
      const customer=await first('SELECT * FROM customers WHERE id=?',text(path[1],100));check(customer,'Customer not found.',404);
      const summary=await first("SELECT COUNT(*) bills,COALESCE(SUM(total-refunded_total),0) total,COALESCE(SUM(paid),0) paid,COALESCE(SUM(total-refunded_total-paid),0) due,MIN(created_at) first_bill,MAX(created_at) last_bill FROM orders WHERE customer_id=? AND branch=? AND kind='sale' AND status NOT IN ('Voided','Refunded')",customer.id,branch);
      const history=await all("SELECT id,bill,branch,total,paid,status,created_at,parent_order_id,document_type,charge_kind FROM orders WHERE customer_id=? AND branch=? AND kind='sale' ORDER BY created_at DESC LIMIT 100",customer.id,branch);
      const addresses=await all('SELECT id,label,address FROM customer_addresses WHERE customer_id=? ORDER BY label,id',customer.id);
      const portal=member.role==='admin'?await first('SELECT expires_at FROM customer_portal_links WHERE customer_id=? AND expires_at>?',customer.id,now()):null;
      return {customer:{...customer,addresses},summary:{...summary,points:await customerPoints(customer.id)},history,portal};
    }
    const q=text(url.searchParams.get('q'),100); if(!q) return [];
    const digits=q.replace(/[^0-9]/g,'');
    return all("SELECT * FROM customers WHERE instr(lower(name),lower(?))>0 OR instr(phone,?)>0 OR (?<>'' AND instr(replace(replace(replace(replace(replace(phone,' ',''),'-',''),'(',''),')',''),'+',''),?)>0) ORDER BY name LIMIT 30",q,q,digits,digits);
  }
  if(path[0]==='data') {
    const branch=text(url.searchParams.get('branch'),100); await branchAccess(member,branch,true);
    const [start,end]=dateRange(url);
    const sales=await all("SELECT o.*,m.name tailor_name,m.active tailor_active FROM orders o LEFT JOIN members m ON m.id=o.tailor_id WHERE o.branch=? AND ((o.created_at BETWEEN ? AND ?) OR o.kind IN ('held','quotation')) ORDER BY o.created_at DESC LIMIT 5000",branch,start,end);
    return {orders:sales.map(decode),payments:await all('SELECT p.*,o.bill,COALESCE(m.name,p.actor) AS staff_name FROM payments p JOIN orders o ON o.id=p.order_id LEFT JOIN members m ON m.id=p.actor OR m.user_id=p.actor WHERE p.branch=? AND p.created_at BETWEEN ? AND ? ORDER BY p.created_at DESC LIMIT 5000',branch,start,end),expenses:await all('SELECT * FROM expenses WHERE branch=? AND created_at BETWEEN ? AND ? ORDER BY created_at DESC LIMIT 1000',branch,start,end)};
  }
  if(path[0]==='orders' && path[1]) {
    const sale=await order(member,path[1]);
    if(member.role==='accounting')return {order:decode(sale),payments:await all('SELECT * FROM payments WHERE order_id=? ORDER BY created_at',sale.id)};
    if(path[2]==='delivery-options'){
      check(runtime.deliveries,'Delivery integration is unavailable.',503);
      const settings=await runtime.deliveries.options(sale);
      const savedAddresses=sale.customer_id?await all('SELECT id,label,address FROM customer_addresses WHERE customer_id=? ORDER BY label,id',sale.customer_id):[];
      return {...settings,savedAddresses};
    }
    if(path[2]==='delivery'){return {delivery:runtime.deliveries?.read(sale)??null,configured:runtime.deliveries?.configured??false,storageUrl:runtime.deliveries?.storageDeliveriesUrl??''};}
    const parent=sale.parent_order_id?await first('SELECT id,bill FROM orders WHERE id=?',sale.parent_order_id):null;
    if(path[2]==='customer-status'){
      const work=await tracking.tasks(sale);
      const delivery=runtime.deliveries?.read(sale);
      return {invoice:sale.bill,status:sale.status,workStatus:sale.job_status,collectionDate:sale.due_date,delivery:delivery?{status:delivery.remote_status||delivery.desired_status,driverName:delivery.driver_name,eta:delivery.eta_label,deliveredAt:delivery.delivered_at}:null,
        services:JSON.parse(sale.lines).map((l:Row,i:number)=>({name:l.name,quantity:l.qty,status:work.filter(w=>w.line_index===i&&w.is_latest).map(w=>w.status)}))};
    }
    const returned=parent?await first('SELECT COALESCE(-SUM(amount),0) amount FROM payments WHERE order_id=? AND amount<0 AND instr(reference,?)=1',parent.id,sale.bill):null;
    return {order:{...decode(sale),parent_bill:parent?.bill??'',cash_returned:returned?.amount??0},parent,
      signature:await invoiceSignature(sale.id),canSign:canSignInvoice(sale),
      related:await all('SELECT id,bill,document_type,charge_kind,total,paid,refunded_total,status,created_at FROM orders WHERE parent_order_id=? ORDER BY created_at',sale.id),
      refundOptions:sale.kind==='sale'?await adjustments.options(sale):[],
      tasks:await tracking.tasks(sale),payments:await all('SELECT * FROM payments WHERE order_id=? ORDER BY created_at',sale.id),attachments:await all('SELECT id,name,type FROM attachments WHERE order_id=?',sale.id)};
  }
  if(path[0]==='admin') {
    admin(member); const [start,end]=dateRange(url);
    return {branches:await branchList(),members:(await all('SELECT id,email,username,name,role,branches,active,permissions FROM members ORDER BY role,name')).map(m=>({...m,role:canonicalRole(m.role)})),audit:await all('SELECT * FROM audit ORDER BY created_at DESC LIMIT 150'),summary:await all("SELECT branch,COUNT(*) count,SUM(total-refunded_total) total,SUM(paid) paid,SUM(total-refunded_total-paid) due FROM orders WHERE kind='sale' AND status NOT IN ('Voided','Refunded') AND created_at BETWEEN ? AND ? GROUP BY branch",start,end)};
  }
  check(false,'Endpoint not found.',404);
}
async function write(member:Row,path:string[],body:Row):Promise<any> {
  if(path[0]==='preferences'){
    const theme=text(body.theme,10);check(['system','light','dark'].includes(theme),'Choose a display theme.');
    await stmt('INSERT INTO member_preferences(member_id,theme) VALUES (?,?) ON CONFLICT(member_id) DO UPDATE SET theme=excluded.theme',member.id,theme).run();
    return {theme};
  }
  if(path[0]==='orders'&&path[1]&&path[2]==='ready')return markOrderReady(member,path[1],body);
  if(member.role==='accounting')check(false,'Accounting can view invoices and payments.',403);
  if(path[0]==='discount-codes'){
    admin(member);
    const id=text(body.id,30).toLowerCase(),name=text(body.name,80),sponsor=text(body.sponsor,80);
    const percent=integer(body.percent,'Discount percent',1,100),active=body.active===0?0:1;
    check(/^[a-z0-9][a-z0-9_-]*$/.test(id),'Use letters, numbers, hyphens or underscores for the code.');
    check(name,'Enter a discount name.');
    check(!COUPONS.some(coupon=>coupon.id===id),'This code is reserved.');
    await db().batch([
      stmt('INSERT INTO discount_codes(id,name,sponsor,percent,active) VALUES (?,?,?,?,?) ON CONFLICT(id) DO UPDATE SET name=excluded.name,sponsor=excluded.sponsor,percent=excluded.percent,active=excluded.active',id,name,sponsor,percent,active),
      log('',member,'discount.updated',id,JSON.stringify({name,sponsor,percent,active})),
    ]);
    return {id,name,sponsor,percent,active};
  }
  if(path[0]==='inventory-connection'){admin(member);check(runtime.deliveries,'Delivery integration is unavailable.',503);return runtime.deliveries.saveConfig(member,body);}
  if(path[0]==='shifts'){admin(member);check(runtime.shifts,'Shift controls are not configured.',503);if(path[1]==='alerts'){check(body.action==='read','Invalid alert action.');return runtime.shifts.mark(member,text(body.id??'all',100));}return runtime.shifts.write(member,text(path[1],100),body);}
  if(path[0]==='notifications')return notifications.write(member,path,body);
  if(path[0]==='tracking'&&path[1])return tracking.progress(member,path[1],body);
  tracking.office(member);
  if(path[0]==='branches') {
    admin(member);check(!path[1],'Endpoint not found.',404);
    const name=text(body.name,100),code=text(body.code,8).toUpperCase();
    check(name.length>=2,'Enter a branch name with at least 2 characters.');
    check(/^[A-Z][A-Z0-9]{1,7}$/.test(code),'Use a branch code with 2–8 letters or numbers, starting with a letter.');
    check(!await first('SELECT id FROM branches WHERE lower(name)=lower(?) OR upper(code)=?',name,code),'This branch name or code is already in use.',409);
    const id=uuid();
    await db().batch([stmt('INSERT INTO branches(id,name,code,active,created_at) VALUES (?,?,?,1,?)',id,name,code,now()),log('',member,'branch.created',id,JSON.stringify({name,code}))]);
    return {id,name,code,active:1};
  }
  if(path[0]==='customers') {
    if(path[1]&&['addresses','portal'].includes(path[2])){
      const id=text(path[1],100),branch=text(body.branch,100),action=text(body.action,20);
      await branchAccess(member,branch);
      check(await first('SELECT id FROM customers WHERE id=?',id),'Customer not found.',404);
      if(path[2]==='portal'){
        admin(member);
        check(['issue','revoke'].includes(action),'Invalid tracking link action.');
        const token=action==='issue'?randomBytes(32).toString('base64url'):'';
        const expiresAt=new Date(Date.now()+90*86400000).toISOString();
        await db().batch([
          token?stmt('INSERT INTO customer_portal_links(customer_id,token_hash,expires_at) VALUES (?,?,?) ON CONFLICT(customer_id) DO UPDATE SET token_hash=excluded.token_hash,expires_at=excluded.expires_at',id,portalHash(token),expiresAt)
               :stmt('DELETE FROM customer_portal_links WHERE customer_id=?',id),
          log(branch,member,'customer.portal.'+action,id),
        ]);
        return token?{token,expires_at:expiresAt}:{ok:true};
      }
      const addressId=text(body.id,100);
      if(action==='remove'){
        check(addressId,'Select a saved address.');
        await db().batch([stmt('DELETE FROM customer_addresses WHERE id=? AND customer_id=?',addressId,id),log(branch,member,'customer.address.removed',id,addressId,true)]);
        return {ok:true};
      }
      check(action==='save','Invalid address action.');
      const label=text(body.label,50),address=text(body.address,500);
      check(label&&address,'Enter an address label and address.');
      if(addressId){
        const [updated]=await db().batch([stmt('UPDATE customer_addresses SET label=?,address=? WHERE id=? AND customer_id=? RETURNING id',label,address,addressId,id),log(branch,member,'customer.address.updated',id,addressId,true)]);
        check(updated.results.length,'Saved address not found.',404);
        return {id:addressId,label,address};
      }
      const newId=uuid();
      await db().batch([stmt('INSERT INTO customer_addresses(id,customer_id,label,address) VALUES (?,?,?,?)',newId,id,label,address),log(branch,member,'customer.address.added',id,newId)]);
      return {id:newId,label,address};
    }
    const name=text(body.name,100),phone=text(body.phone,30),address=text(body.address,500);
    check(name.length>0,'Enter a customer name.'); check(!phone || /^[+\d\s()-]{5,30}$/.test(phone),'Enter a valid phone number.');
    if(body.branch)await branchAccess(member,text(body.branch,100));
    if(path[1]) {
      const id=text(path[1],100);check(await first('SELECT id FROM customers WHERE id=?',id),'Customer not found.',404);
      await db().batch([stmt('UPDATE customers SET name=?,phone=?,address=? WHERE id=?',name,phone,address,id),log(text(body.branch,100),member,'customer.updated',id)]);
      return first('SELECT * FROM customers WHERE id=?',id);
    }
    const id=uuid(); await db().batch([stmt('INSERT INTO customers (id,name,phone,address,created_at) VALUES (?,?,?,?,?)',id,name,phone,address,now()),log('',member,'customer.created',id)]);
    return {id,name,phone,address};
  }
  if(path[0]==='orders' && !path[1]) {
    const branch=text(body.branch,100); await branchAccess(member,branch);
    const id=text(body.id,100); check(/^[a-zA-Z0-9-]{16,100}$/.test(id),'Missing transaction identifier.');
    const existing=await first('SELECT * FROM orders WHERE id=?',id);
    if(existing) {await branchAccess(member,existing.branch); return decode(existing);}
    const kind=text(body.kind,20); check(['sale','held','quotation'].includes(kind),'Invalid order type.');
    check(!Array.isArray(body.lines)||!body.lines.some((line:Row)=>['1358','01505','10333'].includes(line.id)),'Select the Home Service fee and booking area again before saving.');
    const requestedCode=text(body.coupon,50).toLowerCase();
    const totals=calculate({...body,coupon:requestedCode},await catalogue(),isManagerRole(member.role),requestedCode?await coupons():COUPONS);
    let homeService:Row|null=null;
    if(body.homeService!=null){
      check(['admin','manager','supervisor','reception','cashier'].includes(member.role),'Office staff access required.',403);
      check(runtime.homeService,'Home Service pricing is unavailable.',503);
      homeService=await runtime.homeService.quote(body.homeService);
      totals.extra=integer(totals.extra+homeService.fee,'Extra including Home Service');
      totals.total=integer(totals.total+homeService.fee,'Total including Home Service');
      await branchAccess(member,branch);
    }
    let delivery:Row|null=null;
    if(body.delivery!=null){
      check(runtime.deliveries,'Delivery integration is unavailable.',503);
      delivery=await runtime.deliveries.checkout(member,branch,body.delivery);
      totals.extra=integer(totals.extra+delivery.fee,'Extra including delivery');
      totals.total=integer(totals.total+delivery.fee,'Total including delivery');
      await branchAccess(member,branch);
    }
    const paymentList=body.payments??[]; check(Array.isArray(paymentList)&&paymentList.length<=8,'Invalid payments.');
    const payments=paymentList.map((p:any)=>({amount:integer(p.amount,'Payment',1),method:text(p.method,40),reference:text(p.reference,120)}));
    check(payments.every(p=>METHODS.includes(p.method)),'Unknown payment method.');
    const paid=payments.reduce((s,p)=>s+p.amount,0); check(paid<=totals.total,'Payment exceeds total.'); check(kind==='sale' || paid===0,'Held orders and quotations cannot receive payments.');
    const customer=body.customerId ? await first('SELECT * FROM customers WHERE id=?',text(body.customerId,100)) : null;
    check(!body.customerId || customer,'Customer not found.');
    const staff=text(body.staff,100); if(staff) {const s=await first('SELECT * FROM members WHERE id=? AND active=1',staff); check(s && canAccess({...s,branches:JSON.parse(s.branches)} as any,branch,[{id:branch}]),'Employee is not assigned to this branch.');}
    const tailorId=text(body.tailorId,100);await tracking.validateTailor(branch,tailorId);
    const timestamp=now(),b=(await first('SELECT code FROM branches WHERE id=?',branch))!;
    const bill=`${b.code}-${kuwaitDay().replaceAll('-','')}-${id.slice(-8).toUpperCase()}`;
    const sourceId=text(body.sourceId,100); let sourceOrder:Row|null=null;
    if(sourceId) {sourceOrder=await order(member,sourceId); check(sourceOrder.branch===branch&&['held','quotation'].includes(sourceOrder.kind),'This saved order has already been converted.',409);}
    const docs=body.attachments??[]; check(Array.isArray(docs)&&docs.length<=10,'Maximum 10 documents.');
    for(const doc of docs) check(await first('SELECT id FROM attachments WHERE id=? AND branch=? AND (order_id IS NULL OR order_id=?)',text(doc,100),branch,sourceId),'Document is unavailable.');
    const operations=[];
    if(sourceOrder) operations.push(stmt("UPDATE orders SET kind='converted',version=version+1 WHERE id=? AND kind IN ('held','quotation') AND version=? RETURNING id",sourceId,integer(body.sourceVersion,'Saved order version')));
    // A unique source marker makes conversion safe even when two tills resume the same draft.
    const externalId=sourceId?`converted:${sourceId}`:null;
    operations.push(stmt('INSERT INTO orders (id,branch,bill,kind,customer_id,customer_name,phone,address,lines,subtotal,discount,extra,total,paid,notes,cashier,cashier_id,staff,aggregator,status,created_at,updated_at,due_date,version,external_id,coupon,tailor_id,job_status,assigned_at,job_updated_at) VALUES (?,?,?,?,?,?,?,?,?,?,?,?,?,?,?,?,?,?,?,?,?,?,?,?,?,?,?,?,?,?)',id,branch,bill,kind,customer?.id??null,customer?.name??'Walk-in customer',customer?.phone??'',customer?.address??'',JSON.stringify(totals.lines),totals.subtotal,totals.discount,totals.extra,totals.total,paid,text(body.notes,4000),member.name,member.user_id,staff,text(body.aggregator,100),kind==='held'?'Held':kind==='quotation'?'Quotation':'Ongoing',timestamp,timestamp,text(body.dueDate,30),0,externalId,requestedCode,tailorId||null,'Pending',tailorId?timestamp:'',tailorId?timestamp:''));
    if(tailorId&&kind==='sale')operations.push(tracking.event(member,{id,branch},'assigned',JSON.stringify({from:'',to:tailorId,note:'Assigned at invoicing'}),false,`assigned:${id}:0`));
    if(delivery){
      const payload={...delivery.payload,fee:delivery.fee,sourceOrderId:id,invoiceNo:bill,deliveryInvoiceId:id,customerChargeFils:delivery.fee};
      operations.push(stmt('UPDATE orders SET delivery_fee=?,delivery_details=?,customer_name=?,phone=?,address=? WHERE id=?',delivery.fee,JSON.stringify(payload),payload.customerName,payload.customerPhone,payload.address,id));
      if(kind==='sale')operations.push(stmt("INSERT INTO customer_deliveries(id,order_id,branch,payload,delivery_invoice_id,desired_status,sync_state,created_at,updated_at,created_by) VALUES (?,?,?,?,?,'draft','draft',?,?,?)",'pos-'+uuid(),id,branch,JSON.stringify(payload),id,timestamp,timestamp,member.id));
    }
    if(kind==='sale')operations.push(...tracking.initialTasks(id,branch,totals.lines,tailorId,timestamp));
    if(kind==='sale')operations.push(stmt('INSERT INTO integration_events(id,order_id,branch,type,payload,created_at) VALUES (?,?,?,?,?,?)',uuid(),id,branch,'invoice.created',JSON.stringify({orderId:id,bill,branch,sourceId}),timestamp));
    for(const p of payments) operations.push(stmt('INSERT INTO payments (id,order_id,branch,amount,method,reference,actor,created_at) VALUES (?,?,?,?,?,?,?,?)',uuid(),id,branch,p.amount,p.method,p.reference,member.user_id,timestamp));
    if(homeService) operations.push(stmt('UPDATE orders SET home_service_details=? WHERE id=?',JSON.stringify(homeService),id));
    for(const doc of docs) operations.push(stmt('UPDATE attachments SET order_id=? WHERE id=?',id,doc));
    operations.push(log(branch,member,`${kind}.created`,id,sourceId?`Converted ${sourceId}`:''));
    if(tailorId&&kind==='sale')operations.push(notifications.assigned(id,0,member.id));
    await db().batch(operations); return decode((await first('SELECT * FROM orders WHERE id=?',id))!);
  }
  if(path[0]==='orders' && path[1]) {
    const sale=await order(member,path[1]),action=text(body.action,40);
    if(path[2]==='delivery'){check(runtime.deliveries,'Delivery integration is unavailable.',503);return runtime.deliveries.write(member,sale,body);}
    if(action==='sign')return signInvoice(member,sale,body);
    if(['refund','void','cancel','charge'].includes(action)){
      const result=await adjustments.write(member,sale,body);return {...decode(result.order),adjustment:decode(result.document)};
    }
    const version=integer(body.version,'Version');
    if(action==='payment') {
      const duplicate=await first('SELECT * FROM payments WHERE id=?',text(body.id,100));
      if(duplicate) {check(duplicate.order_id===sale.id,'Payment identifier conflict.',409);return decode(sale);}
    }
    check(version===sale.version,'This sale changed. Refresh and try again.',409);
    check(sale.kind==='sale','Only sales can be updated.');
    if(action==='assign'){await tracking.assign(member,sale,body);}
    else if(action==='payment') {
      check(!['Voided','Refunded'].includes(sale.status),'This sale is no longer payable.');
      const id=text(body.id,100); check(/^[a-zA-Z0-9-]{16,100}$/.test(id),'Missing payment identifier.');
      const duplicate=await first('SELECT * FROM payments WHERE id=?',id);
      if(duplicate) {check(duplicate.order_id===sale.id,'Payment identifier conflict.',409); return decode(sale);}
      const amount=integer(body.amount,'Payment',1),method=text(body.method,40); check(METHODS.includes(method),'Unknown payment method.'); check(amount<=netTotal(sale)-sale.paid,'Payment exceeds balance due.');
      const timestamp=now();
      const results=await db().batch([
        stmt('UPDATE orders SET paid=paid+?,version=version+1,updated_at=? WHERE id=? AND version=? AND paid+?<=total-refunded_total RETURNING id',amount,timestamp,sale.id,version,amount),
        log(sale.branch,member,'payment.recorded',sale.id,JSON.stringify({amount,method}),true),
        stmt('INSERT INTO payments (id,order_id,branch,amount,method,reference,actor,created_at) SELECT ?,?,?,?,?,?,?,? WHERE changes()=1',id,sale.id,sale.branch,amount,method,text(body.reference,120),member.user_id,timestamp),
      ]);
      check(results[0].results.length,'Another payment was recorded. Refresh and try again.',409);
    } else if(action==='status') {
      const status=text(body.status,40); check(STATUSES.includes(status),'Invalid status.');
      check(!['Voided','Refunded'].includes(sale.status),'This sale cannot change status.');
      const next=STATUSES.indexOf(status),current=STATUSES.indexOf(sale.status);
      check(next===current+1 || isManagerRole(member.role),'Advance one status at a time.');
      check(status!=='Closed' || sale.paid===netTotal(sale),'Collect the outstanding balance before closing.');
      if(STATUSES.indexOf(status)>=1&&await first("SELECT id FROM work_items WHERE order_id=? AND status<>'Cancelled' LIMIT 1",sale.id))check(sale.job_status==='Completed','Reception must approve finished work before the delivery status can advance.');
      const result=await db().batch([stmt('UPDATE orders SET status=?,version=version+1,updated_at=? WHERE id=? AND version=? RETURNING id',status,now(),sale.id,version),log(sale.branch,member,'sale.status',sale.id,status,true)]);
      check(result[0].results.length,'Sale changed. Refresh and try again.',409);
    } else if(action==='staff') {
      const staff=text(body.staff,100); const person=await first('SELECT * FROM members WHERE id=? AND active=1',staff);
      check(person&&canAccess({...person,branches:JSON.parse(person.branches)} as any,sale.branch,[{id:sale.branch}]),'Employee is not assigned to this branch.');
      const result=await db().batch([stmt('UPDATE orders SET staff=?,version=version+1,updated_at=? WHERE id=? AND version=? RETURNING id',staff,now(),sale.id,version),log(sale.branch,member,'sale.staff',sale.id,staff,true)]);
      check(result[0].results.length,'Sale changed. Refresh and try again.',409);
    } else if(action==='method') {
      manager(member); check(METHODS.includes(body.method),'Unknown payment method.');
      check(await first('SELECT id FROM payments WHERE id=? AND order_id=?',text(body.paymentId,100),sale.id),'Payment not found.');
      await db().batch([stmt('UPDATE payments SET method=? WHERE id=? AND order_id=?',body.method,body.paymentId,sale.id),log(sale.branch,member,'payment.method',sale.id,JSON.stringify({payment:body.paymentId,method:body.method}))]);
    } else check(false,'Unknown action.');
    return decode((await first('SELECT * FROM orders WHERE id=?',sale.id))!);
  }
  if(path[0]==='expenses') {
    const branch=text(body.branch,100); await branchAccess(member,branch);
    const amount=integer(body.amount,'Expense amount',1),description=text(body.description,1000),category=text(body.category,100),method=text(body.method,40); check(description&&category,'Enter a category and description.'); check(METHODS.includes(method),'Unknown payment method.');
    const id=text(body.id,100); check(/^[a-zA-Z0-9-]{16,100}$/.test(id),'Missing expense identifier.');
    const duplicate=await first('SELECT * FROM expenses WHERE id=?',id); if(duplicate) {await branchAccess(member,duplicate.branch);return duplicate;}
    await db().batch([stmt('INSERT INTO expenses (id,branch,category,description,amount,method,actor,created_at) VALUES (?,?,?,?,?,?,?,?)',id,branch,category,description,amount,method,member.user_id,now()),log(branch,member,'expense.created',id)]); return {id};
  }
  if(path[0]==='members') {
    admin(member);
    const existing=body.id?await first('SELECT * FROM members WHERE id=?',text(body.id,100)):null;
    check(!body.id||existing,'Staff account not found.',404);
    const name=text(body.name,100),email=text(existing?.email??body.email,200).toLowerCase(),role=canonicalRole(text(body.role,20)),branches=body.branches;
    const username=text(body.username??existing?.username,50).toLowerCase();
    check(name&&(username||(email&&!email.endsWith('@users.invalid')))&&(!email||/^[^\s@]+@[^\s@]+\.[^\s@]+$/.test(email)),'Enter a name and username.');
    const minimumUsernameLength=role==='admin'?3:1;
    check(!username||(username.length>=minimumUsernameLength&&/^[a-z0-9][a-z0-9._-]*$/.test(username)),
      `Use a username with ${minimumUsernameLength}–50 letters, numbers, dots, hyphens or underscores.`);
    check(ROLES.includes(role),'Invalid role.');
    const available=await branchList();
    check(Array.isArray(branches)&&new Set(branches).size===branches.length&&branches.every(b=>available.some(x=>x.id===b&&x.active===1)),'Invalid branch assignments.'); check(role==='admin'||branches.length>0,'Assign at least one branch.');
    const password=body.password??'';
    const minimum=minimumPasswordLength(role);
    const roleChangePassword=`Set a new password with at least ${minimum} characters when granting Admin access.`;
    check(typeof password==='string'&&password.length<=256,'Invalid password.');
    check(existing||password.length>=minimum,`Set an initial password with at least ${minimum} characters.`);
    check(!existing||role!=='admin'||existing.role==='admin'||password,roleChangePassword);
    check(!password||password.length>=minimum,`Use a password with at least ${minimum} characters.`);
    const permissions=body.permissions??JSON.parse(existing?.permissions??'{}');
    check(permissions&&typeof permissions==='object'&&!Array.isArray(permissions)&&Object.keys(permissions).every(k=>['refund','cancel'].includes(k))&&Object.values(permissions).every(v=>typeof v==='boolean'),'Invalid staff permissions.');
    const id=body.id?text(body.id,100):uuid(); check(id!=='owner','The initial owner cannot be changed.'); check(id!==member.id,'You cannot change your own access.');
    if(username)check(!await first('SELECT id FROM members WHERE username=? AND id<>?',username,id),'This username is already in use.',409);
    if(email)check(!await first('SELECT id FROM members WHERE lower(email)=? AND id<>?',email,id),'This email is already in use.',409);
    const grants=['tailor','accounting'].includes(role)?{}:permissions;
    const hash = password ? await runtime.hashPassword(password,role) : null;
    const operations = [
      stmt(`INSERT INTO members (id,user_id,email,username,name,role,branches,active,permissions)
        VALUES (?,?,?,?,?,?,?,?,?) ON CONFLICT(id) DO UPDATE SET
        user_id=COALESCE(excluded.user_id,members.user_id),username=excluded.username,name=excluded.name,
        role=excluded.role,branches=excluded.branches,active=excluded.active,permissions=excluded.permissions
        WHERE excluded.role<>'admin' OR members.role='admin' OR excluded.user_id IS NOT NULL`,
        id,hash?id:null,email||`${id}@users.invalid`,username||null,name,role,JSON.stringify(branches),body.active===0?0:1,JSON.stringify(grants)),
    ];
    if(hash)operations.push(
      stmt('INSERT INTO credentials(member_id,password_hash) VALUES (?,?) ON CONFLICT(member_id) DO UPDATE SET password_hash=excluded.password_hash',id,hash),
      stmt('DELETE FROM sessions WHERE member_id=?',id),
    );
    operations.push(log('',member,'staff.updated',id,JSON.stringify({username,email,role,branches,active:body.active,permissions:grants}),!hash));
    const [saved]=await db().batch(operations);
    check(saved.meta.changes===1,roleChangePassword);
    return {id};
  }
  if(path[0]==='prices') {
    admin(member); const product=source.find(p=>p.id===body.id); check(product,'Item not found.'); const price=integer(body.price,'Price');
    await db().batch([stmt('INSERT INTO prices (id,price,active) VALUES (?,?,?) ON CONFLICT(id) DO UPDATE SET price=excluded.price,active=excluded.active',product.id,price,body.active===0?0:1),log('',member,'catalogue.updated',product.id,JSON.stringify({price,active:body.active}))]);return {ok:true};
  }
  check(false,'Endpoint not found.',404);
}
async function api(request:Request,path:string[]) {
  try {
    const url=new URL(request.url);
    const publicPortal=path.length===1&&path[0]==='customer-portal';
    const member=publicPortal?null:await identity(request);
    if(request.method==='GET'&&member){
      if(path[0]==='analysis'&&path[1]==='export'){
        admin(member);
        const [start,end]=dateRange(url);
        const bytes=workbook(await analysisSheets(all,start,end));
        return new Response(Buffer.from(bytes),{headers:{
          'Content-Type':'application/vnd.openxmlformats-officedocument.spreadsheetml.sheet',
          'Content-Disposition':'attachment; filename="tailor-express-analysis.xlsx"',
          'Cache-Control':'private, no-store',
        }});
      }
      return Response.json(await read(member,path,url),{headers:{'Cache-Control':'no-store'}});
    }
    check(request.method==='POST','Method not allowed.',405);
    // Same-origin requests only, including behind the hosting proxy.
    const origin=request.headers.get('origin'); check(!origin || origin===new URL(request.url).origin,'Cross-origin write rejected.',403);
    check((request.headers.get('content-type')??'').includes('application/json'),'JSON required.',415);
    const raw=await request.text(); check(raw.length<=150_000,'Request too large.',413);
    const body=JSON.parse(raw); check(body&&typeof body==='object'&&!Array.isArray(body),'Invalid request.');
    return Response.json(publicPortal?await customerPortal(body):await write(member!,path,body),{headers:{'Cache-Control':'no-store'}});
  } catch(error:any) {
    const conflict=String(error.message).includes('UNIQUE constraint failed');
    const status=error.status??(error instanceof SyntaxError?400:conflict?409:500);
    if(status===500) console.error('POS request failed',error.message);
    return Response.json({error:status===500?'The request could not be saved. Refresh and try again.':conflict?'This record was already saved or changed. Refresh and try again.':error.message,...(error.code==='SHIFT_BLOCKED'?{code:error.code}:{})},{status,headers:{'Cache-Control':'no-store'}});
  }
}
async function document(request:Request,id:string) {
  try {
    const member=await identity(request);
    check(member.role!=='accounting','Accounting can view invoice and payment records.',403);
    if(request.method==='GET') {
      const doc=await first('SELECT * FROM attachments WHERE id=?',id); check(doc,'Document not found.',404); await branchAccess(member,doc.branch,true);
      if(member.role==='tailor'){check(doc.order_id,'This document is not assigned to you.',403);await tracking.job(member,doc.order_id);}
      const file=await runtime.bucket.get(doc.object_key); check(file,'File not found.',404);
      return new Response(file.body,{headers:{'Content-Type':doc.type,'Content-Disposition':`attachment; filename*=UTF-8''${encodeURIComponent(doc.name)}`,'X-Content-Type-Options':'nosniff','Cache-Control':'private, no-store'}});
    }
    check(request.method==='POST','Method not allowed.',405);
    tracking.office(member);
    const origin=request.headers.get('origin'); check(!origin||origin===new URL(request.url).origin,'Cross-origin write rejected.',403);
    const branch=new URL(request.url).searchParams.get('branch')??''; await branchAccess(member,branch);
    const type=request.headers.get('content-type')??''; check(['image/jpeg','image/png','image/webp','application/pdf'].includes(type),'Upload a PDF, JPG, PNG or WebP.');
    check(Number(request.headers.get('content-length')??0)<=5*1024*1024,'Maximum file size is 5 MB.',413);
    const bytes=await request.arrayBuffer(); check(bytes.byteLength>0&&bytes.byteLength<=5*1024*1024,'Maximum file size is 5 MB.',413);
    const docId=uuid(),key=`documents/${branch}/${docId}`,name=text(request.headers.get('x-file-name')?decodeURIComponent(request.headers.get('x-file-name')!):'document',150);
    await runtime.bucket.put(key,bytes);
    try {await stmt('INSERT INTO attachments (id,branch,order_id,name,type,object_key,created_at) VALUES (?,?,NULL,?,?,?,?)',docId,branch,name,type,key,now()).run();} catch(e) {await runtime.bucket.delete(key);throw e;}
    return Response.json({id:docId,name,type});
  } catch(e:any) {return Response.json({error:e.status?e.message:'Document operation failed.',...(e.code==='SHIFT_BLOCKED'?{code:e.code}:{})},{status:e.status??500});}
}

return {api,document};
}
