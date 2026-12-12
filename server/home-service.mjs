import {check,integer,text} from '../lib/domain.ts';

export function createHomeServicePricing({url=process.env.HOME_SERVICE_BOOKING_URL||'https://tailor-express-booking.onrender.com',production=false,fetcher=fetch}={}) {
  const origin=new URL(url);
  check(origin.protocol==='https:'||(!production&&origin.protocol==='http:'&&['localhost','127.0.0.1'].includes(origin.hostname)),'Home Service booking URL must use HTTPS.');
  check(!origin.username&&!origin.password&&!origin.search&&!origin.hash&&origin.pathname==='/','Use the Home Service booking app origin URL.');
  async function prices(){
    try{
      const response=await fetcher(new URL('/api/area-prices',origin),{redirect:'error',signal:AbortSignal.timeout(8000),headers:{Accept:'application/json'}});
      check(response.ok,'Home Service booking prices are unavailable. Try again shortly.',503);
      const raw=await response.text();check(raw.length<=250000,'Home Service price response is too large.',502);
      const rows=JSON.parse(raw);check(Array.isArray(rows)&&rows.length<=2000,'Home Service price list is invalid.',502);
      const areas=[],seen=new Set();
      for(const row of rows){
        if(!row||row.active===false||row.active===0||String(row.active).toLowerCase()==='false')continue;
        const name=typeof row.areaEn==='string'?row.areaEn.trim():'';
        const price=String(row.price??'').match(/^(\d+)(?:\.(\d{1,3}))?$/);
        if(!name||name.length>150||!price)continue;
        const fee=Number(price[1])*1000+Number((price[2]||'').padEnd(3,'0'));
        if(!Number.isSafeInteger(fee)||fee>100000000)continue;
        check(!seen.has(name.toLowerCase()),'Home Service price list contains duplicate areas.',502);
        seen.add(name.toLowerCase());areas.push({name,fee});
      }
      check(areas.length,'Booking has no active Home Service areas.',503);
      return {areas:areas.sort((a,b)=>a.name.localeCompare(b.name))};
    }catch(error){if(error.status)throw error;throw Object.assign(new Error('Cannot load Home Service booking prices. Try again shortly.'),{status:503});}
  }
  async function quote(input){
    check(input&&typeof input==='object'&&!Array.isArray(input),'Select a Home Service area.');
    const areaName=text(input.areaName,150),fee=integer(input.fee,'Home Service fee');
    const area=(await prices()).areas.find(row=>row.name===areaName);
    check(area,'Select an active Home Service area.');
    check(area.fee===fee,'The Home Service price changed. Select the area again to review the current fee.',409);
    return {areaName:area.name,fee:area.fee,source:'booking'};
  }
  return {prices,quote};
}
