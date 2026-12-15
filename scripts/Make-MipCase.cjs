// Local allocation workload from the first 15 seconds. No memory contents, names or addresses.
const fs=require('node:fs'),assert=require('node:assert/strict'),d=process.argv[2];
const {tid,rows}=require(d+'/worker-spans.json'),events=[];
async function run(){
const lines=require('node:readline').createInterface({input:fs.createReadStream(d+'/handoff.csv'),crlfDelay:Infinity});
let n=0,ok=false;
for await(const line of lines){
 if(line.startsWith('us,'))continue;
 if(line.includes(',complete,')){const v=line.split(',');assert.equal(n,+v[5]);assert.equal(+v[6],0);ok=true;continue}
 assert(!ok);n++;
 if(!/,(mip|miplock|retire),/.test(line))continue;
 const [t,frame,id,cy,k,bytes,key,cost]=line.split(',');
 events.push({t:+t,id:+id,k,bytes:+bytes,key:+key,cost:+cost});
}
assert(ok);
events.sort((a,b)=>a.t-b.t||a.key-b.key||Number(a.k==='retire')-Number(b.k==='retire'));
const live=new Map(),allocs=[],sequence=[];let memory=0,peak=0;
for(const x of events){
 if(x.k==='miplock')continue;
 if(x.k==='mip'){
   assert(!live.has(x.key));live.set(x.key,x);memory+=x.bytes;peak=Math.max(peak,memory);allocs.push(x);
 }else{
   const prev=live.get(x.key);assert.equal(prev?.bytes,x.bytes);live.delete(x.key);memory-=x.bytes;prev.lifetime=x.t-prev.t;
 }
 sequence.push(x);
}
assert(allocs.length>0);
console.log({tid,requests:allocs.length,peakBytes:peak,pending:live.size});
const report=[];
for(const row of rows){
 const span=events.filter(x=>x.id===tid&&x.t>=row.lo&&x.t<=row.hi);
 const requests=span.filter(x=>x.k==='mip'),locks=span.filter(x=>x.k==='miplock');
 const sum=(a,k)=>a.reduce((s,x)=>s+x[k],0);
 const sizes=new Map();
 for(const x of requests){let item=sizes.get(x.bytes)??{bytes:x.bytes,n:0,us:0};item.n++;item.us+=x.cost;sizes.set(x.bytes,item)}
 report.push({frame:row.frame,start:row.lo,frameUs:row.us,gap:row.gap,allocUs:sum(requests,'cost'),lockUs:sum(locks,'cost'),n:requests.length,bytes:sum(requests,'bytes'),maxUs:requests.reduce((a,x)=>Math.max(a,x.cost),0),sizes:[...sizes.values()].sort((a,b)=>b.us-a.us)});
}
report.sort((a,b)=>b.allocUs-a.allocUs);
console.table(report.slice(0,7).map(({sizes,...x})=>x));
for(const r of report.slice(0,3))console.log(r.frame,r.sizes.slice(0,5));
fs.writeFileSync(d+'/mip-report.json',JSON.stringify(report));
const target=report.filter(x=>x.start>=8e6&&x.start<8.9e6)[0];
assert(target && target.allocUs>0,'no matching allocation burst');
const begin=target.start-5000000,end=target.start+target.gap+5000000;
assert(begin>0&&end<15e6);
const selected=new Set(allocs.filter(x=>x.t<=end&&(x.t>=begin||x.lifetime===undefined||x.t+x.lifetime>=begin)).map(x=>x.key));
const workload=sequence.filter(x=>selected.has(x.key)&&x.t<=end).map(x=>[x.t-begin,x.k==='mip'?1:0,x.key,x.bytes,Number(x.k==='mip'&&x.id===tid&&x.t>=target.start&&x.t<=target.start+target.gap)].join(' '));
fs.writeFileSync(d+'/mip-workload.dat',workload.join('\n')+'\n');
}
run().catch(e=>{console.error(e);process.exitCode=1});
