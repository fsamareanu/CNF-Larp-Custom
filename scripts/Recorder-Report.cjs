// Stream a recorder CSV in timestamp order. All interval arithmetic is in us.
// Only app-level events on the thread returning from Present explain wall time.
// Other threads' coincident work is a lead, never added to title wait time.
const fs = require("node:fs");
const readline = require("node:readline");
const path = require("node:path");
const assert = require("node:assert/strict");
const phases = ("Lock Plan Blocked Sweep Begin AskOnce Steps Preludes Flush Snapshots PiecesSend TextureSend " +
  "SmallSend CardBefore Execute After Sync Queue Join Most Land Release Present Signal Wait FrameWait " +
  "TexMips TexDrain TexDue TexLinger SmallTake SmallTiles SmallCopies SmallPaint SmallScatter SmallRest " +
  "TakeOwned TakeHeap MipsTrim MipsRemake").split(" ");
const timed = new Set("call wait sleep drain relay submitlock cap reflex bind closed compile blob".split(" "));
function coverage(spans, lo, hi) {
  const sums = {};
  let cursor = lo;
  // Prefer the innermost measured span where events overlap.
  const edges = new Set([lo,hi]);
  for (const s of spans) {
    edges.add(Math.max(lo,s.start));
    edges.add(Math.min(hi,s.end));
  }
  for (const t of [...edges].sort((a,b)=>a-b)) {
    if (t <= cursor || t > hi) continue;
    const hit = spans.filter(s=>s.start<=cursor && s.end>=t)
      .sort((a,b)=>(a.end-a.start)-(b.end-b.start))[0];
    const name = hit?.kind ?? "unknown";
    sums[name] = (sums[name]||0)+t-cursor;
    cursor = t;
  }
  return sums;
}

function frame(prev, ret, events) {
  const lo=prev.us, hi=ret.us;
  const spans=[], stages={}, peaks={}, samples={}, jobs=[], wakes=[];
  const work={};
  const add=(key,us)=>{ work[key]=(work[key]||0)+us; };
  const stackHits={};
  let lists=0, draws=0, dispatches=0, mipBytes=0, allocUs=0, hits=0, firstPresent;
  for(const e of events) {
    const {us,kind,tid,a,b,c}=e;
    if (tid===ret.tid && prev.tid===tid) {
      // The dxgi event precedes Present. Its payload is the preceding pacing time.
      if(kind==="dxgi") {
        spans.push({kind:"dxgi",start:us,end:hi});
        spans.push({kind:"pacing",start:us-a,end:us});
      }
      if(kind==="present") firstPresent??=us;
      if(timed.has(kind)) spans.push({kind,start:us-a,end:us});
      if(kind==="wait") wakes.push({handle:b,waitUs:a,signal:e.signal});
      if(kind==="mip") spans.push({kind,start:us-c,end:us});
      if(kind==="mipsowner") spans.push({kind,start:us-a-b,end:us});
    }
    if(kind==="stack"){
      const key=a+"/"+BigInt(b).toString(16).padStart(16,"0")+"/"+c.toString(16);
      stackHits[key]=(stackHits[key]||0)+1;
    }
    if(kind==="heaplock"){add("heapWait",a);add("heapHeld",b);}
    if(kind==="publish"){add("release",a);add("afterUnlock",b);}
    if(kind==="pick"){add("selection",a);add("resolution",b);}
    if(kind==="mipsowner"){add("mipWait",a);add("mipHeld",b);}
    if(["landing","storage","read","unpack","compile","blob","relay","submitlock","bind"].includes(kind))add(kind,a);
    if(kind==="phase") {
      const key=phases[b]||String(b);
      stages[key]=(stages[key]||0)+c/1000;
    }
    if(kind==="finished") jobs.push({tid,ticket:b,run:a,queue:c});
    if(kind==="execute") lists+=a;
    if(kind==="commands"){ draws+=b; dispatches+=c; }
    if(kind==="mip"){ mipBytes+=a; allocUs+=c; }
    if(kind==="ready") hits++;
    if(kind==="sample") {
      const id=a+"/"+Math.floor(b/4294967296)+":"+(b>>>0).toString(16)+"/"+c.toString(16);
      samples[id]=(samples[id]||0)+1;
    }
    if(timed.has(kind)||["storage","unpack","read","landing","finished","pso"].includes(kind)) {
      if(!(kind in peaks) || peaks[kind].us<a) peaks[kind]={tid,us:a};
    }
  }
  return {frame:ret.frame,lo,hi,us:hi-lo,title:ret.tid,beforePresent:firstPresent==null?null:firstPresent-lo,
    titleUs:coverage(spans,lo,hi),lists,draws,dispatches,mipBytes,allocUs,hits,stages,peaks,jobs,wakes,
    workerTotalsUs:work,topCallers:Object.entries(stackHits).sort((a,b)=>b[1]-a[1]).slice(0,10),
    topSamples:Object.entries(samples).sort((a,b)=>b[1]-a[1]).slice(0,10)};
}

function report(rows) {
  const healthy=rows.filter(x=>x.us<=25000);
  const totals={},segments=[],outliers=[],pairs=[];
  let sustained=0;
  for(const [i,x] of rows.entries()) {
    const prev=rows[i-1];
    const pair=!!prev && x.us+prev.us>90000;
    if(pair) pairs.push([prev.frame,x.frame,prev.us+x.us]);
    sustained=x.us>25000?sustained+1:0;
    if(!pair && x.us<=35000 && sustained<3 && !(rows[i+1] && rows[i+1].us+x.us>90000))continue;
    const near=healthy.filter(y=>Math.abs(y.hi-x.hi)<=5e6);
    const distance=y=>["lists","draws","dispatches"].reduce((s,k)=>s+Math.abs(y[k]-x[k])/Math.max(1,x[k]),0);
    const peer=near.sort((a,b)=>distance(a)-distance(b))[0];
    const excess={};
    if(peer && distance(peer)<=0.5) {
      for(const [k,v] of Object.entries(x.titleUs)) {
        excess[k]=Math.max(0,v-(peer.titleUs[k]||0));
        if(x.us>35000) totals[k]=(totals[k]||0)+excess[k];
      }
    }
    outliers.push({...x,peer:Object.keys(excess).length?{frame:peer.frame,us:peer.us,lists:peer.lists,draws:peer.draws,dispatches:peer.dispatches,titleUs:peer.titleUs,stages:peer.stages,workerTotalsUs:peer.workerTotalsUs}:null,excess});
    const last=segments.at(-1);
    if(last && last[1]>=x.lo-5e6) last[1]=x.hi+5e6;
    else segments.push([Math.max(0,x.lo-5e6),x.hi+5e6]);
  }
  return {slow:rows.filter(x=>x.us>35000).length,pairs,segments,rankedExcessUs:Object.entries(totals).sort((a,b)=>b[1]-a[1]),outliers};
}
// Replay only lifetimes visible in the capture. Include allocations already
// live at the start of the requested window, and never invent a release.
function workload(events, target) {
  const lo=target.lo-5e6, hi=target.hi+5e6;
  const live=new Map(), lines=[];
  let began=false, marked=0;
  for(const e of events) {
    if(e.us>hi) break;
    if(!began && e.us>=lo) {
      for(const [key,len] of live) lines.push([0,1,key,len,0]);
      began=true;
    }
    if(e.kind==="mip") live.set(e.b,e.a);
    else if(!live.delete(e.b)) continue;
    const hit=+(e.kind==="mip" && e.us>target.lo && e.us<=target.hi);
    if(began) lines.push([e.us-lo,+(e.kind==="mip"),e.b,e.a,hit]);
    marked+=hit;
  }
  return marked ? lines.map(row=>row.join(" ")).join("\n")+"\n" : null;
}

async function analyze(file) {
  const dir=path.dirname(file);
  const input=readline.createInterface({input:fs.createReadStream(file),crlfDelay:Infinity});
  let footer, count=0, header=false, max=0, last=0, pending=[], current=[], prev;
  const rows=[], kinds={}, mips=[], signals=new Map();
  function accept(e) {
    assert(e.us>=last,"late event beyond reorder window");
    last=e.us;
    if(e.kind==="ask") signals.delete(e.a);
    if(e.kind==="set") signals.set(e.a,{tid:e.tid,us:e.us});
    if(e.kind==="wait"){
      const s=signals.get(e.b);
      if(s && s.us>=e.us-e.a) e.signal=s;
      signals.delete(e.b);
    }
    if(e.kind==="mip" || e.kind==="retire") mips.push(e);
    if(e.kind==="returned"){
      if(prev) rows.push(frame(prev,e,current));
      current=[];
      prev=e;
    }else if(prev && e.kind!=="thread") current.push(e);
  }
  function flush(until) {
    pending.sort((a,b)=>a.us-b.us);
    let i=0;
    while(i<pending.length && pending[i].us<=until) accept(pending[i++]);
    pending=pending.slice(i);
  }
  for await(const line of input) {
    if(!header){assert.equal(line,"us,frame,tid,cycles,kind,a,b,c");header=true;continue;}
    assert(!footer,"trailing data");
    const v=line.split(",");
    assert(v.length===8 && v.every((s,i)=>i===4?/^[a-z]+$/.test(s):/^\d+$/.test(s)),"invalid row");
    const [us,f,tid,,kind,a,b,c]=v;
    if(kind==="complete"){footer=v;continue;}
    count++;
    kinds[kind]=(kinds[kind]||0)+1;
    // Keep 64-bit PSO identifiers and packed stack words lossless in the CSV.
    const key=["compile","blob","pso","stack"].includes(kind);
    pending.push({us:+us,frame:+f,tid:+tid,kind,a:+a,b:key?b:+b,c:+c});
    max=Math.max(max,+us);
    if(count%32768===0) flush(max-500000);
  }
  assert(footer && +footer[5]===count,"missing footer or truncated trace");
  assert.equal(+footer[6],0,"overflow, do not score");
  flush(Infinity);
  assert(rows.length,"no Present returns");
  const steady=rows.filter(x=>x.lo>=3000000 && x.hi<=140000000);
  const result=report(steady);
  const summary={events:count,mask:+footer[7],kinds,firstUs:rows[0].lo,lastUs:rows.at(-1).hi,
    frames:steady.length,slow:result.slow,pairs:result.pairs,rankedExcessUs:result.rankedExcessUs};
  const target=result.outliers.filter(x=>x.us>35000 && x.lo>=5e6 && x.hi+5e6<=last && x.us<=1e6)
    .sort((a,b)=>b.allocUs-a.allocUs)[0];
  const data=target && workload(mips,target);
  if(data){
    summary.mipFrame=target.frame;
    fs.writeFileSync(path.join(dir,"spike-mips.dat"),data);
  }
  fs.writeFileSync(path.join(dir,"recorder-report.json"),JSON.stringify({...summary,...result},null,2));
  console.log(summary);
}
if(process.argv[2]==="test"){
  assert.deepEqual(coverage([{start:0,end:9,kind:"call"},{start:3,end:7,kind:"wait"}],1,10),
    {call:4,wait:4,unknown:1});
  const rows=[20,48,46,22].map((n,i)=>({us:n*1000,lo:i*1e5,hi:i*1e5+n*1000,
    frame:i,lists:1,draws:2,dispatches:0,titleUs:{unknown:n*1000}}));
  const timedFrame=frame({us:1,tid:5},{us:100,tid:5},[{us:80,tid:5,kind:"dxgi",a:2}]);
  assert.deepEqual(timedFrame.titleUs,{unknown:77,pacing:2,dxgi:20});
  const r=report(rows);
  assert.equal(r.slow,2);
  assert.equal(r.pairs.length,1);
  assert.equal(r.segments.length,1);
  assert.equal(workload([{us:5000001,kind:"mip",a:64,b:1}],{lo:5e6,hi:6e6}),"5000001 1 1 64 1\n");
  console.log("Overlap, frame pairs, merged windows and replay passed.");
}else analyze(process.argv[2]).catch(e=>{console.error(e);process.exitCode=1;});
