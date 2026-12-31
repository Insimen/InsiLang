// Stable topological ordering oracle: deterministic graphs, no project data.
"use strict";
const assert=require("node:assert/strict");
const {spawnSync}=require("node:child_process");
const planner=process.argv[2];
assert.ok(planner);
let rng=0x1328bad7;
function next() {
  rng=(Math.imul(rng,1664525)+1013904223)>>>0;
  return rng>>>8;
}
function run(src) {
  const result=spawnSync(planner,[],{input:Buffer.from(src),timeout:5000});
  assert.equal(result.signal,null);
  return result;
}
function shuffle(values) {
  for(let i=values.length-1;i>0;i--) {
    const j=next()%(i+1); [values[i],values[j]]=[values[j],values[i]];
  }
  return values;
}
function source(names,deps) {
  return names.map((name,i)=>{
    const body=name==="app"?"fn main(n)":"export fn value(n)";
    const nl=i%2?"\r\n":"\n";
    return ["// module header","module "+name,
      ...deps.get(name).map(dep=>"use "+dep+" // explicit dependency"),body,"    n"].join(nl);
  }).join("\n");
}
for(let t=0;t<128;t++) {
  const count=1+next()%15;
  const vars=Array.from({length:count},(_,i)=>"m"+i);
  const deps=new Map();
  // Construct a DAG by permitting edges only to earlier vertices, then
  // independently permute the manifest order.
  for(let i=0;i<count;i++) deps.set(vars[i],vars.slice(0,i).filter(()=>next()%3===0));
  deps.set("app",vars.filter(()=>next()%2===0));
  const names=[...shuffle(vars.slice()),"app"], done=new Set(), expected=[];
  while(done.size<names.length) {
    const i=names.findIndex(name=>!done.has(name) &&
      (name!=="app" || done.size===names.length-1) &&
      deps.get(name).every(dep=>done.has(dep)));
    assert.ok(i>=0);
    done.add(names[i]);expected.push(i);
  }
  const result=run(source(names,deps));
  assert.equal(result.status,0,result.stderr.toString());
  assert.equal(result.stdout.toString(),expected.join("\n")+"\n");
  assert.equal(result.stderr.length,0);
}
function refuse(src,code) {
  const result=run(src);
  assert.equal(result.status,2,src);
  assert.equal(result.stdout.length,0,src);
  assert.match(result.stderr.toString(),new RegExp("^MOD "+code+" [0-9]+\\n$"));
}
const app="\nmodule app\nfn main(n)\n    n";
refuse("module a\nuse b\nmodule b\nuse a"+app,41);
refuse("module a\nuse missing"+app,21);
refuse("module a\nuse a"+app,21);
refuse("module a\nuse app"+app,21);
refuse("module a\nmodule b\nuse a\nuse a"+app,21);
refuse("module a\nmodule a"+app,20);
refuse("module a",23);
refuse(Array.from({length:16},(_,i)=>"module m"+i).join("\n")+app,20);
refuse("module a\nuse "+app,10);
console.log("PASS: 128 deterministic DAGs and nine graph rejection cases");
