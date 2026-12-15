// Offline join. Choose the recurring recording thread by timing, never a hard-coded TID.
const fs=require('node:fs'),assert=require('node:assert/strict'),d=process.argv[2];
const frames=require(d+'/handoff-frames.json');
const modules=new Map();
if(fs.existsSync(d+'/cpu-clock.txt'))for(const line of fs.readFileSync(d+'/cpu-clock.txt','utf8').split(/\r?\n/)){
 const [tag,key,kind,base,size,stamp,...name]=line.split(' ');
 if(tag==='module')modules.set(+key,{kind,name:name.join(' ')});
}
async function main(){
const log=require('node:readline').createInterface({input:fs.createReadStream(d+'/handoff.csv'),crlfDelay:Infinity});
const threads=new Map(),resets=[],samples=[];
let count=0,done=false;
for await(const line of log){
 const [t,n,id,cy,k,a,b,c]=line.split(',');
 if(k==='kind')continue;
 if(k==='complete'){assert.equal(+a,count);assert.equal(+b,0);done=true;continue}
 assert(!done);count++;
 if(k==='sample'){
 const mod=Math.floor(+b/2**32),rva=+b%2**32;
 const m=modules.get(mod);assert(m||mod===65535,'unmatched CPU profile');
 samples.push({t:+t,id:+a,kind:m?.kind??'?',name:m?.name??'unknown',rva,caller:+c});continue;
 }
 if(!['wait','sleep','closed','reset'].includes(k))continue;
 let x={t:+t,id:+id,cy:+cy,k,a:+a,b:+b};
 if(!threads.has(x.id))threads.set(x.id,[]);
 threads.get(x.id).push(x);if(k==='reset')resets.push(x);
}
assert(done);
resets.sort((x,y)=>x.t-y.t);
let counts=new Map(),selected=[],i=0;
for(const f of frames){
 if(f.firstCall===null)continue;
 const first=f.lo+f.firstCall;
 while(i<resets.length&&resets[i].t<=first)i++;
 const last=resets[i-1];if(!last||first-last.t>500)continue;
 counts.set(last.id,(counts.get(last.id)||0)+1);selected.push({f,first,last});
}
const [tid,hits]=[...counts].sort((x,y)=>y[1]-x[1])[0];
assert(hits>frames.length*.8,'ambiguous worker');
const m=threads.get(tid).sort((a,b)=>a.t-b.t),rows=[];
let j=0;
for(const {f,first,last} of selected){
 if(last.id!==tid)continue;
 while(j<m.length&&m[j]!==last)j++;
 const w=m[j-1];if(!w||w.k!=='wait'||first-w.t>500)continue;
 let p=j-2;while(p>=0&&m[p].k!=='closed')p--;
 if(p<0||m[p].t<first-100000)continue;
 const lo=m[p].t,hi=w.t-w.a;
 if(hi<lo)continue;
 const waits=m.slice(p+1,j-1).filter(x=>x.k==='wait'||x.k==='sleep').reduce((n,x)=>n+x.a,0);
 rows.push({frame:f.frame,us:f.us,lo,hi,lead:f.firstCall,gap:hi-lo,waits,cycles:w.cy-m[p].cy,tail:w.a,lag:first-w.t,samples:samples.filter(x=>x.id===tid&&x.t>=lo&&x.t<=hi)});
}
const slow=rows.filter(x=>x.us>35000),fast=rows.filter(x=>x.us<25000);
console.log({tid,hits,frames:frames.length,matched:rows.length,allSlow:frames.filter(f=>f.us>35000).length,samples:samples.length});
for(const a of [fast,slow]){
 const med=k=>a.map(r=>r[k]).sort((a,b)=>a-b)[a.length>>1];
 console.log(a.length,['us','lead','gap','waits','cycles','tail','lag'].map(med));
}
console.table(slow.map(({samples,...x})=>({...x,n:samples.length})));
fs.writeFileSync(d+'/worker-spans.json',JSON.stringify({tid,rows}));
}
main().catch(e=>{console.error(e);process.exitCode=1});
