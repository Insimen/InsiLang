// Execute the independently generated QA cases using Node's Preview 1
// host in a single process. No network, and each invocation gets a fresh
// WebAssembly instance and private stdin/stdout/stderr.
"use strict";
const assert = require("node:assert/strict");
const fs = require("node:fs");
const os = require("node:os");
const path = require("node:path");
const { WASI } = require("node:wasi");

const compiler = new WebAssembly.Module(fs.readFileSync(process.argv[2]));
const batches = JSON.parse(fs.readFileSync(0, "utf8"));
const temp = fs.mkdtempSync(path.join(os.tmpdir(), "insi-diff-wasi-"));
function invoke(module, input) {
  const file = (name) => path.join(temp, name);
  fs.writeFileSync(file("in"), input);
  const stdin = fs.openSync(file("in"), "r");
  const stdout = fs.openSync(file("out"), "w");
  const stderr = fs.openSync(file("err"), "w");
  try {
    const wasi = new WASI({ version: "preview1", args: [], env: {},
      stdin, stdout, stderr, returnOnExit: true });
    const instance = new WebAssembly.Instance(module, wasi.getImportObject());
    const exit = wasi.start(instance);
    return { exit, output: fs.readFileSync(file("out")),
      error: fs.readFileSync(file("err")) };
  } finally {
    fs.closeSync(stdin);
    fs.closeSync(stdout);
    fs.closeSync(stderr);
  }
}
let runs = 0, faults = 0, compilations = 0;
try {
  for (const batch of batches) {
    const source = Buffer.from(batch.source, "base64");
    const first = invoke(compiler, source), second = invoke(compiler, source);
    compilations += 2;
    assert.equal(first.exit, 0, first.error.toString());
    assert.equal(second.exit, 0, second.error.toString());
    assert.equal(first.error.length, 0);
    assert.equal(second.error.length, 0);
    assert.ok(first.output.length);
    assert.deepEqual(first.output, second.output, "nondeterministic WASI compiler");
    const module = new WebAssembly.Module(first.output);
    for (const test of batch.tests) {
      const actual = invoke(module, Buffer.from(test.input, "base64"));
      assert.equal(actual.exit, test.exit, test.label + " status");
      assert.deepEqual(actual.output, Buffer.from(test.output, "base64"), test.label + " stdout");
      assert.equal(actual.error.length, 0, test.label + " stderr");
      runs++;
      faults += test.exit === 2 ? 1 : 0;
    }
  }
  process.stdout.write(JSON.stringify({ runs, faults, compilations }) + "\n");
} finally {
  fs.rmSync(temp, { recursive: true, force: true });
}
