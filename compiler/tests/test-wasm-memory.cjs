// Direct WASI regression: inspect the memory exported by the emitted module.
// The program's observable bytes, rejection behavior and published caps are unchanged.
"use strict";
const assert = require("node:assert/strict");
const fs = require("node:fs");
const os = require("node:os");
const path = require("node:path");
const { WASI } = require("node:wasi");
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
function compile(src) {
  const r = invoke(compiler, Buffer.from(src));
  assert.equal(r.exit, 0, r.error.toString());
  return new WebAssembly.Module(r.output);
}
function check(name, src, input, output, pages) {
  const r = invoke(compile(src), input);
  assert.equal(r.exit, 0, name + ": " + r.error);
  assert.equal(r.initial, 3, name + " initial pages");
  assert.equal(r.pages, pages, name + " high-water pages");
  assert.deepEqual(r.output, output, name + " output");
  assert.equal(r.error.length, 0, name);
  console.log("PASS", name, "pages", pages);
}
function refuse(name, src, input, pages, message) {
  const r = invoke(compile(src), input);
  assert.equal(r.initial, 3, name);
  assert.equal(r.exit, 2, name);
  assert.equal(r.pages, pages, name);
  assert.equal(r.output.length, 0, name + " withheld output");
  if (message !== undefined) assert.equal(r.error.toString(), message, name);
  console.log("PASS", name, "refused at", pages, "pages");
}
try {
  const none = Buffer.alloc(0);
  check("scalar-no-output", "fn main(n)\n    0\n", none, none, 3);
  check("small-output", "fn main(n)\n    let a=send(0,65)\n    1\n", none, Buffer.from("A"), 4);
  check("literal-copy", 'fn main(n)\n    copy8(0,"InsiLang")\n', none, Buffer.from("InsiLang"), 4);
  const full = Buffer.alloc(1048576);
  check("zero-filled-output", "fn main(n)\n    1048576\n", none, full, 19);
  full[0] = 65; full[full.length - 1] = 255;
  check("sparse-full-output", "fn main(n)\n    let a=send(1048575,255)\n    let b=send(0,65)\n    1048576\n", none, full, 19);
  const input = Buffer.alloc(65536, 83);
  check("input-ceiling-and-literal", 'fn main(n)\n    let a=send(0,read(n-1))\n    copy8(1,"!")\n', input, Buffer.from("S!"), 4);
  refuse("input-over-ceiling", "fn main(n)\n    1\n", Buffer.alloc(65537), 3, "");
  check("dynamic-scratch-and-zero-fill", "fn main(n)\n    let i=65534+read(0)\n    let a=put(i,77)\n    let b=send(0,get(i))\n    let c=send(1,get(i-1))\n    2\n", Buffer.from([1]), Buffer.from([77,0]), 27);
  check("fixed-scratch-and-vector", "fn main(n)\n    let a=put(65535,73)\n    let v=[4,5,6]\n    let b=send(0,get(65535))\n    let c=send(1,at(v,2))\n    2\n", none, Buffer.from([73,6]), 28);
  const arena = "fn large(n)\n    let a=for i in 0..256\n        i\n    at(a,255)\nfn small(n)\n    let a=for i in 0..64\n        i\n    at(a,63)\nfn fill(n)\n    for i in 0..191 with r=0\n        r+large(i)\n";
  check("arena-exact-ceiling", arena + "fn main(n)\n    let x=fill(n)\n    let y=small(n)\n    let a=send(0,y)\n    1\n", none, Buffer.from([63]), 33);
  refuse("arena-over-ceiling", arena + "fn main(n)\n    let x=fill(n)\n    let y=small(n)\n    let z=small(n)\n    0\n", none, 33, "");
  refuse("output-over-ceiling", "fn main(n)\n    1048577\n", none, 3, "");
  refuse("write-over-ceiling", "fn main(n)\n    let a=send(1048576,65)\n    1\n", none, 3, "");
  refuse("scratch-over-ceiling", "fn main(n)\n    let a=put(read(0)+65535,10)\n    1\n", Buffer.from([1]), 3, "");
  refuse("error-pool-and-withheld-output", 'fn main(n)\n    let a=send(0,65)\n    fail "refused"\n', none, 4, "refused\n");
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
  check("maximum-declarations-and-all-kernels", max, none, Buffer.from([70,33]), 4);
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
