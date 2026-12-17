import {strToU8,zipSync} from 'fflate';
import {METHODS} from './domain.ts';
import type {Row} from './storage.ts';

type Query=(sql:string,...args:any[])=>Promise<Row[]>;
type Field=[label:string,key:string];
type Sheet={name:string; fields:Field[]; rows:Row[]};

export async function dailyReceipts(all:Query,start:string,end:string,branches:string[]) {
  const scope='branch IN ('+(branches.map(()=>'?').join(',')||'NULL')+')';
  const period=[start,end,...branches];
  const [sales,receipts,expenses]=await Promise.all([
    all(`SELECT COUNT(*) AS invoices,COALESCE(SUM(total-refunded_total),0) AS sales,COALESCE(SUM(total-refunded_total-paid),0) AS due
      FROM orders WHERE kind='sale' AND status NOT IN ('Voided','Refunded') AND created_at BETWEEN ? AND ? AND ${scope}`,...period),
    all(`SELECT method,SUM(MAX(amount,0)) AS received,SUM(MAX(-amount,0)) AS refunds FROM payments
      WHERE created_at BETWEEN ? AND ? AND ${scope} GROUP BY method`,...period),
    all(`SELECT method,SUM(amount) AS expenses FROM expenses
      WHERE created_at BETWEEN ? AND ? AND ${scope} GROUP BY method`,...period),
  ]);
  const methods=[...new Set([...METHODS,...receipts.map(row=>row.method),...expenses.map(row=>row.method)])];
  return {totals:sales[0],methods:methods.map(method=>{
    const {received=0,refunds=0}=receipts.find(row=>row.method===method)??{};
    const amount=expenses.find(row=>row.method===method)?.expenses??0;
    return {method,received,refunds,expenses:amount,expected:received-refunds-amount};
  })};
}

const popularSql=`WITH invoice_lines AS (
  SELECT j.value AS item,1 AS direction FROM orders o,json_each(o.lines) j
  WHERE o.kind='sale' AND o.document_type='invoice' AND o.created_at BETWEEN ? AND ?
  UNION ALL
  SELECT j.value,-1 FROM orders d JOIN orders o ON o.id=d.parent_order_id,json_each(d.lines) j
  WHERE d.document_type IN ('refund','cancellation') AND o.created_at BETWEEN ? AND ?
)
SELECT json_extract(item,'$.id') AS code,COALESCE(MAX(json_extract(item,'$.name')),'Service') AS name,
  SUM(direction*CAST(json_extract(item,'$.qty') AS INTEGER)) AS quantity,
  ROUND(SUM(direction*CAST(json_extract(item,'$.qty') AS INTEGER)*CAST(json_extract(item,'$.price') AS INTEGER))/1000.0,3) AS gross
FROM invoice_lines GROUP BY code HAVING quantity>0 ORDER BY quantity DESC,name`;

export function popularServices(all:Query,start:string,end:string,limit?:number){
  return all(popularSql+(limit?' LIMIT ?':''),start,end,start,end,...(limit?[limit]:[]));
}

export async function analysisSheets(all:Query,start:string,end:string):Promise<Sheet[]> {
  const period=[start,end];
  const [sales,payments,expenses,work,changes,deliveries,services,alerts]=await Promise.all([
    all(`SELECT o.bill,p.bill AS parent,b.name AS branch,o.created_at AS date,o.customer_name AS customer,
      o.cashier AS cashier,COALESCE(m.name,o.staff) AS staff,o.coupon,o.document_type AS type,o.status,
      o.subtotal/1000.0 AS subtotal,o.discount/1000.0 AS discount,o.total/1000.0 AS total,o.refunded_total/1000.0 AS refunded,o.paid/1000.0 AS paid
      FROM orders o LEFT JOIN orders p ON p.id=o.parent_order_id LEFT JOIN branches b ON b.id=o.branch
      LEFT JOIN members m ON m.id=o.staff WHERE o.created_at BETWEEN ? AND ? ORDER BY o.created_at,o.bill`,...period),
    all(`SELECT p.id,o.bill,b.name AS branch,p.created_at AS date,p.amount/1000.0 AS amount,
      p.method,p.reference,COALESCE(m.name,p.actor) AS staff FROM payments p JOIN orders o ON o.id=p.order_id
      LEFT JOIN branches b ON b.id=p.branch LEFT JOIN members m ON m.id=p.actor OR m.user_id=p.actor
      WHERE p.created_at BETWEEN ? AND ? ORDER BY p.created_at,p.id`,...period),
    all(`SELECT e.id,b.name AS branch,e.created_at AS date,e.amount/1000.0 AS amount,e.method,e.category,e.description,
      COALESCE(m.name,e.actor) AS staff FROM expenses e LEFT JOIN branches b ON b.id=e.branch
      LEFT JOIN members m ON m.id=e.actor OR m.user_id=e.actor WHERE e.created_at BETWEEN ? AND ? ORDER BY e.created_at,e.id`,...period),
    all(`SELECT o.bill,b.name AS branch,m.name AS tailor,c.created_at AS date,c.reason,c.quantity,c.amount/1000.0 AS value,
      json_extract(o.lines,'$['||c.line_index||'].name') AS service,COALESCE(a.name,w.approved_by) AS approved
      FROM work_credits c JOIN orders o ON o.id=c.order_id JOIN work_items w ON w.id=c.task_id
      LEFT JOIN branches b ON b.id=o.branch LEFT JOIN members m ON m.id=c.tailor_id LEFT JOIN members a ON a.id=w.approved_by
      WHERE c.created_at BETWEEN ? AND ? ORDER BY c.created_at,o.bill`,...period),
    all(`SELECT a.created_at AS date,COALESCE(b.name,a.branch) AS branch,COALESCE(m.name,a.actor) AS staff,
      a.action,COALESCE(o.bill,target.name,a.entity) AS record,a.detail
      FROM audit a LEFT JOIN orders o ON o.id=a.entity LEFT JOIN members target ON target.id=a.entity
      LEFT JOIN branches b ON b.id=a.branch LEFT JOIN members m ON m.id=a.actor OR m.user_id=a.actor
      WHERE a.created_at BETWEEN ? AND ? ORDER BY a.created_at,a.id`,...period),
    all(`SELECT o.bill,i.bill AS delivery_invoice,b.name AS branch,d.created_at AS date,d.updated_at AS updated,
      d.remote_id,d.remote_status,d.desired_status,d.sync_state,d.driver_name,d.eta_label,d.delivered_at,
      COALESCE(m.name,d.created_by) AS staff
      FROM customer_deliveries d JOIN orders o ON o.id=d.order_id LEFT JOIN orders i ON i.id=d.delivery_invoice_id
      LEFT JOIN branches b ON b.id=d.branch LEFT JOIN members m ON m.id=d.created_by
      WHERE (d.created_at BETWEEN ? AND ?) OR (d.updated_at BETWEEN ? AND ?) OR (d.delivered_at BETWEEN ? AND ?)
      ORDER BY d.created_at,d.id`,...period,...period,...period),
    popularServices(all,start,end),
    all(`SELECT n.created_at AS date,b.name AS branch,m.name AS staff,o.bill,n.type,n.title,n.message,n.read_at
      FROM notifications n JOIN orders o ON o.id=n.order_id JOIN members m ON m.id=n.member_id LEFT JOIN branches b ON b.id=n.branch
      WHERE n.created_at BETWEEN ? AND ? ORDER BY n.created_at,n.id`,...period),
  ]);
  return [
    {name:'Invoices',fields:[['Invoice','bill'],['Parent invoice','parent'],['Branch','branch'],['Date (UTC)','date'],['Customer','customer'],['Created by','cashier'],['Staff','staff'],['Discount code','coupon'],['Document type','type'],['Status','status'],['Subtotal KWD','subtotal'],['Discount KWD','discount'],['Total KWD','total'],['Refunded KWD','refunded'],['Paid KWD','paid']],rows:sales},
    {name:'Payments',fields:[['Payment ID','id'],['Invoice','bill'],['Branch','branch'],['Date (UTC)','date'],['Amount KWD','amount'],['Method','method'],['Reference','reference'],['Received by','staff']],rows:payments},
    {name:'Expenses',fields:[['Expense ID','id'],['Branch','branch'],['Date (UTC)','date'],['Amount KWD','amount'],['Method','method'],['Category','category'],['Description','description'],['Recorded by','staff']],rows:expenses},
    {name:'Staff work',fields:[['Invoice','bill'],['Branch','branch'],['Tailor','tailor'],['Date (UTC)','date'],['Reason','reason'],['Service','service'],['Quantity','quantity'],['Work credit KWD','value'],['Approved by','approved']],rows:work},
    {name:'User changes',fields:[['Date (UTC)','date'],['Branch','branch'],['User','staff'],['Action','action'],['Record','record'],['Details','detail']],rows:changes},
    {name:'Deliveries',fields:[['Main invoice','bill'],['Delivery invoice','delivery_invoice'],['Branch','branch'],['Created (UTC)','date'],['Updated (UTC)','updated'],['Storage ID','remote_id'],['Storage status','remote_status'],['POS status','desired_status'],['Sync state','sync_state'],['Driver','driver_name'],['ETA','eta_label'],['Delivered (UTC)','delivered_at'],['Created by','staff']],rows:deliveries},
    {name:'Top services',fields:[['Item code','code'],['Service or item','name'],['Net units','quantity'],['Line value KWD before discounts','gross']],rows:services},
    {name:'Alert history',fields:[['Date (UTC)','date'],['Branch','branch'],['Recipient','staff'],['Invoice','bill'],['Type','type'],['Title','title'],['Message','message'],['Read (UTC)','read_at']],rows:alerts},
  ];
}

const xmlHeader='<?xml version="1.0" encoding="UTF-8" standalone="yes"?>';
const sheetNs='http://schemas.openxmlformats.org/spreadsheetml/2006/main';
const docRel='http://schemas.openxmlformats.org/officeDocument/2006/relationships';
const packageRel='http://schemas.openxmlformats.org/package/2006/relationships';
const xml=(value:any)=>String(value??'').replace(/[\u0000-\u0008\u000B\u000C\u000E-\u001F\uFFFE\uFFFF]/g,'')
  .replaceAll('&','&amp;').replaceAll('<','&lt;').replaceAll('>','&gt;').replaceAll('"','&quot;');

export function workbook(sheets:Sheet[]) {
  const files:Record<string,Uint8Array>={};
  const add=(name:string,source:string)=>{files[name]=strToU8(xmlHeader+source);};
  const refs=sheets.map((s,i)=>({id:i+1,name:s.name,target:'worksheets/sheet'+(i+1)+'.xml'}));
  add('[Content_Types].xml','<Types xmlns="http://schemas.openxmlformats.org/package/2006/content-types">'+
    '<Default Extension="rels" ContentType="application/vnd.openxmlformats-package.relationships+xml"/><Default Extension="xml" ContentType="application/xml"/>'+
    '<Override PartName="/xl/workbook.xml" ContentType="application/vnd.openxmlformats-officedocument.spreadsheetml.sheet.main+xml"/>'+
    refs.map(r=>'<Override PartName="/xl/'+r.target+'" ContentType="application/vnd.openxmlformats-officedocument.spreadsheetml.worksheet+xml"/>').join('')+'</Types>');
  add('_rels/.rels','<Relationships xmlns="'+packageRel+'"><Relationship Id="rId1" Type="'+docRel+'/officeDocument" Target="xl/workbook.xml"/></Relationships>');
  add('xl/workbook.xml','<workbook xmlns="'+sheetNs+'" xmlns:r="'+docRel+'"><bookViews><workbookView/></bookViews><sheets>'+
    refs.map(r=>'<sheet name="'+xml(r.name)+'" sheetId="'+r.id+'" r:id="rId'+r.id+'"/>').join('')+'</sheets></workbook>');
  add('xl/_rels/workbook.xml.rels','<Relationships xmlns="'+packageRel+'">'+
    refs.map(r=>'<Relationship Id="rId'+r.id+'" Type="'+docRel+'/worksheet" Target="'+r.target+'"/>').join('')+'</Relationships>');
  for(const [i,sheet] of sheets.entries()){
    const values=[sheet.fields.map(([title])=>title),...sheet.rows.map(row=>sheet.fields.map(([,key])=>row[key]))];
    const body=values.map((row,j)=>'<row r="'+(j+1)+'">'+row.map(value=>typeof value==='number'&&Number.isFinite(value)
      ? '<c><v>'+value+'</v></c>' : '<c t="inlineStr"><is><t xml:space="preserve">'+xml(String(value??'').slice(0,32767))+'</t></is></c>').join('')+'</row>').join('');
    add('xl/'+refs[i].target,'<worksheet xmlns="'+sheetNs+'"><sheetViews><sheetView workbookViewId="0"><pane ySplit="1" topLeftCell="A2" activePane="bottomLeft" state="frozen"/></sheetView></sheetViews><sheetData>'+body+'</sheetData><autoFilter ref="A1:'+String.fromCharCode(64+sheet.fields.length)+values.length+'"/></worksheet>');
  }
  return zipSync(files);
}
