// Direct WASI regression: inspect the memory exported by the emitted module.
// The program's observable bytes, rejection behavior and published caps are unchanged.
"use strict";
const assert = require("node:assert/strict");
const fs = require("node:fs");
const os = require("node:os");
const path = require("node:path");
const { WASI } = require("node:wasi");
const { spawnSync } = require("node:child_process");
const nativeCompiler = process.argv[3] && path.resolve(process.argv[3]);
const compiler = new WebAssembly.Module(fs.readFileSync(process.argv[2]));
const temp = fs.mkdtempSync(path.join(os.tmpdir(), "insi-wasm-memory-"));
let serial = 0;
function invoke(module, input) {
  const base = path.join(temp, String(serial++));
  fs.writeFileSync(base + ".in", input);
  const stdin = fs.openSync(base + ".in", "r");
  const stdout = fs.openSync(base + ".out", "w");
  const stderr = fs.openSync(base + ".err", "w");
  try {
    const wasi = new WASI({
      version: "preview1", args: [], env: {}, stdin, stdout, stderr,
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
  let instance, pos=0, reads=0, writes=0, exit=0;
  const stdout=[],stderr=[], chunks=[1,17,1023,8191,4096];
  const stopped={};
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
    output:Buffer.concat(stdout),error:Buffer.concat(stderr),reads,writes};
}
function compile(src) {
  const r = invoke(compiler, Buffer.from(src));
  assert.equal(r.exit, 0, r.error.toString());
  return new WebAssembly.Module(r.output);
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
try {
  const none = Buffer.alloc(0);
  check("scalar-no-output", "fn main(n)\n    0\n", none, none, 1);
  check("small-output", "fn main(n)\n    let a=send(0,65)\n    1\n", none, Buffer.from("A"), 1);
  check("literal-copy", 'fn main(n)\n    copy8(0,"InsiLang")\n', none, Buffer.from("InsiLang"), 1);
  const full = Buffer.alloc(1048576);
  check("zero-filled-output", "fn main(n)\n    1048576\n", none, full, 17);
  full[0] = 65; full[full.length - 1] = 255;
  check("sparse-full-output", "fn main(n)\n    let a=send(1048575,255)\n    let b=send(0,65)\n    1048576\n", none, full, 17);
  const input = Buffer.alloc(65536, 83);
  check("input-ceiling-and-literal", 'fn main(n)\n    let a=send(0,read(n-1))\n    copy8(1,"!")\n', input, Buffer.from("S!"), 2);
  refuse("input-over-ceiling", "fn main(n)\n    1\n", Buffer.alloc(65537), 2, "");
  check("dynamic-scratch-and-zero-fill", "fn main(n)\n    let i=65534+read(0)\n    let a=put(i,77)\n    let b=send(0,get(i))\n    let c=send(1,get(i-1))\n    2\n", Buffer.from([1]), Buffer.from([77,0]), 27);
  check("fixed-scratch-and-vector", "fn main(n)\n    let a=put(65535,73)\n    let v=[4,5,6]\n    let b=send(0,get(65535))\n    let c=send(1,at(v,2))\n    2\n", none, Buffer.from([73,6]), 27);
  const arena = "fn large(n)\n    let a=for i in 0..256\n        i\n    at(a,255)\nfn small(n)\n    let a=for i in 0..64\n        i\n    at(a,63)\nfn fill(n)\n    for i in 0..191 with r=0\n        r+large(i)\n";
  check("arena-exact-ceiling", arena + "fn main(n)\n    let x=fill(n)\n    let y=small(n)\n    let a=send(0,y)\n    1\n", none, Buffer.from([63]), 33);
  refuse("arena-over-ceiling", arena + "fn main(n)\n    let x=fill(n)\n    let y=small(n)\n    let z=small(n)\n    0\n", none, 33, "");
  refuse("output-over-ceiling", "fn main(n)\n    1048577\n", none, 1, "");
  refuse("write-over-ceiling", "fn main(n)\n    let a=send(1048576,65)\n    1\n", none, 1, "");
  refuse("scratch-over-ceiling", "fn main(n)\n    let a=put(read(0)+65535,10)\n    1\n", Buffer.from([1]), 1, "");
  refuse("error-pool-and-withheld-output", 'fn main(n)\n    let a=send(0,65)\n    fail "refused"\n', none, 1, "refused\n");
  // Literal/input/output regions pack together after the small I/O header.
  const copied = compile('fn main(n)\n    copy8(copy8(0,bytes(0,n)),"!")\n');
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
  const largeLiteral="Z".repeat(96);
  const many=Array.from({length:400},(_,i)=>
    "fn p"+i+"(n)\n    copy8(0,\""+largeLiteral+"\")\n").join("")+
    "fn main(n)\n    let x=p399(n)\n    copy8(x,bytes(0,n))\n";
  const largeInput=Buffer.alloc(65536,0x41);
  check("large-literal-and-input-regions",many,largeInput,
    Buffer.concat([Buffer.from(largeLiteral),largeInput]),3);
  const largePartial=invokePartial(compile(many),largeInput);
  assert.equal(largePartial.exit,0);
  assert.deepEqual(largePartial.output,Buffer.concat([Buffer.from(largeLiteral),largeInput]));
  assert.equal(largePartial.pages,3);
  console.log("PASS packed I/O: short transfer, EINTR, false count, page boundaries and literal integrity");
  // Independent exact-integer oracle. The left value passes through a user
  // call; the right is alternately a literal, a parenthesized expression,
  // a variable, and another user call. A run must either produce the exact
  // result or exit through the bounded error path without releasing output.
  const min = -(1n<<63n), maxInt = (1n<<63n)-1n;
  const divisors = [0n,1n,-1n,2n,-2n,3n,7n,31n,256n,2147483647n,maxInt,min];
  function nativeCheck(src, input, expected, label) {
    if (!nativeCompiler) return;
    const native = spawnSync(nativeCompiler,[],{input:Buffer.from(src),timeout:5000});
    assert.equal(native.status,0,label+" native compiler: "+native.stderr);
    const file=path.join(temp,"native");
    fs.writeFileSync(file,native.stdout,{mode:0o700});
    const result=spawnSync(file,[],{input,timeout:5000});
    assert.equal(result.status,expected.exit,label+" native exit: "+result.stderr);
    assert.deepEqual(result.stdout,expected.output,label+" native stdout");
    assert.deepEqual(result.stderr,expected.error,label+" native stderr");
  }
  let arithmeticCases = 0;
  function arithmeticCase(left, right, op, form) {
    const b = right.toString();
    const rhs = form===0 ? b : form===1 ? "(" + b + ")" :
      form===2 ? "id(" + b + ")" : "x";
    let expected = null;
    if (op==="*" || op==="+" || op==="-" || right!==0n) {
      const value = op==="*" ? left*right : op==="+" ? left+right :
        op==="-" ? left-right : op==="/" ? left/right : left%right;
      if (value>=min && value<=maxInt) expected=value;
    }
    const src = "fn id(n)\n    n\nfn main(n)\n    let buffered=send(0,65)\n"+
      "    let x=id("+b+")\n    let a=id("+left+") "+op+" "+rhs+"\n"+
      (expected===null ? "    1\n" :
       "    if a=="+expected+"\n        1\n    else\n        fail \"arithmetic mismatch\"\n");
    const r=invoke(compile(src),none);
    const label=left+" "+op+" "+right+" form "+form;
    assert.equal(r.exit,expected===null ? 2 : 0,label+": "+r.error);
    assert.deepEqual(r.output,expected===null ? none : Buffer.from("A"),label);
    assert.equal(r.error.length,0,label);
    nativeCheck(src,none,r,label);
    arithmeticCases++;
  }
  for (const b of divisors) {
    const values=new Set([min,min+1n,-257n,-1n,0n,1n,257n,maxInt-1n,maxInt]);
    if (b>0n) {
      for (const edge of [min/b,maxInt/b]) {
        for (const v of [edge-1n,edge,edge+1n]) {
          if (v>=min && v<=maxInt) values.add(v);
        }
      }
    }
    for (const a of values) {
      for (const op of ["/","%","*","+","-"]) {
        for (const form of [0,1,2,3]) arithmeticCase(a,b,op,form);
      }
    }
  }
  // Computed divisors and calling a function with a literal argument must
  // not accidentally inherit the argument's constant proof.
  const computedCases = [
    ["1-1",2],["id(1)-1",2],["read(0)",2],
    ["id(1)+read(0)",0],["at([0,1],read(0))",2],
    ["int(true)",0]
  ];
  for (const [rhs, exit] of computedCases) {
    const src="fn id(n)\n    n\nfn main(n)\n    let a=send(0,65)\n"+
      "    let b=10/("+rhs+")\n    if b==10\n        1\n    else\n        fail \"unexpected quotient\"\n";
    const r=invoke(compile(src),Buffer.from([0]));
    assert.equal(r.exit,exit,rhs);
    assert.deepEqual(r.output,exit===0 ? Buffer.from("A"):none,rhs);
    nativeCheck(src,Buffer.from([0]),r,rhs);
    arithmeticCases++;
  }
  console.log("PASS exact signed arithmetic and error withholding:", arithmeticCases, "cases;", nativeCompiler ? "native + WASI" : "WASI only");
  // Local proofs are not inherited by parameters, shadow storage in
  // mutually exclusive branches, payloads, casts, or loop accumulators.
  const proofCases = [
    ["immutable-read-range",
     "fn main(n)\n    let a=read(0)\n    let b=read(1)\n    let c=a*b\n    if c==65025\n        send(0,65) / 65\n    else\n        fail \"read product\"\n",
     Buffer.from([255,255]),0],
    ["branch-local-reuse",
     "fn main(n)\n    let buffered=send(0,65)\n    if n==0\n        let a=1\n        a\n    else\n        let a=9223372036854775807\n        let b=a+1\n        1\n",
     Buffer.from([0]),2],
    ["parameters-not-initializer-facts",
     "fn first(n)\n    let x=1\n    x\nfn second(x)\n    x+1\nfn main(n)\n    let a=send(0,65)\n    let b=second(9223372036854775807)\n    1\n",
     none,2],
    ["fold-does-not-inherit-initial-range",
     "fn main(n)\n    let a=send(0,65)\n    let total=for i in 0..4 with s=1\n        s*65536\n    1\n",
     none,2],
    ["empty-fold-unknown-result",
     "fn main(n)\n    let a=send(0,65)\n    let total=for i in 1..1 with s=9223372036854775807\n        1\n    let x=total+1\n    1\n",
     none,2],
    ["call-result-not-last-argument",
     "fn high(x)\n    9223372036854775807\nfn main(n)\n    let a=send(0,65)\n    let b=high(1)+1\n    1\n",
     none,2],
    ["record-field-not-last-argument",
     "struct Pair\n    left: int\n    right: int\nfn main(n)\n    let a=send(0,65)\n    let p=Pair(9223372036854775807,1)\n    let b=p.left+1\n    1\n",
     none,2]
  ];
  for (const [name,src,input,exit] of proofCases) {
    const r=invoke(compile(src),input);
    assert.equal(r.exit,exit,name+": "+r.error);
    assert.deepEqual(r.output,exit===0 ? Buffer.from("A"):none,name);
    assert.equal(r.error.length,0,name);
    nativeCheck(src,input,r,name);
  }
  console.log("PASS proof lifetime cases:",proofCases.length);
  // Mutate small portable sources without executing the resulting programs.
  // Both compilers should either accept a valid program or reject without
  // emitting even a partial executable. This corpus is deterministic.
  const seeds=[
    "fn twice(v)\n    v*2\nfn main(n)\n    let a=twice(n)\n    a%3\n",
    "fn main(n)\n    let v=[1,2,3]\n    let a=at(v,1)\n    if a==2\n        0\n    else\n        1\n",
    "fn main(n)\n    let a=bytes(0,n)\n    copy8(0,a)\n",
    "fn main(n)\n    let s=for i in 0..n with sum=0\n        sum+i\n    s\n"
  ];
  let random=0xc109feac;
  function draw() {
    random=(Math.imul(random,1664525)+1013904223)>>>0;
    return random>>>8;
  }
  let accepted=0,rejected=0;
  for (let i=0;i<256;i++) {
    const sample=Array.from(Buffer.from(seeds[i%seeds.length]));
    if (i%8===0) sample.push(...Buffer.from("// accepted mutation "+draw()+"\n"));
    for (let j=0;i%8!==0 && j<(i%4)+1;j++) {
      const at=draw()%sample.length;
      const op=draw()%3;
      const value=draw()%256;
      if (op===0) sample.splice(at,1);
      else if (op===1) sample.splice(at,0,value);
      else sample[at]=value;
    }
    const input=Buffer.from(sample);
    const r=invoke(compiler,input);
    const label="source mutation "+i+" "+input.toString("hex");
    assert.ok(r.exit===0 || r.exit===2,label);
    if (r.exit===0) {
      assert.ok(WebAssembly.validate(r.output),label);
      assert.equal(r.error.length,0,label);
      accepted++;
    } else {
      assert.equal(r.output.length,0,label);
      assert.match(r.error.toString(),/^Insi E[0-9]+ at byte [0-9]+/);
      rejected++;
    }
    if (nativeCompiler) {
      const n=spawnSync(nativeCompiler,[],{input,timeout:5000});
      assert.equal(n.status,r.exit,label+" native status");
      assert.deepEqual(n.stderr,r.error,label+" native diagnostic");
      if (n.status===0) assert.deepEqual(n.stdout.subarray(0,4),Buffer.from([127,69,76,70]),label);
      else assert.equal(n.stdout.length,0,label+" native output withholding");
    }
  }
  assert.ok(accepted>0 && rejected>0);
  console.log("PASS deterministic parser mutations:",accepted,"accepted,",rejected,"rejected");
  // The compact prefix must reserve user declarations plus all optional kernels.
  const funcs = Array.from({length: 511}, (_, i) => "fn f"+i+"(n)\r\n    n\r\n").join("");
  const max = "// fn not_a_declaration\r\n"+funcs+
    "fn main(n)\r\n"+
    "    let a=find8(\"ABC\",0,3,66)\r\n"+
    "    let b=span8(\"ABC\",0,3,65,90)\r\n"+
    "    let c=same8(\"a\",\"A\",1)\r\n"+
    "    let d=sum8(\"A\")\r\n"+
    "    let e=f0(f510(a+b+c+d))\r\n"+
    "    let z=send(0,e)\r\n"+
    "    copy8(1,\"!\")\r\n";
  check("maximum-declarations-and-all-kernels", max, none, Buffer.from([70,33]), 1);
  const small = compile("fn main(n)\n    0\n");
  assert.equal(WebAssembly.Module.customSections(small,"InsiLang").length,1);
  assert.ok(WebAssembly.Module.customSections(small,"InsiLang")[0].byteLength <= 5);
  assert.equal(WebAssembly.Module.customSections(compile(max),"InsiLang")[0].byteLength,0);
  const over = invoke(compiler, Buffer.from(max+"fn extra(n)\r\n    n\r\n"));
  assert.equal(over.exit,2);
  assert.equal(over.output.length,0);
  assert.match(over.error.toString(),/^Insi E7 at byte /);
  console.log("PASS compact prefix, CRLF, all optional kernels, declaration overflow");
  console.log("PASS: demand growth preserves all portable region bounds and zero-filled output.");
} finally {
  fs.rmSync(temp, {recursive:true, force:true});
}
