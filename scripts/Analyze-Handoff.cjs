// Read immutable records after export. All spans and intersections use microseconds.
const fs = require("node:fs");
const path = require("node:path");
const assert = require("node:assert/strict");

function parse(text) {
  const lines = text.trim().split(/\r?\n/);
  assert.equal(lines.shift(), "us,frame,tid,cycles,kind,a,b,c");
  const footer = lines.pop().split(",");
  assert.equal(footer[4], "complete", "incomplete export");
  assert.equal(+footer[5], lines.length, "truncated export");
  assert.equal(+footer[6], 0, "recorder overflow");
  // These rows carry full-width hashes or packed offsets unused in this report.
  return lines.filter(line => !/,(stack|blob|pso|compile|request),/.test(line)).map(line => {
    const [us,frame,tid,cycles,kind,a,b,c] = line.split(",");
    const r = {us:+us, frame:+frame, tid:+tid, cycles:+cycles, kind, a:+a,b:+b,c:+c};
    for (const [k,v] of Object.entries(r)) if (k!=="kind") assert(Number.isSafeInteger(v) && v>=0, line);
    return r;
  }).sort((x,y) => x.us-y.us);
}
function union(spans, lo, hi) {
  let cursor=lo, n=0;
  for(const [x,y] of spans.sort((a,b)=>a[0]-b[0])) {
    n+=Math.max(0,Math.min(hi,y)-Math.max(cursor,x));
    cursor=Math.max(cursor,y);
  }
  return n;
}
function summary(events) {
  const returns=events.filter(e=>e.kind==="returned");
  const frames=[], allWaits=events.filter(e=>["wait","sleep","call","drain"].includes(e.kind));
  const asks=new Map(), begins=new Map();
  const records=[];
  for(const e of events) {
    if(e.kind==="ask") asks.set(e.a,e);
    if(e.kind==="set" && asks.has(e.a)) asks.get(e.a).signal=e;
    if(e.kind==="wait") {
      const ask=asks.get(e.b);
      if(ask && ask.signal && ask.signal.us>=e.us-e.a) {
        e.fence={lag:ask.b-ask.c,signalUs:ask.signal.us,returnDelay:e.us-ask.signal.us,relayUs:ask.signal.b};
        asks.delete(e.b);
      }
    }
    if(e.kind==="reset") begins.set(e.tid,e);
    if(e.kind==="closed"){
      const start=begins.get(e.tid);
      if(start)records.push({tid:e.tid,start:start.us,end:e.us,wall:e.us-start.us,cycles:e.cycles-start.cycles,close:e.a});
      begins.delete(e.tid);
    }
  }
  let i=0;
  for(let k=1;k<returns.length;k++) {
    const prev=returns[k-1], ret=returns[k], lo=prev.us, hi=ret.us;
    if(hi<3000000 || hi>=14500000)continue;
    while(i<events.length && events[i].us<=lo)i++;
    const slice=[];
    while(i<events.length && events[i].us<=hi)slice.push(events[i++]);
    const same=slice.filter(e=>e.tid===ret.tid);
    const title=same.find(e=>e.kind==="present");
    const dxgi=same.find(e=>e.kind==="dxgi");
    if(!title||!dxgi||prev.tid!==ret.tid)throw Error("unmatched present "+ret.frame);
    const waits=allWaits.filter(e=>e.tid===ret.tid && e.us>lo && e.us-e.a<title.us);
    const waited=union(waits.map(e=>[e.us-e.a,e.us]),lo,title.us);
    const runs=records.filter(r=>r.end>lo && r.start<title.us);
    const calls=same.filter(e=>e.kind==="execute" && e.us<title.us);
    const jobs=slice.filter(e=>e.kind==="finished");
    const max=(xs,key)=>xs.length?Math.max(...xs.map(e=>e[key])):null;
    const slow=runs.slice().sort((a,b)=>b.wall-a.wall)[0];
    const row={frame:ret.frame,tid:ret.tid,lo,hi,us:hi-lo,before:title.us-lo,inside:hi-title.us,dxgi:hi-dxgi.us,
      timedWaitAndCalls:waited,unexplained:title.us-lo-waited,cyclesBefore:title.cycles-prev.cycles,
      firstCall:calls.length?calls[0].us-lo:null,lastCall:calls.length?calls.at(-1).us-lo:null,
      lists:calls.map(e=>e.a),longestRun:slow,maxWorker:max(jobs,"a"),maxQueue:max(jobs,"c"),
      workers:new Set(runs.map(r=>r.tid)).size,waits:waits.map(e=>({kind:e.kind,end:e.us-lo,us:e.a,key:e.b,fence:e.fence})),
      workerActivity:runs.filter(r=>r.wall>=2000),queueDepth:max(slice.filter(e=>e.kind==="queued"),"b")};
    frames.push(row);
  }
  return frames;
}
if(process.argv[2]==="test"){
  assert.equal(union([[2,12],[10,20],[30,40]],5,35),20);
  const header="us,frame,tid,cycles,kind,a,b,c\n";
  assert.throws(()=>parse(header+"0,0,0,0,complete,1,0,0"));
  assert.throws(()=>parse(header+"0,0,0,0,complete,0,1,0"));
  const events=parse(header+[
    "3000000,1,1,20,returned,0,0,0","3001000,2,1,21,wait,2000,3,0",
    "3003000,2,1,30,call,2500,0,0","3004000,2,1,35,present,0,0,0",
    "3004100,2,1,39,dxgi,0,0,0","3004400,2,1,50,returned,0,0,0","0,0,0,0,complete,6,0,0"].join("\n"));
  const [x]=summary(events);
  assert.equal(x.timedWaitAndCalls,3000);
  assert.equal(x.unexplained,1000);
  assert.equal(x.dxgi,300);
  assert.throws(()=>summary(events.filter(e=>e.kind!=="present")));
  console.log("Overlap, clipping, truncation, overflow, present pairing and DXGI duration passed.");
} else {
  const dir=process.argv[2], events=parse(fs.readFileSync(path.join(dir,"handoff.csv"),"utf8"));
  const frames=summary(events);
  assert(frames.length>250 && frames[0].hi<3300000 && frames.at(-1).hi>14000000,"missing context");
  fs.writeFileSync(path.join(dir,"handoff-frames.json"),JSON.stringify(frames));
  const target=frames.filter(f=>f.hi>8250000 && f.hi<8500000).sort((a,b)=>b.us-a.us)[0];
  assert(target);
  console.log({records:events.length,frames:frames.length,slow:frames.filter(f=>f.us>35000).length});
  console.log(JSON.stringify(target));
}
