// Direct WASI regression: inspect the memory exported by the emitted module.
// The program's observable bytes, rejection behavior and published caps are unchanged.
"use strict";
const assert = require("node:assert/strict");
const fs = require("node:fs");
const { createHash } = require("node:crypto");
const os = require("node:os");
const path = require("node:path");
const { WASI } = require("node:wasi");
const { spawnSync } = require("node:child_process");
const nativeCompiler=process.argv[3] && path.resolve(process.argv[3]);
if (process.argv[2] === "--validate-module") {
  assert.ok(WebAssembly.validate(fs.readFileSync(process.argv[3])));
  process.exit(0);
}
const compiler = new WebAssembly.Module(fs.readFileSync(process.argv[2]));
const temp = fs.mkdtempSync(path.join(os.tmpdir(), "insi-wasm-memory-"));
function invoke(module, input, args=[]) {
  const base = path.join(temp,"guest");
  fs.writeFileSync(base + ".in", input);
  const stdin = fs.openSync(base + ".in", "r");
  const stdout = fs.openSync(base + ".out", "w");
  const stderr = fs.openSync(base + ".err", "w");
  try {
    const wasi = new WASI({
      version: "preview1", args, env: {}, stdin, stdout, stderr,
      returnOnExit: true,
    });
    const instance = new WebAssembly.Instance(module, wasi.getImportObject());
    const initial = instance.exports.memory.buffer.byteLength / 65536;
    const exit = wasi.start(instance);
    const pages = instance.exports.memory.buffer.byteLength / 65536;
    return { exit, initial, pages, output: fs.readFileSync(base + ".out"),
      error: fs.readFileSync(base + ".err") };
  } finally {
    fs.closeSync(stdin); fs.closeSync(stdout); fs.closeSync(stderr);
  }
}
// A controlled Preview 1 host verifies every I/O vector against the live
// memory, and models short reads/writes and EINTR. No network or OS I/O.
function invokePartial(module,input,options={}) {
  let instance, pos=0, reads=0, writes=0, exit=0, argCalls=0;
  const stdout=[],stderr=[], chunks=[1,17,1023,8191,4096];
  const stopped={};
  const argv=(options.argv||[]).map(x=>Buffer.from(x));
  const argBytes=argv.reduce((sum,x)=>sum+x.length+1,0);
  function io(iovs,count,nbytes) {
    assert.equal(count,1);
    const memory=instance.exports.memory.buffer;
    const view=new DataView(memory);
    assert.ok(iovs+8<=memory.byteLength && nbytes+4<=memory.byteLength);
    const start=view.getUint32(iovs,true),size=view.getUint32(iovs+4,true);
    assert.ok(size>0 && start+size<=memory.byteLength,
      "I/O vector outside committed memory: "+start+"+"+size);
    return {memory,view,start,size};
  }
  const imports={wasi_snapshot_preview1:{
    args_sizes_get(count,size) {
      argCalls++;
      const v=new DataView(instance.exports.memory.buffer);
      assert.ok(count+4<=v.byteLength && size+4<=v.byteLength);
      v.setUint32(count,options.argCount??argv.length,true);
      if(options.argFault==="sizes") return 29;
      v.setUint32(size,options.argSize??argBytes,true);
      return 0;
    },
    args_get(table,data) {
      argCalls++;
      const memory=instance.exports.memory.buffer, v=new DataView(memory);
      assert.ok(table+argv.length*4<=memory.byteLength && data+argBytes<=memory.byteLength);
      assert.ok(table+argv.length*8===data);
      let cursor=data;
      for(let i=0;i<argv.length;i++){
        const pointer=options.argFault==="pointer" && i===0?0:
          options.argFault==="end" && i===0?data+argBytes:
          options.argFault==="overlap" && i===1?data:cursor;
        v.setUint32(table+4*i,pointer,true);
        new Uint8Array(memory,cursor,argv[i].length).set(argv[i]);
        cursor+=argv[i].length;
        v.setUint8(cursor++,options.argFault==="nul"?65:0);
        if(options.argFault==="get") return 29;
      }
      return 0;
    },
    fd_read(fd,iovs,count,nbytes) {
      assert.equal(fd,0);
      const v=io(iovs,count,nbytes);
      reads++;
      if (reads%7===1) return 27;
      if (options.overreport && reads===2) {
        v.view.setUint32(nbytes,v.size+1,true);
        return 0;
      }
      const n=Math.min(input.length-pos,v.size,chunks[reads%chunks.length]);
      new Uint8Array(v.memory,v.start,n).set(input.subarray(pos,pos+n));
      pos+=n;
      v.view.setUint32(nbytes,n,true);
      return 0;
    },
    fd_write(fd,iovs,count,nbytes) {
      assert.ok(fd===1 || fd===2);
      const v=io(iovs,count,nbytes);
      writes++;
      if (writes%5===1) return 27;
      const n=Math.min(v.size,chunks[writes%chunks.length]);
      (fd===1?stdout:stderr).push(Buffer.from(new Uint8Array(v.memory,v.start,n)));
      v.view.setUint32(nbytes,n,true);
      return 0;
    },
    proc_exit(code) {exit=code;throw stopped;}
  }};
  instance=new WebAssembly.Instance(module,imports);
  const initial=instance.exports.memory.buffer.byteLength/65536;
  try { instance.exports._start(); }
  catch (e) {if (e!==stopped) throw e;}
  return {exit,initial,pages:instance.exports.memory.buffer.byteLength/65536,
    output:Buffer.concat(stdout),error:Buffer.concat(stderr),reads,writes,argCalls};
}
function compile(src) {
  const r = invoke(compiler, Buffer.from(src));
  assert.equal(r.exit, 0, r.error.toString());
  return new WebAssembly.Module(r.output);
}
function fixture(name) {
  return fs.readFileSync(path.join(__dirname,"wasm-host-fixtures",name+".insi"),"utf8");
}
function check(name, src, input, output, pages, initial=1) {
  const r = invoke(compile(src), input);
  assert.equal(r.exit, 0, name + ": " + r.error);
  assert.equal(r.initial, initial, name + " initial pages");
  assert.equal(r.pages, pages, name + " high-water pages");
  assert.deepEqual(r.output, output, name + " output");
  assert.equal(r.error.length, 0, name);
  console.log("PASS", name, "pages", pages);
}
function refuse(name, src, input, pages, message, initial=1) {
  const r = invoke(compile(src), input);
  assert.equal(r.initial, initial, name);
  assert.equal(r.exit, 2, name);
  assert.equal(r.pages, pages, name);
  assert.equal(r.output.length, 0, name + " withheld output");
  if (message !== undefined) assert.equal(r.error.toString(), message, name);
  console.log("PASS", name, "refused at", pages, "pages");
}
// Replay immutable independent data through fresh guest instances in this
// one external engine process. All source construction and result-frame
// checking run as InsiLang; the host supplies actual process outcomes.
function replayOracle() {
  const generator=compile(fs.readFileSync(path.join(__dirname,"wasm-arithmetic-source.insi")));
  const verifier=compile(fs.readFileSync(path.join(__dirname,"wasm-oracle-result.insi")));
  const records=name=>fs.readFileSync(path.join(__dirname,"wasm-oracle-fixtures",name+".tsv"),"utf8")
    .trimEnd().split("\n").map(row=>row.split("\t"));
  const decode=s=>s==="-"?Buffer.alloc(0):Buffer.from(s,"base64");
  function verify(status,out,err,actual) {
    assert.equal(actual.exit,status);
    assert.deepEqual(actual.output,out); assert.deepEqual(actual.error,err);
    const lengths=[out.length,actual.output.length,err.length,actual.error.length];
    assert.ok(lengths.every(n=>n<=255),"short oracle frame exceeds byte length");
    const frame=Buffer.concat([Buffer.from([status,actual.exit,...lengths]),out,actual.output,err,actual.error]);
    const result=invoke(verifier,frame);
    assert.equal(result.exit,0,result.error.toString());
    assert.equal(result.output.length,0); assert.equal(result.error.length,0);
  }
  function native(src,input,status,out,err) {
    if (!nativeCompiler) return;
    const artifact=spawnSync(nativeCompiler,[],{input:Buffer.from(src),timeout:5000});
    assert.equal(artifact.status,0,artifact.stderr.toString());
    assert.equal(artifact.stderr.length,0);
    const executable=path.join(temp,"native");
    fs.writeFileSync(executable,artifact.stdout,{mode:0o700});
    const r=spawnSync(executable,[],{input,timeout:5000});
    verify(status,out,err,{exit:r.status,output:r.stdout,error:r.stderr});
  }
  function program(src,input,status,out,err) {
    verify(status,out,err,invoke(compile(src),input));
    native(src,input,status,out,err);
  }
  let cases=0, accepted=0, refused=0;
  for(const [args,status,out,err,sha] of records("arithmetic")){
    const generated=invoke(generator,Buffer.from(args));
    assert.equal(generated.exit,0,generated.error.toString());
    assert.equal(generated.error.length,0);
    assert.equal(createHash("sha256").update(generated.output).digest("hex"),sha);
    program(generated.output,Buffer.alloc(0),Number(status),decode(out),decode(err));
    cases++;
  }
  for(const [kind,src,input,status,out,err] of records("proofs")){
    assert.ok(kind==="proof" || kind==="computed");
    program(decode(src),decode(input),Number(status),decode(out),decode(err)); cases++;
  }
  for(const [src,input,status,ignored,err] of records("mutations")){
    assert.equal(input,"-"); assert.equal(ignored,"-");
    const source=decode(src), expected=Number(status), diagnostic=decode(err);
    const w=invoke(compiler,source);
    assert.equal(w.exit,expected); assert.deepEqual(w.error,diagnostic);
    if(expected===0){
      assert.ok(WebAssembly.validate(w.output)); accepted++;
    } else {
      verify(2,Buffer.alloc(0),diagnostic,w); refused++;
    }
    if(nativeCompiler){
      const n=spawnSync(nativeCompiler,[],{input:source,timeout:5000});
      assert.equal(n.status,expected); assert.deepEqual(n.stderr,diagnostic);
      if(expected===0) assert.deepEqual(n.stdout.subarray(0,4),Buffer.from([127,69,76,70]));
      else verify(2,Buffer.alloc(0),diagnostic,{exit:n.status,output:n.stdout,error:n.stderr});
    }
  }
  assert.equal(cases,2933); assert.equal(accepted,32); assert.equal(refused,224);
  console.log("PASS exact arithmetic/proof:",cases,"and deterministic parser mutations:",accepted,"accepted,",refused,"rejected;",nativeCompiler?"native + WASI":"WASI only");
}

function argvHostChecks() {
  const none=Buffer.alloc(0), countMode=Buffer.from([1]);
  const source=name=>fs.readFileSync(path.join(__dirname,"wasm-argv"+name+".insi"));
  const mod=compile(source(""));
  const imports=WebAssembly.Module.imports(mod).map(x=>x.name);
  assert.deepEqual(imports,["fd_read","fd_write","proc_exit","args_sizes_get","args_get"]);
  function expected(args,pages,includeZero=true){
    const fields=[Buffer.from(includeZero?[args.length,pages]:[args.length])];
    for(const text of args.slice(includeZero?0:1)){
      const bytes=Buffer.from(text), len=Buffer.alloc(2);
      len.writeUInt16LE(bytes.length); fields.push(len,bytes);
    }
    return Buffer.concat(fields);
  }
  for(const args of [[],["program"],["program","","hello","é世界"],["p","x".repeat(4096)]]){
    const real=invoke(mod,none,args);
    assert.equal(real.exit,0,real.error.toString());
    assert.equal(real.initial,1); assert.equal(real.pages,1);
    assert.deepEqual(real.output,expected(args,1));
    const controlled=invokePartial(mod,none,{argv:args});
    assert.equal(controlled.exit,0);assert.equal(controlled.argCalls,args.length?2:1);
    assert.deepEqual(controlled.output,real.output);
  }
  const max=Array(128).fill("x".repeat(4096));
  const largest=invoke(mod,countMode,max);
  assert.equal(largest.exit,0);assert.equal(largest.initial,1);assert.equal(largest.pages,9);
  assert.deepEqual(largest.output,Buffer.from([128,9]));
  const controlledMax=invokePartial(mod,countMode,{argv:max});
  assert.equal(controlledMax.exit,0);assert.equal(controlledMax.pages,9);
  assert.deepEqual(controlledMax.output,largest.output);
  const isolated=compile(source("-isolate"));
  const input=Buffer.alloc(65536,90);
  const output=Buffer.alloc(1048576); Buffer.from([128,90,73,63,120,33,70]).copy(output); output[1048575]=255;
  for(const r of [invoke(isolated,input,max),invokePartial(isolated,input,{argv:max})]){
    assert.equal(r.exit,0,r.error.toString());assert.equal(r.initial,1);assert.equal(r.pages,41);
    assert.deepEqual(r.output,output);assert.equal(r.error.length,0);
  }
  for(const args of [Array(129).fill(""),["p","x".repeat(4097)]]){
    const r=invoke(mod,none,args);assert.equal(r.exit,2);assert.equal(r.output.length,0);
  }
  const refusal=compile(source("-refuse"));
  for(let mode=0;mode<6;mode++){
    const r=invoke(refusal,Buffer.from([mode]),["p"]);
    assert.equal(r.exit,2);assert.equal(r.output.length,0);assert.equal(r.error.length,0);
  }
  const bad=[{argv:["p"],argCount:129},{argv:["p"],argSize:524417},
    {argv:["p"],argSize:0},{argv:["p"],argSize:1},{argv:[],argSize:1},{argv:["p"],argFault:"sizes"},
    {argv:["p"],argFault:"get"},{argv:["p"],argFault:"pointer"},{argv:["p"],argFault:"end"},
    {argv:["p","q"],argFault:"overlap"},{argv:["p"],argFault:"nul"},{argv:[Buffer.from([112,0,113])]}];
  for(const options of bad){
    const r=invokePartial(mod,none,options);
    assert.equal(r.exit,2,JSON.stringify(options));assert.equal(r.output.length,0);assert.equal(r.reads,0);
  }
  const noUseBytes=invoke(compiler,Buffer.from('fn main(n)\n    let argc=7\n    let arglenx=8\n    copy8(0,"argchr(0,0)") // arglen(0)\n'));
  assert.equal(noUseBytes.exit,0);
  assert.equal(createHash("sha256").update(noUseBytes.output).digest("hex"),
    "9bd940a5f1893194545dfc4b49934f096a6f7236db0098d63bcb8b5fc90f27aa");
  const noUse=new WebAssembly.Module(noUseBytes.output);
  assert.deepEqual(WebAssembly.Module.imports(noUse).map(x=>x.name),imports.slice(0,3));
  function checkMaximum(module,max){
    const wasi=new WASI({version:"preview1",args:[],env:{},returnOnExit:true});
    const memory=new WebAssembly.Instance(module,wasi.getImportObject()).exports.memory;
    assert.equal(memory.buffer.byteLength,65536); assert.equal(memory.grow(max-1),1);
    assert.throws(()=>memory.grow(1),RangeError);
  }
  checkMaximum(noUse,33);checkMaximum(mod,41);
  const parity=compile(source("-native-parity"));
  const userArgs=["","hello","é世界","x".repeat(4096)];
  const w=invoke(parity,none,["p",...userArgs]);
  assert.equal(w.exit,0);assert.deepEqual(w.output,expected(["p",...userArgs],0,false));
  if(nativeCompiler && process.arch==="x64"){
    const binary=spawnSync(nativeCompiler,[],{input:source("-native-parity"),timeout:5000});
    assert.equal(binary.status,0,binary.stderr.toString());
    const exec=path.join(temp,"argv-native");fs.writeFileSync(exec,binary.stdout,{mode:0o700});
    const n=spawnSync(exec,userArgs,{input:none,timeout:5000});
    assert.equal(n.status,w.exit);assert.deepEqual(n.stdout,w.output);assert.deepEqual(n.stderr,w.error);
  } else {
    console.log("NOT TESTED HERE: native argv parity (requires Linux x64 compiler).");
  }
  console.log("PASS WASI argv: actual Preview1 and controlled host, exact argument bytes, count/length caps, malformed pointers and errno, 1/9/41 pages and unchanged unused 33-page cap.");
}

// The checked formatter worker is a guest. This independent host
// supplies argv/stdin and verifies actual bytes, status and memory.
function formatterWorkerChecks() {
  const tools=path.join(__dirname,"../tools");
  const read=name=>fs.readFileSync(path.join(tools,name+".insi"));
  const source=read("format");
  const projected=invoke(compile(read("project-wasm")),source);
  assert.equal(projected.exit,0,projected.error.toString());
  const standalone=compile(source);
  const worker=compile(Buffer.concat([projected.output,read("format-worker")]));
  function workerRun(mode,input){
    return invoke(worker,input,["insi-format",mode]);
  }
  function parity(input,complete=false){
    const want=invoke(standalone,input);
    const preview=workerRun("--stdout",input);
    const check=workerRun("--check",input);
    assert.equal(preview.exit,want.exit);assert.deepEqual(preview.output,want.output);
    assert.deepEqual(preview.error,want.error);assert.equal(check.exit,want.exit);
    assert.deepEqual(check.error,want.error);
    if(want.exit===0){
      assert.deepEqual(check.output,Buffer.from([input.equals(want.output)?0:1]));
      assert.deepEqual(workerRun("--check",want.output).output,Buffer.from([0]));
      assert.deepEqual(workerRun("--stdout",want.output).output,want.output);
      if(complete){
        const before=invoke(compiler,input),after=invoke(compiler,want.output);
        assert.equal(before.exit,0,before.error.toString());assert.equal(after.exit,0,after.error.toString());
        assert.deepEqual(before.output,after.output);
      }
    } else {
      assert.equal(want.exit,2);assert.equal(check.output.length,0);
    }
    return {want,preview,check};
  }
  const tiny=parity(Buffer.from('fn main( n )\r\n    let s="a  // b"  // preserved\r\n    0'),true);
  assert.equal(tiny.want.pages,1);assert.equal(tiny.preview.pages,1);assert.equal(tiny.check.pages,1);
  assert.equal(tiny.check.initial,1);
  parity(Buffer.from('module values\r\n// é😀  \r\nexport fn pair( a:int,b:int ) -> int\r\n    a+b'));
  parity(Buffer.from('module sample\nexport enum Result[T,E]\n    ok(T)\n    err(E)\nspecialize Result[models.Pair[int,bool],models.Point]\n'));
  const names=["language","bool","payload","match","nested-nominal","try-result","borrowed-arena","provenance-arena","call-provenance","local-move-observe","local-move-branches","local-move-matches","local-move-nested","local-move-scoped-branches"];
  for(const name of names) parity(fs.readFileSync(path.join(__dirname,name+".insi")),true);
  const max=Buffer.concat([Buffer.from("//"),Buffer.alloc(65533,120)]);
  const wide=parity(max);assert.equal(wide.want.output.length,65536);
  assert.ok(wide.check.pages<=wide.preview.pages);
  parity(wide.want.output);parity(Buffer.concat([max,Buffer.from("x")]));
  parity(Buffer.alloc(0));
  for(const bad of ['fn main(n)\n  1\n','fn main(n)\n    "unterminated\n','fn main(n)\n    1;\n','// bad\0\n','fn main(n)\n    1\r']) parity(Buffer.from(bad));
  for(const args of [[],["fmt"],["fmt","--help"],["fmt","--checkx"],["fmt","--check","extra"],["fmt",""]]){
    const r=invoke(worker,Buffer.alloc(0),args);
    assert.equal(r.exit,2);assert.equal(r.output.length,0);
    assert.equal(r.error.toString(),"Expected --check or --stdout.\n");
  }
  console.log("PASS WASI pure formatter argv worker: exact bytes and compiled parity, check/refusal frames, and one-page small input.");
}

try {
  const none = Buffer.alloc(0);
  check("scalar-no-output", fixture("scalar-no-output"), none, none, 1);
  check("small-output", fixture("small-output"), none, Buffer.from("A"), 1);
  check("literal-copy", fixture("literal-copy"), none, Buffer.from("InsiLang"), 1);
  const full = Buffer.alloc(1048576);
  check("zero-filled-output", fixture("zero-filled-output"), none, full, 17);
  full[0] = 65; full[full.length - 1] = 255;
  check("sparse-full-output", fixture("sparse-full-output"), none, full, 17);
  const input = Buffer.alloc(65536, 83);
  check("input-ceiling-and-literal", fixture("input-ceiling-and-literal"), input, Buffer.from("S!"), 2);
  refuse("input-over-ceiling", fixture("input-over-ceiling"), Buffer.alloc(65537), 2, "");
  check("dynamic-scratch-and-zero-fill", fixture("dynamic-scratch-and-zero-fill"), Buffer.from([1]), Buffer.from([77,0]), 27);
  check("fixed-scratch-and-vector", fixture("fixed-scratch-and-vector"), none, Buffer.from([73,6]), 27);
  check("arena-exact-ceiling", fixture("arena-exact-ceiling"), none, Buffer.from([63]), 33);
  refuse("arena-over-ceiling", fixture("arena-over-ceiling"), none, 33, "");
  refuse("output-over-ceiling", fixture("output-over-ceiling"), none, 1, "");
  refuse("write-over-ceiling", fixture("write-over-ceiling"), none, 1, "");
  refuse("scratch-over-ceiling", fixture("scratch-over-ceiling"), Buffer.from([1]), 1, "");
  refuse("error-pool-and-withheld-output", fixture("error-pool-and-withheld-output"), none, 1, "refused\n");
  // Literal/input/output regions pack together after the small I/O header.
  const copied = compile(fixture("packed-io"));
  for (const size of [0,1,32750,65518,65519,65520,65536,65537]) {
    const data=Buffer.alloc(size,0x5a);
    const r=invokePartial(copied,data);
    assert.equal(r.initial,1);
    if (size<=65536) {
      assert.equal(r.exit,0);
      assert.deepEqual(r.output,Buffer.concat([data,Buffer.from("!")]));
      assert.equal(r.error.length,0);
      const expectedPages=Math.max(1,Math.ceil((17+size+size+1)/65536),
        Math.ceil((17+size+1)/65536));
      assert.equal(r.pages,expectedPages,"partial I/O boundary "+size);
    } else {
      assert.equal(r.exit,2);
      assert.equal(r.output.length,0);
    }
    assert.ok(r.reads>=2);
  }
  const overreported=invokePartial(copied,none,{overreport:true});
  assert.equal(overreported.exit,2);
  assert.equal(overreported.output.length,0);
  const boundaryGenerator=compile(fixture("boundary-source"));
  function boundary(selector,sha) {
    const generated=invoke(boundaryGenerator,Buffer.from([selector]));
    assert.equal(generated.exit,0);
    assert.equal(generated.error.length,0);
    assert.equal(createHash("sha256").update(generated.output).digest("hex"),sha);
    return generated.output.toString("utf8");
  }
  const largeLiteral="Z".repeat(96);
  const many=boundary(0,"a2f254f7cb480291de7349b3cc252ca5172cb45f4f5f30803c3d3586b3dce24d");
  const largeInput=Buffer.alloc(65536,0x41);
  check("large-literal-and-input-regions",many,largeInput,
    Buffer.concat([Buffer.from(largeLiteral),largeInput]),3);
  const largePartial=invokePartial(compile(many),largeInput);
  assert.equal(largePartial.exit,0);
  assert.deepEqual(largePartial.output,Buffer.concat([Buffer.from(largeLiteral),largeInput]));
  assert.equal(largePartial.pages,3);
  console.log("PASS packed I/O: short transfer, EINTR, false count, page boundaries and literal integrity");
  // The compact prefix must reserve user declarations plus all optional kernels.
  const max=boundary(1,"30f5a66021b2705e93c9154518d840f57efc55b8af61ced277b7f9e2ea3e89da");
  check("maximum-declarations-and-all-kernels", max, none, Buffer.from([70,33]), 1);
  const small = compile(fixture("scalar-no-output"));
  assert.equal(WebAssembly.Module.customSections(small,"InsiLang").length,1);
  assert.ok(WebAssembly.Module.customSections(small,"InsiLang")[0].byteLength <= 5);
  assert.equal(WebAssembly.Module.customSections(compile(max),"InsiLang")[0].byteLength,0);
  const over = invoke(compiler, Buffer.from(max+"fn extra(n)\r\n    n\r\n"));
  assert.equal(over.exit,2);
  assert.equal(over.output.length,0);
  assert.match(over.error.toString(),/^Insi E7 at byte /);
  console.log("PASS compact prefix, CRLF, all optional kernels, declaration overflow");
  console.log("PASS: demand growth preserves all portable region bounds and zero-filled output.");
  argvHostChecks();
  formatterWorkerChecks();
  replayOracle();
} finally {
  fs.rmSync(temp, {recursive:true, force:true});
}
