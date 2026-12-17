export const BRANCHES = [
  {id:'aventura',name:'Aventura',code:'AV'},
  {id:'avenues',name:'Avenues',code:'AN'},
  {id:'dasma',name:'Dasma',code:'DA'}, {id:'hessa',name:'Hessa Al Mubarak',code:'HM'},
  {id:'home',name:'Home Service',code:'HS'}, {id:'mishref',name:'Mishref',code:'MI'},
  {id:'promenade',name:'Promenade Mall',code:'PM'}, {id:'qurtoba',name:'Qurtoba',code:'QU'},
  {id:'yarmouk',name:'Yarmouk',code:'YA'}, {id:'zahra',name:'Zahra Complex',code:'ZC'},
];
export const METHODS = ['Cash', 'K-NET', 'Upay', 'Visa / Mastercard', 'Bank transfer'];
export const STATUSES = ['Ongoing','Prepared','Packed','Out for Delivery','Delivered','Closed'];
export const JOB_STATUSES = ['Pending','In Progress','On Hold','Awaiting Review','Completed'];
export const CANCELLATION_REASONS=['Customer request','Duplicate invoice','Incorrect services','Unable to complete','Other'];
export function canOperate(member:{role:string;permissions?:any},permission:string) {
  return member.role==='admin'||(['manager','supervisor','reception','cashier'].includes(member.role)&&member.permissions?.[permission]===true);
}
export function canReview(member:{role:string}) {return ['admin','reception','cashier'].includes(member.role);}
// Allocate invoice discounts in integer fils. Work credit excludes delivery/extra charges.
export function lineValues(order:any):number[] {
  const lines=typeof order.lines==='string'?JSON.parse(order.lines):order.lines;
  const gross=lines.map((l:any)=>integer(l.price*l.qty,'Service value'));
  const subtotal=gross.reduce((n:number,v:number)=>n+v,0),discount=integer(order.discount??0,'Discount');
  if(!subtotal)return gross;
  const net=subtotal-discount,values=gross.map((v:number)=>Number(BigInt(v)*BigInt(net)/BigInt(subtotal)));
  let left=net-values.reduce((n:number,v:number)=>n+v,0);
  const ranked=gross.map((v:number,i:number)=>({i,remainder:Number(BigInt(v)*BigInt(net)%BigInt(subtotal))})).sort((a:{remainder:number;i:number},b:{remainder:number;i:number})=>b.remainder-a.remainder||a.i-b.i);
  for(const {i}of ranked){if(left--<=0)break;values[i]++;}return values;
}
export function netTotal(order:any) {return ['Voided','Refunded'].includes(order.status)?0:Math.max(0,order.total-(order.refunded_total??0));}
export const ROLES = ['admin','manager','supervisor','reception','tailor','accounting'];
export function minimumPasswordLength(role:string) {return role==='tailor'?4:12;}
export function canonicalRole(role:string) {return role==='cashier'?'reception':role;}
export function isManagerRole(role:string) {return ['admin','manager','supervisor'].includes(canonicalRole(role));}
export const COUPONS = [{id:'dar-usha',name:'Dar Usha',percent:15}, {id:'family',name:'Family and Friends',percent:20}];
export function check(condition: unknown, message: string, status=400): asserts condition {
  if (!condition) throw Object.assign(new Error(message), {status});
}
export function integer(value: unknown, name: string, min=0, max=100_000_000): number {
  check(typeof value==='number' && Number.isSafeInteger(value) && value>=min && value<=max, `${name} is invalid.`); return value;
}
export function text(value: unknown, max=1000): string {
  check(value===undefined || value===null || typeof value==='string','Invalid text.');
  const result=String(value??'').trim(); check(result.length<=max,`Text exceeds ${max} characters.`); return result;
}
export function canAccess(member: {role:string; branches:string[];active?:number}, branch:string, branches: ReadonlyArray<Record<string,unknown>>=BRANCHES) {
  return member.active!==0 && branches.some(b=>b.id===branch) && (member.role==='admin' || member.branches.includes(branch));
}
function tailoringDetails(value: any, fields: {id:string; label:string}[]) {
  check(value && typeof value === 'object' && !Array.isArray(value), 'Invalid tailoring details.');
  const source = value.measurements ?? {};
  check(source && typeof source === 'object' && !Array.isArray(source), 'Invalid measurements.');
  check(Object.keys(source).every(id => fields.some(field => field.id === id)), 'Unknown measurement.');

  const measurements: Record<string, string> = {};
  const notes: string[] = [];
  for (const {id,label} of fields) {
    const inches = text(source[id], 8);
    if (!inches) continue;
    check(/^(?:[0-9]{1,3}(?:\.[0-9]{1,4})?|\.[0-9]{1,4})$/.test(inches) && Number(inches) > 0,
      label + ' must be a positive measurement in inches.');
    measurements[id] = String(Number(inches));
    notes.push(label + ': ' + measurements[id] + '"');
  }

  const sleeveStyle = text(value.sleeveStyle, 80);
  const penPocket = text(value.penPocket, 3);
  check(['', 'yes', 'no'].includes(penPocket), 'Choose a valid pen pocket option.');
  check(value.customerAgreed == null || typeof value.customerAgreed === 'boolean', 'Invalid measurement confirmation.');
  const customerAgreed = value.customerAgreed === true;
  const instructions = text(value.instructions);
  if (sleeveStyle) notes.push('Sleeve style: ' + sleeveStyle);
  if (penPocket) notes.push('Pen pocket: ' + (penPocket === 'yes' ? 'Yes' : 'No'));
  if (customerAgreed) notes.push('Customer agreed to the measurements');
  if (instructions) notes.push(instructions);
  return {tailoring:{measurements,sleeveStyle,penPocket,customerAgreed,instructions},note:notes.join('\n')};
}

export function calculate(input: any, catalogue: any[], isManager: boolean, coupons=COUPONS) {
  check(Array.isArray(input.lines) && input.lines.length>0 && input.lines.length<=200,'Add at least one item (maximum 200 lines).');
  const lines=input.lines.map((line:any)=>{
    const product=catalogue.find(p=>p.id===line.id && p.active!==0); check(product,'An item is no longer available.');
    const qty=integer(line.qty,'Quantity',1,999); const price=integer(line.price,'Price');
    check(price===product.price || product.price===0 || isManager,'Only a manager can change a fixed price.',403);
    const saleLine = {id:product.id,name:product.name,category:product.category,qty,price,
      ...(product.nameAr ? {nameAr:product.nameAr} : {})};
    if (line.tailoring == null) return {...saleLine,note:text(line.note)};
    check(Array.isArray(product.measurementFields), 'Measurements are unavailable for this service.');
    const details = tailoringDetails(line.tailoring,product.measurementFields);
    const measurementFields = product.measurementFields.filter((field: {id:string}) =>
      Object.hasOwn(details.tailoring.measurements,field.id));
    return {...saleLine,...details,...(measurementFields.length ? {measurementFields} : {})};
  });
  const subtotal=lines.reduce((a:number,l:any)=>a+l.qty*l.price,0); integer(subtotal,'Subtotal');
  const coupon=coupons.find(c=>c.id===input.coupon); check(!input.coupon || coupon,'Unknown coupon.');
  const discount=coupon ? Math.round(subtotal*coupon.percent/100) : integer(input.discount??0,'Discount');
  check(discount<=subtotal,'Discount exceeds subtotal.');
  check(discount===0 || Boolean(coupon) || isManager,'Only a manager can apply a manual discount.',403);
  const extra=integer(input.extra??0,'Extra charge'); check(extra===0 || isManager,'Only a manager can add an extra charge.',403);
  const total=integer(subtotal-discount+extra,'Total'); return {lines,subtotal,discount,extra,total};
}
export function kuwaitDay(date=new Date()) {return new Intl.DateTimeFormat('en-CA',{timeZone:'Asia/Kuwait',year:'numeric',month:'2-digit',day:'2-digit'}).format(date);}
